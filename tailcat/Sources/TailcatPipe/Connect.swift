// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import Tailcat
import Tailscale

/// Sends standard input to a server port, then half-closes; prints whatever
/// the server sends and exits when it closes.
struct Connect: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Send standard input to a Tailcat server and print its reply."
	)

	@Argument(help: "The server's tailcat address (tc...).")
	var address: String

	@Argument(help: "The server's tunnel TCP port.")
	var port: UInt16 = 1

	@Option(help: "Identity file to load, or create, so servers can recognize this client.")
	var key: String?

	func run() async throws {
		let client = try await Client(address: address, identity: loadIdentity(key))
		try await withThrowingTaskGroup(of: Void.self) { services in
			services.addTask { try await client.run() }
			try await client.withTCPConnection(port: port) { stream in
				let sender = stream.sender
				let receiver = stream.receiver
				try await withThrowingTaskGroup(of: Bool.self) { directions in
					directions.addTask {
						try await StandardInput.forEachChunk { chunk in
							try await sender.writeAll(chunk)
						}
						// Half-close, netcat style: the server sees a complete request.
						try await sender.finishSending()
						return false
					}
					directions.addTask {
						try await StandardOutput.withWriter { output in
							while let chunk = try await receiver.receive() {
								try await output.write(chunk)
							}
						}
						return true
					}
					// The server's EOF ends the session, even if input is still open.
					while let serverClosed = try await directions.next() {
						if serverClosed { break }
					}
					directions.cancelAll()
				}
			}
			await client.shutdown()
			try await services.waitForAll()
		}
	}
}
