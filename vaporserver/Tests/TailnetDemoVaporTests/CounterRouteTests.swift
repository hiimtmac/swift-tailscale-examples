// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import HTTPTypes
@testable import TailnetDemoSupport
@testable import TailnetDemoVapor
import Testing
import Vapor

@Suite("Counter route")
struct CounterRouteTests {
	@Test("The last increment succeeds and an exhausted counter answers 409 without changing")
	func exhaustion() async throws(any Error) {
		let counter = DemoCounter()
		await counter.set(.max - 1)
		#expect(try await CounterRoutes.increment(counter).count == .max)
		for _ in 0..<2 {
			let error = await #expect(throws: Abort.self) { try await CounterRoutes.increment(counter) }
			#expect(error?.status == .conflict)
			#expect(error?.reason == DemoCounterExhausted.message)
			#expect(await counter.value == .max)
		}
	}
}
