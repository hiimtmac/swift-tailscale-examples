// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Hummingbird
@testable import TailnetDemoHB
@testable import TailnetDemoSupport
import Testing

@Suite("Counter route")
struct CounterRouteTests {
	@Test("The last increment succeeds and an exhausted counter answers 409 without changing")
	func exhaustion() async throws(any Error) {
		let counter = DemoCounter()
		await counter.set(.max - 1)
		#expect(try await CounterRoutes.increment(counter).count == .max)
		for _ in 0..<2 {
			let error = await #expect(throws: HTTPError.self) { try await CounterRoutes.increment(counter) }
			#expect(error?.status == .conflict)
			#expect(error?.body == DemoCounterExhausted.message)
			#expect(await counter.value == .max)
		}
	}
}
