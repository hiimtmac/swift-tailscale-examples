// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

@testable import TailnetDemoSupport
import Testing

@Suite("Demo counter")
struct DemoCounterTests {
	@Test("The last increment reaches Int.max and later increments keep it")
	func exhaustion() async throws(any Error) {
		let counter = DemoCounter()
		await counter.set(.max - 1)
		#expect(try await counter.increment() == .max)
		for _ in 0..<3 {
			await #expect(throws: DemoCounterExhausted()) { try await counter.increment() }
			#expect(await counter.value == .max)
		}
	}

	@Test("Setting Int.max is allowed, and a reset makes the counter usable again")
	func recovery() async throws(any Error) {
		let counter = DemoCounter()
		await counter.set(.max)
		await #expect(throws: DemoCounterExhausted()) { try await counter.increment() }
		await counter.reset()
		#expect(try await counter.increment() == 1)
	}
}
