// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Crypto
import NIOCore
import NIOSSH
import PlatformFoundation
import ServiceLifecycle
import Tailscale
import TailscaleSSH

/// Serves the admin commands on the server's own node, next to HTTPS.
struct DemoSSHService: Service {
	let context: DemoServerContext
	let hostKey: NIOSSHPrivateKey
	let authorizedKey: NIOSSHPublicKey
	let user: String
	let port: UInt16
	let peer: any CounterPeer?

	func run() async throws(any Error) {
		do {
			try await serve()
		} catch {
			// Shutdown can arrive before startup finishes, which cancels the wait.
			if Task.isShuttingDownGracefully { return }
			throw error
		}
	}

	private func serve() async throws(any Error) {
		let (node, counter, loops) = (context.node, context.counter, context.loops)
		try await cancelWhenGracefulShutdown { [context, hostKey, authorizedKey, user, port, peer] in
			try await node.awaitOnline()
			let endpoints = try await context.endpoints(port: port)
			print("SSH host key: \(String(openSSHPublicKey: hostKey.publicKey))")
			try await withThrowingTaskGroup(of: Void.self) { tasks in
				defer { tasks.cancelAll() }
				for endpoint in endpoints {
					tasks.addTask {
						try await SSHServer(at: endpoint, hostKeys: [hostKey]).run(
							node: node,
							on: loops,
							onListening: { bound in
								print("Serving SSH admin commands for \(user) at \(bound.address):\(bound.port)")
							}
						) { connection in
							AdminSSHHandler(
								knownPeer: connection.peer != nil,
								authorizedKey: authorizedKey,
								user: user,
								counter: counter,
								peer: peer
							)
						}
					}
				}
				_ = try await tasks.next()
			}
		}
	}
}

extension DemoPaths {
	var sshHostKeyFile: URL { directory.appending(path: "ssh-host-key") }

	/// Loads the persistent Ed25519 host key, creating it owner-only on first use so clients'
	/// known-hosts entries stay valid across restarts.
	func sshHostKey() throws(any Error) -> NIOSSHPrivateKey {
		let path = sshHostKeyFile.path
		if !FileManager.default.fileExists(atPath: path) {
			let seed = Curve25519.Signing.PrivateKey().rawRepresentation
			let hex = seed.map { byte in
				let digits = String(byte, radix: 16)
				return digits.count == 1 ? "0" + digits : digits
			}.joined()
			guard
				FileManager.default.createFile(
					atPath: path,
					contents: Data((hex + "\n").utf8),
					attributes: [.posixPermissions: 0o600]
				)
			else { throw DemoFailure.sshHostKeyUnwritable }
		}
		let seed = try Self.decodeSeed(contents(of: path))
		return try NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey(rawRepresentation: seed))
	}

	static func decodeSeed(_ text: String) throws(DemoFailure) -> [UInt8] {
		guard text.utf8.count == 64,
			// ASCII 0-9, A-F and a-f.
			text.utf8.allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) })
		else {
			throw .sshHostKeyMalformed
		}
		var bytes: [UInt8] = []
		var index = text.startIndex
		while index != text.endIndex {
			let end = text.index(index, offsetBy: 2)
			bytes.append(UInt8(text[index..<end], radix: 16)!)
			index = end
		}
		return bytes
	}
}
