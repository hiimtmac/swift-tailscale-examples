// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import Tailcat
import Tailscale

/// Accepts one connection, copies it to standard output and exits once the
/// client has finished sending.
struct Serve: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Accept one connection and write what it sends to standard output."
	)

	@Option(help: "Identity file to load, or create, so the address survives restarts (Go's --key file format).")
	var key: String?

	@Option(help: "The tunnel TCP port to accept on; Go clients dial port 1 by default.")
	var port: UInt16 = 1

	func run() async throws {
		let server = try await Server(configuration: ServerConfiguration(), identity: loadIdentity(key))
		try await withThrowingTaskGroup(of: Void.self) { services in
			services.addTask { try await server.run() }
			let address = try await server.address
			try await server.withTCPListener(port: port) { listener in
				// Publish after binding. The address carries the pre-shared key.
				StandardError.print("# Connect with: tailcat-pipe connect \(address)")
				StandardError.print("# or the Go CLI: tailcat \(address)")
				try await listener.withConnection { stream in
					try await StandardOutput.withWriter { output in
						while let chunk = try await stream.receive() {
							try await output.write(chunk)
						}
					}
					// Closing confirms delivery: the client exits on this EOF.
					try await stream.finishSendingAndDrain(timeout: .seconds(5))
				}
			}
			await server.shutdown()
			try await services.waitForAll()
		}
	}
}
