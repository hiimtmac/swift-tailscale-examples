// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Synchronization
@testable import TailnetDemoSupport
import Tailscale
import Testing

@Suite("SSH admin commands")
struct AdminCommandTests {
	@Test("count prints the live counter value")
	func count() async throws(any Error) {
		let counter = DemoCounter()
		_ = try await counter.increment()
		_ = try await counter.increment()
		let result = try await run("count", counter: counter)
		#expect(result == Output(status: 0, stdout: "2\n", stderr: ""))
	}

	@Test("count reset zeroes the shared counter")
	func reset() async throws(any Error) {
		let counter = DemoCounter()
		_ = try await counter.increment()
		#expect(try await run("count reset", counter: counter) == Output(status: 0, stdout: "0\n", stderr: ""))
		#expect(await counter.value == 0)
		#expect(try await counter.increment() == 1)
	}

	@Test("Help is written to stdout with a success status", arguments: ["", "  ", "--help", "help", "count --help"])
	func help(_ commandLine: String) async throws(any Error) {
		let result = try await run(commandLine, counter: DemoCounter())
		#expect(result.status == 0)
		#expect(result.stdout.contains("USAGE:"))
		#expect(result.stderr.isEmpty)
	}

	@Test("Subcommand help describes that subcommand", arguments: ["count --help", "help count", "count -h"])
	func subcommandHelp(_ commandLine: String) async throws(any Error) {
		let result = try await run(commandLine, counter: DemoCounter())
		#expect(result.status == 0)
		#expect(result.stdout.contains("USAGE: admin count"))
		#expect(result.stdout.contains("Reset the count to zero."))
		#expect(result.stdout.contains("Set the count to a nonnegative value."))
		#expect(result.stderr.isEmpty)
	}

	@Test("Sync help lists both directions", arguments: ["sync", "sync --help", "help sync"])
	func syncHelp(_ commandLine: String) async throws(any Error) {
		let result = try await run(commandLine, counter: DemoCounter())
		#expect(result.status == 0)
		#expect(result.stdout.contains("USAGE: admin sync <subcommand>"))
		#expect(result.stdout.contains("Set the peer's count to this server's count."))
		#expect(result.stdout.contains("Set this server's count to the peer's count."))
	}

	@Test("Root help lists the admin commands", arguments: ["", "--help", "help"])
	func rootHelp(_ commandLine: String) async throws(any Error) {
		let result = try await run(commandLine, counter: DemoCounter())
		#expect(result.stdout.contains("USAGE: admin <subcommand>"))
		#expect(result.stdout.contains("Print the current count."))
		#expect(result.stdout.contains("Print the peer server's count, read over gRPC."))
		#expect(result.stdout.contains("Copy the count to or from the peer server over gRPC."))
		#expect(result.stdout.contains("Print the path to the peer server's node"))
	}

	@Test("count set replaces the shared counter")
	func set() async throws(any Error) {
		let counter = DemoCounter()
		#expect(try await run("count set 41", counter: counter) == Output(status: 0, stdout: "41\n", stderr: ""))
		#expect(try await counter.increment() == 42)
	}

	@Test("peer prints the peer's count without changing either count")
	func peer() async throws(any Error) {
		let counter = DemoCounter()
		_ = try await counter.increment()
		let peer = FakePeer(count: 7)
		let result = try await run("peer", counter: counter, peer: peer)
		#expect(result == Output(status: 0, stdout: "vapor.example.ts.net: 7\n", stderr: ""))
		#expect(await counter.value == 1)
		#expect(peer.stored.withLock { $0 } == 7)
	}

	@Test("sync push copies this count to the peer")
	func push() async throws(any Error) {
		let counter = DemoCounter()
		await counter.set(3)
		let peer = FakePeer(count: 9)
		let result = try await run("sync push", counter: counter, peer: peer)
		#expect(result == Output(status: 0, stdout: "Pushed 3 to vapor.example.ts.net.\n", stderr: ""))
		#expect(peer.stored.withLock { $0 } == 3)
		#expect(await counter.value == 3)
	}

	@Test("sync pull copies the peer's count here")
	func pull() async throws(any Error) {
		let counter = DemoCounter()
		await counter.set(3)
		let peer = FakePeer(count: 9)
		let result = try await run("sync pull", counter: counter, peer: peer)
		#expect(result == Output(status: 0, stdout: "Pulled 9 from vapor.example.ts.net.\n", stderr: ""))
		#expect(await counter.value == 9)
	}

	@Test("path pings until a direct answer arrives")
	func pathBecomesDirect() async throws(any Error) {
		let direct = try SocketEndpoint(address: IPAddress("192.0.2.7"), port: 41641)
		let peer = FakePeer(
			count: 0,
			pings: [
				PeerPing(path: .relay(region: 2), latency: .microseconds(41_250)),
				PeerPing(path: .direct(direct), latency: .microseconds(1_870)),
				PeerPing(path: .relay(region: 2), latency: .milliseconds(40)),
			]
		)
		let result = try await run("path", counter: DemoCounter(), peer: peer)
		#expect(
			result
				== Output(
					status: 0,
					stdout: """
						vapor.example.ts.net: DERP region 2 in 41.2 ms
						vapor.example.ts.net: direct 192.0.2.7:41641 in 1.8 ms

						""",
					stderr: ""
				)
		)
	}

	@Test("path stops after its attempts when every answer comes through DERP")
	func pathStaysRelayed() async throws(any Error) {
		let peer = FakePeer(count: 0, pings: [PeerPing(path: .relay(region: 9), latency: .milliseconds(12))])
		let result = try await run("path", counter: DemoCounter(), peer: peer)
		let lines = Array(repeating: "vapor.example.ts.net: DERP region 9 in 12.0 ms\n", count: 5)
		#expect(result == Output(status: 0, stdout: lines.joined(), stderr: ""))
	}

	@Test(
		"Peer commands fail on stderr without a configured peer",
		arguments: ["peer", "sync push", "sync pull", "path"]
	)
	func noPeer(_ commandLine: String) async throws(any Error) {
		let result = try await run(commandLine, counter: DemoCounter())
		#expect(result == Output(status: 1, stdout: "", stderr: "Error: \(DemoFailure.noPeer)\n"))
	}

	@Test("An unreachable peer leaves this counter unchanged", arguments: ["peer", "sync push", "sync pull", "path"])
	func unreachablePeer(_ commandLine: String) async throws(any Error) {
		let counter = DemoCounter()
		await counter.set(5)
		let result = try await run(commandLine, counter: counter, peer: FakePeer(count: 2, failure: .peerTimedOut))
		#expect(result == Output(status: 1, stdout: "", stderr: "Error: \(DemoFailure.peerTimedOut)\n"))
		#expect(await counter.value == 5)
	}

	@Test(
		"Unknown commands and options fail on stderr without touching the counter",
		arguments: [
			"bogus", "count bogus", "count --nope", "count reset extra", "count set", "count set -1", "count set x",
			"count set 1 2", "sync bogus", "peer extra", "path extra", "run", "enroll",
		]
	)
	func rejected(_ commandLine: String) async throws(any Error) {
		let counter = DemoCounter()
		_ = try await counter.increment()
		let result = try await run(commandLine, counter: counter)
		#expect(result.status != 0)
		#expect(result.stdout.isEmpty)
		#expect(!result.stderr.isEmpty)
		#expect(await counter.value == 1)
	}

	private struct Output: Equatable {
		var status: Int32
		var stdout: String
		var stderr: String
	}

	private func run(
		_ commandLine: String,
		counter: DemoCounter,
		peer: any CounterPeer? = nil
	) async throws(any Error) -> Output {
		let streams = Mutex((stdout: "", stderr: ""))
		let context = AdminContext(counter: counter, peer: peer) { text, stderr in
			streams.withLock { streams in
				if stderr { streams.stderr += text } else { streams.stdout += text }
			}
		}
		let status = try await AdminDispatcher.execute(commandLine, in: context)
		let (stdout, stderr) = streams.withLock { ($0.stdout, $0.stderr) }
		return Output(status: status, stdout: stdout, stderr: stderr)
	}
}

/// A peer counter held in memory, optionally failing every call.
private final class FakePeer: CounterPeer {
	let name = "vapor.example.ts.net"
	let stored: Mutex<Int>
	let failure: DemoFailure?
	/// Answers for successive pings; the last one repeats.
	let pings: Mutex<[PeerPing]>

	init(count: Int, failure: DemoFailure? = nil, pings: [PeerPing] = []) {
		stored = Mutex(count)
		self.failure = failure
		self.pings = Mutex(pings)
	}

	func count() async throws(any Error) -> Int {
		if let failure { throw failure }
		return stored.withLock { $0 }
	}

	func setCount(_ value: Int) async throws(any Error) -> Int {
		if let failure { throw failure }
		stored.withLock { $0 = value }
		return value
	}

	func ping() async throws(any Error) -> PeerPing {
		if let failure { throw failure }
		return pings.withLock { $0.count > 1 ? $0.removeFirst() : $0[0] }
	}
}
