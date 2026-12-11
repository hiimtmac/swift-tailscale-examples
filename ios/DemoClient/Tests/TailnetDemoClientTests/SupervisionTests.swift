// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import TailnetDemoClient
import Testing

private struct NodeFailed: Error, Equatable {}
private struct AuthorizationFailed: Error, Equatable {}

private actor Log {
	private(set) var events: [String] = []

	func record(_ event: String) {
		events.append(event)
	}
}

/// A one-shot signal: `wait()` returns after `open()`, or when the waiting task is cancelled.
private struct Gate: Sendable {
	private let stream: AsyncStream<Void>
	private let continuation: AsyncStream<Void>.Continuation

	init() {
		(stream, continuation) = AsyncStream.makeStream(of: Void.self)
	}

	func open() {
		continuation.finish()
	}

	func wait() async {
		for await _ in stream {}
	}
}

/// A service like the node or proxy: runs until cleanup stops it, then records that it ended.
private func stoppable(_ name: String, until stop: Gate, log: Log) -> @Sendable () async throws(any Error) -> Void {
	{ () async throws(any Error) in
		await stop.wait()
		await log.record("\(name) ended")
	}
}

@Suite("Foreground supervision", .timeLimit(.minutes(1)))
struct SupervisionTests {
	/// Regression: a node failure after readiness ended the foreground scope only when it was
	/// cancelled, because the parent slept instead of observing its children.
	@Test("A service failure after readiness ends supervision and cleans up in order")
	func failureAfterReadiness() async {
		let log = Log()
		let stop = Gate()
		let ready = Gate()
		let failNode = Gate()
		let connection = Task {
			try await supervise(
				services: [
					{ () async throws(any Error) in
						await failNode.wait()
						throw NodeFailed()
					},
					stoppable("proxy", until: stop, log: log),
				],
				start: { () async throws(any Error) in
					ready.open()
					return "session"
				},
				until: StopSignal(),
				cleanup: { session in
					await log.record("cleanup \(session ?? "nil")")
					stop.open()
				}
			)
		}
		await ready.wait()
		failNode.open()
		await #expect(throws: NodeFailed()) { try await connection.value }
		#expect(await log.events == ["cleanup session", "proxy ended"])
	}

	@Test("A service that returns while connected is reported as stopped")
	func normalCompletion() async {
		let log = Log()
		let stop = Gate()
		await #expect(throws: ServiceStopped()) {
			try await supervise(
				services: [{ () async throws(any Error) in }, stoppable("proxy", until: stop, log: log)],
				start: { () async throws(any Error) in "session" },
				until: StopSignal(),
				cleanup: { session in
					await log.record("cleanup \(session ?? "nil")")
					stop.open()
				}
			)
		}
		// Whether `start` returned first is a race, so only the order is fixed.
		let events = await log.events
		#expect(events.count == 2)
		#expect(events.first?.hasPrefix("cleanup") == true)
		#expect(events.last == "proxy ended")
	}

	/// Backgrounding requests a stop instead of cancelling, so the services are still running
	/// when cleanup stops them in dependency order.
	@Test("A requested stop cleans up in order and returns normally")
	func requestedStop() async throws(any Error) {
		let log = Log()
		let stopProxy = Gate()
		let stopNode = Gate()
		let ready = Gate()
		let stop = StopSignal()
		let connection = Task {
			try await supervise(
				services: [
					stoppable("node", until: stopNode, log: log), stoppable("proxy", until: stopProxy, log: log),
				],
				start: { () async throws(any Error) in
					ready.open()
					return "session"
				},
				until: stop,
				cleanup: { session in
					await log.record("invalidate \(session ?? "nil")")
					await log.record("stop proxy")
					stopProxy.open()
					await log.record("stop node")
					stopNode.open()
				}
			)
		}
		await ready.wait()
		stop.request()
		try await connection.value
		// Each service ends only after cleanup asks it to; nothing ends before the session.
		let events = await log.events
		#expect(Array(events.prefix(2)) == ["invalidate session", "stop proxy"])
		#expect(events.count == 5)
		let position = { (event: String) in events.firstIndex(of: event) ?? .max }
		#expect(position("stop proxy") < position("proxy ended"))
		#expect(position("stop proxy") < position("stop node"))
		#expect(position("stop node") < position("node ended"))
	}

	/// Cancellation reaches the services as well as supervision, so only cleanup and joining
	/// are guaranteed, not their order.
	@Test("Cancelling the foreground task still cleans up and joins the services")
	func cancellation() async {
		let log = Log()
		let stop = Gate()
		let ready = Gate()
		let connection = Task {
			try await supervise(
				services: [stoppable("node", until: stop, log: log)],
				start: { () async throws(any Error) in
					ready.open()
					return "session"
				},
				until: StopSignal(),
				cleanup: { session in
					await log.record("cleanup \(session ?? "nil")")
					stop.open()
				}
			)
		}
		await ready.wait()
		connection.cancel()
		await #expect(throws: CancellationError.self) { try await connection.value }
		#expect(await Set(log.events) == ["cleanup session", "node ended"])
	}

	@Test("A start failure cleans up without a resource and is rethrown")
	func startFailure() async {
		let log = Log()
		let stop = Gate()
		await #expect(throws: AuthorizationFailed()) {
			try await supervise(
				services: [stoppable("node", until: stop, log: log)],
				start: { () async throws(any Error) -> String in throw AuthorizationFailed() },
				until: StopSignal(),
				cleanup: { session in
					await log.record("cleanup \(session ?? "nil")")
					stop.open()
				}
			)
		}
		#expect(await log.events == ["cleanup nil", "node ended"])
	}

	@Test("A service failure while start is still running cancels start")
	func failureDuringStart() async {
		let log = Log()
		let stop = Gate()
		await #expect(throws: NodeFailed()) {
			try await supervise(
				services: [
					{ () async throws(any Error) in throw NodeFailed() },
					stoppable("proxy", until: stop, log: log),
				],
				start: { () async throws(any Error) -> String in
					// Never ready on its own; only cancellation ends it.
					await Gate().wait()
					await log.record("start cancelled: \(Task.isCancelled)")
					throw CancellationError()
				},
				until: StopSignal(),
				cleanup: { session in
					await log.record("cleanup \(session ?? "nil")")
					stop.open()
				}
			)
		}
		#expect(await log.events == ["start cancelled: true", "cleanup nil", "proxy ended"])
	}
}
