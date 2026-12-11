// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import ArgumentParser
import Logging
import NIOCore
import NIOPosix
import NIOSSH
import PlatformFoundation
import ServiceLifecycle
import Tailscale
import TailscaleHTTPS
import TailscaleServiceLifecycle
import UnixSignals

public struct RunCommand<Server: DemoServer>: AsyncParsableCommand {
	public static var configuration: CommandConfiguration {
		CommandConfiguration(
			commandName: "run",
			abstract: "Serve the counter over HTTPS, SSH and gRPC at the server's MagicDNS name."
		)
	}

	@Option(help: "Exact full MagicDNS name covered by the managed certificate.")
	var dnsName: String

	@Option(help: "Directory containing the persistent node identity and managed certificate cache.")
	var stateDirectory = DemoPaths.defaultDirectory(hostname: Server.hostname)

	@Option(help: "Tailnet hostname to enroll as; the same for enroll and run.")
	var hostname = Server.hostname

	@Flag(help: "Log node, certificate and HTTP diagnostics at debug level.")
	var verbose = false

	@Option(help: "OpenSSH public key allowed to run admin commands over SSH. Omit to disable SSH.")
	var sshAuthorizedKeyFile: String?

	@Option(help: "SSH username accepted for admin commands.")
	var sshUser = "admin"

	@Option(help: "Tailnet port for SSH admin commands.")
	var sshPort: UInt16 = 8022

	@Option(help: "Tailnet port for the gRPC counter service, on this server and its peer.")
	var grpcPort: UInt16 = 50051

	@Option(help: "Full MagicDNS name of the other demo server, for the SSH peer and sync commands.")
	var peer: String?

	public init() {}

	public mutating func validate() throws(ValidationError) {
		guard Self.isMagicDNSName(dnsName) else {
			throw ValidationError("--dns-name must be a full MagicDNS hostname, not a short name or wildcard.")
		}
		if let peer {
			guard Self.isMagicDNSName(peer), peer != dnsName else {
				throw ValidationError("--peer must be the other server's full MagicDNS hostname.")
			}
		}
		guard sshPort > 0, grpcPort > 0, !sshUser.isEmpty else {
			throw ValidationError("--ssh-port, --grpc-port and --ssh-user must be nonzero and nonempty.")
		}
	}

	static func isMagicDNSName(_ name: String) -> Bool {
		!name.isEmpty && name.hasSuffix(".ts.net") && !name.contains("*") && !name.contains(":")
			&& !name.contains("/")
	}

	public mutating func run() async throws(any Error) {
		let level: Logger.Level = verbose ? .debug : .info
		LoggingSystem.bootstrap { label in
			var handler = StreamLogHandler.standardError(label: label)
			handler.logLevel = level
			return handler
		}
		let paths = try DemoPaths(stateDirectory: stateDirectory)
		try paths.requireEnrolled()
		let identity = try await NodeIdentity(keyFile: paths.identityFile.path)
		let node = try TailscaleNode(
			configuration: .init(hostname: hostname, ephemeral: false),
			identity: consume identity
		)
		let certificate = try ManagedCertificate(
			node: node,
			hostname: dnsName,
			storageDirectory: paths.certificateDirectory.path
		)
		// Read SSH credentials before starting any service so bad files fail fast.
		let ssh = try sshAuthorizedKeyFile.map { file throws(any Error) in
			try (
				hostKey: paths.sshHostKey(),
				authorizedKey: NIOSSHPublicKey(openSSHPublicKey: paths.contents(of: file))
			)
		}
		let loops = MultiThreadedEventLoopGroup(numberOfThreads: 1)
		let context = DemoServerContext(
			node: node,
			certificate: certificate,
			counter: DemoCounter(),
			loops: loops,
			dnsName: dnsName,
			verbose: verbose
		)
		do {
			let peer = try peer.map { name throws(any Error) in
				try GRPCCounterPeer(name: name, port: grpcPort, node: node, loops: loops)
			}
			var services: [any Service] = try [
				NodeService(node),
				CertificateService(node: node, certificate: certificate),
				Server.httpsService(context),
				CounterGRPCService(context: context, port: grpcPort),
			]
			if let ssh {
				services.append(
					DemoSSHService(
						context: context,
						hostKey: ssh.hostKey,
						authorizedKey: ssh.authorizedKey,
						user: sshUser,
						port: sshPort,
						peer: peer
					)
				)
			}
			if verbose { services.append(DiagnosticsService(node: node, peer: peer)) }
			try await ServiceGroup(services: services, gracefulShutdownSignals: [.sigint, .sigterm]).run()
		} catch {
			do {
				try await loops.shutdownGracefully()
			} catch {
				print("Event-loop cleanup failed: \(error)")
			}
			throw error
		}
		try await loops.shutdownGracefully()
	}
}

private struct CertificateService: Service {
	let node: TailscaleNode
	let certificate: ManagedCertificate

	func run() async throws(any Error) {
		try await cancelWhenGracefulShutdown {
			try await node.awaitOnline()
			do {
				try await certificate.run()
			} catch ManagedHTTPSError.cancelled where Task.isCancelled {
				// Graceful shutdown stopped renewal; this is not a failure.
			} catch {
				// The HTTPS service only observes that management stopped; report why.
				print("Certificate management failed: \(error)")
				throw error
			}
		}
	}
}

/// Prints node problems, peer changes and the path to the peer server for `--verbose` runs,
/// until graceful shutdown.
private struct DiagnosticsService: Service {
	let node: TailscaleNode
	let peer: any CounterPeer?
	/// Delay before pinging the peer server again, after a failure or an answer only through DERP.
	static let peerPathRetry = Duration.seconds(30)

	func run() async throws(any Error) {
		do {
			try await diagnose()
		} catch {
			// Graceful shutdown cancels the update streams; this is not a failure.
			guard Task.isShuttingDownGracefully || Task.isCancelled else { throw error }
		}
	}

	private func diagnose() async throws(any Error) {
		try await cancelWhenGracefulShutdown {
			try await withThrowingTaskGroup(of: Void.self) { tasks in
				tasks.addTask {
					for try await state in await node.stateUpdates() {
						if let issue = state.lastNetworkIssue { print("Node network issue: \(issue)") }
						if let failure = state.failure { print("Node failure: \(failure)") }
					}
				}
				tasks.addTask {
					try await node.awaitOnline()
					let me = try await node.selfNode()
					print(
						"Server node: id=\(me.id) keySuffix=\(me.nodeKey.suffix(8)) region=\(me.derpRegion.map { String($0) } ?? "none")"
					)
					for try await peers in await node.peerUpdates() {
						for peer in peers {
							print(
								"Peer \(peer.hostname): id=\(peer.id) keySuffix=\(peer.nodeKey.suffix(8)) region=\(peer.derpRegion.map { String($0) } ?? "none") status=\(peer.status)"
							)
						}
					}
				}
				if let peer {
					tasks.addTask {
						try await node.awaitOnline()
						while !Task.isCancelled {
							do {
								let direct = try await peer.pingUntilDirect { reply in
									print("Peer path \(peer.name): \(reply)")
								}
								if direct { return }
							} catch {
								if Task.isCancelled { return }
								print("Peer path \(peer.name) unavailable: \(error)")
							}
							try await Task.sleep(for: Self.peerPathRetry)
						}
					}
				}
				try await tasks.waitForAll()
			}
		}
	}
}
