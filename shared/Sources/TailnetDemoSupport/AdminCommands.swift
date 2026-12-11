// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser

/// A command that runs inside the live server. Its output goes to the SSH caller through the
/// context, never to the server's own stdout, and it never calls `exit`.
protocol AdminCommand: ParsableCommand {
	func run(in context: AdminContext) async throws(any Error) -> Int32
}

struct AdminContext: Sendable {
	let counter: DemoCounter
	/// The other demo server, when this one was started with `--peer`.
	let peer: any CounterPeer?
	let write: @Sendable (_ text: String, _ stderr: Bool) async throws(any Error) -> Void

	func requirePeer() throws(DemoFailure) -> any CounterPeer {
		guard let peer else { throw .noPeer }
		return peer
	}
}

/// The only command tree reachable over SSH; `enroll` and `run` are deliberately absent.
struct AdminRoot: ParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "admin",
		abstract: "Administer the running counter server over SSH.",
		subcommands: [Count.self, Peer.self, Sync.self, Path.self]
	)
}

struct Count: AdminCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print the current count.",
		subcommands: [Reset.self, SetValue.self]
	)

	func run(in context: AdminContext) async throws(any Error) -> Int32 {
		try await context.write("\(context.counter.value)\n", false)
		return 0
	}

	struct Reset: AdminCommand {
		static let configuration = CommandConfiguration(abstract: "Reset the count to zero.")

		func run(in context: AdminContext) async throws(any Error) -> Int32 {
			await context.counter.reset()
			try await context.write("0\n", false)
			return 0
		}
	}

	struct SetValue: AdminCommand {
		static let configuration = CommandConfiguration(
			commandName: "set",
			abstract: "Set the count to a nonnegative value."
		)

		@Argument(help: "The new count.")
		var value: Int

		func validate() throws(ValidationError) {
			guard value >= 0 else { throw ValidationError("The count must be nonnegative.") }
		}

		func run(in context: AdminContext) async throws(any Error) -> Int32 {
			await context.counter.set(value)
			try await context.write("\(value)\n", false)
			return 0
		}
	}
}

struct Peer: AdminCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print the peer server's count, read over gRPC."
	)

	func run(in context: AdminContext) async throws(any Error) -> Int32 {
		let peer = try context.requirePeer()
		try await context.write("\(peer.name): \(peer.count())\n", false)
		return 0
	}
}

struct Sync: ParsableCommand {
	static let configuration = CommandConfiguration(
		abstract: "Copy the count to or from the peer server over gRPC.",
		subcommands: [Push.self, Pull.self]
	)

	struct Push: AdminCommand {
		static let configuration = CommandConfiguration(abstract: "Set the peer's count to this server's count.")

		func run(in context: AdminContext) async throws(any Error) -> Int32 {
			let peer = try context.requirePeer()
			let value = try await peer.setCount(context.counter.value)
			try await context.write("Pushed \(value) to \(peer.name).\n", false)
			return 0
		}
	}

	struct Pull: AdminCommand {
		static let configuration = CommandConfiguration(abstract: "Set this server's count to the peer's count.")

		func run(in context: AdminContext) async throws(any Error) -> Int32 {
			let peer = try context.requirePeer()
			let value = try await peer.count()
			await context.counter.set(value)
			try await context.write("Pulled \(value) from \(peer.name).\n", false)
			return 0
		}
	}
}

struct Path: AdminCommand {
	static let configuration = CommandConfiguration(
		abstract: "Print the path to the peer server's node: a direct UDP endpoint or a DERP region."
	)

	func run(in context: AdminContext) async throws(any Error) -> Int32 {
		let peer = try context.requirePeer()
		_ = try await peer.pingUntilDirect { reply throws(any Error) in
			try await context.write("\(peer.name): \(reply)\n", false)
		}
		return 0
	}
}

enum AdminDispatcher {
	/// Help text is wrapped to a fixed width; the caller's terminal width is not known here.
	static let columns = 80

	/// Parses and runs one SSH command line, returning its exit status. Only failures to write
	/// to the caller are thrown.
	static func execute(_ commandLine: String, in context: AdminContext) async throws(any Error) -> Int32 {
		// OpenSSH joins the client's arguments with spaces, so quoting does not survive.
		let words = commandLine.split(whereSeparator: \.isWhitespace).map(String.init)
		var parsed: any ParsableCommand
		do {
			parsed = try AdminRoot.parseAsRoot(words)
		} catch {
			return try await report(error, in: context)
		}
		guard let command = parsed as? any AdminCommand else {
			// The bare root and ArgumentParser's `help` / `--help` result do not print from `run()`;
			// they throw the help request, which is rendered for the caller like any parse error.
			do {
				try parsed.run()
				return 0
			} catch {
				return try await report(error, in: context)
			}
		}
		do {
			return try await command.run(in: context)
		} catch {
			try await context.write("Error: \(error)\n", true)
			return 1
		}
	}

	private static func report(_ error: any Error, in context: AdminContext) async throws(any Error) -> Int32 {
		let code = AdminRoot.exitCode(for: error)
		try await context.write(terminated(AdminRoot.fullMessage(for: error, columns: columns)), !code.isSuccess)
		return code.rawValue
	}

	private static func terminated(_ text: String) -> String {
		text.hasSuffix("\n") ? text : text + "\n"
	}
}
