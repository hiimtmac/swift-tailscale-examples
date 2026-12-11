// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import ArgumentParser
import PlatformFoundation
import ServiceLifecycle
import Tailscale
import TailscaleServiceLifecycle
import UnixSignals

public struct EnrollCommand<Server: DemoServer>: AsyncParsableCommand {
	public static var configuration: CommandConfiguration {
		CommandConfiguration(
			commandName: "enroll",
			abstract: "Enroll the persistent \(Server.hostname) node or confirm its existing enrollment."
		)
	}

	@Option(help: "File containing the dedicated server pre-auth key. Used only before enrollment is confirmed.")
	var authKeyFile: String?

	@Option(help: "Directory for the persistent node identity.")
	var stateDirectory = DemoPaths.defaultDirectory(hostname: Server.hostname)

	@Option(help: "Tailnet hostname to enroll as; the same for enroll and run.")
	var hostname = Server.hostname

	public init() {}

	public mutating func run() async throws(any Error) {
		let paths = try DemoPaths(stateDirectory: stateDirectory)
		let previouslyEnrolled = paths.isEnrolled
		if previouslyEnrolled, !paths.hasIdentity { throw DemoFailure.missingIdentity }
		let authKey = previouslyEnrolled ? nil : try paths.authKey(file: authKeyFile)
		let identity = try await NodeIdentity(keyFile: paths.identityFile.path)
		let node = try TailscaleNode(
			configuration: .init(hostname: hostname, ephemeral: false),
			identity: consume identity,
			authKey: authKey
		)
		let services = ServiceGroup(
			services: [NodeService(node)],
			gracefulShutdownSignals: [.sigint, .sigterm]
		)

		try await withThrowingTaskGroup(of: Void.self) { tasks in
			tasks.addTask { try await services.run() }
			do {
				try await node.awaitOnline()
				let address = try await node.ipv4Address()
				try paths.markEnrolled()
				print(previouslyEnrolled ? "Server is still enrolled." : "Server enrolled; identity saved.")
				// The exact MagicDNS name is what `run --dns-name`, `--peer` and the clients need.
				let me = try await node.selfNode()
				if let tailnet = me.tailnet {
					print("MagicDNS name: \(me.hostname).\(tailnet) (\(address))")
				}
				await services.triggerGracefulShutdown()
				try await tasks.waitForAll()
			} catch {
				await services.triggerGracefulShutdown()
				do {
					try await tasks.waitForAll()
				} catch {
					// Preserve the enrollment failure; the node service is already joining shutdown.
				}
				throw error
			}
		}
	}
}
