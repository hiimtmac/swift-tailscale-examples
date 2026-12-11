// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCInProcessTransport
@testable import TailnetDemoSupport
import Testing

@Suite("gRPC counter service")
struct CounterServiceTests {
	@Test("The generated client reads and replaces the served count")
	func roundTrip() async throws(any Error) {
		let counter = DemoCounter()
		_ = try await counter.increment()
		try await withCounterClient(counter) { client throws(any Error) in
			#expect(try await client.count() == 1)
			#expect(try await client.setCount(12) == 12)
			#expect(try await client.count() == 12)
		}
		#expect(await counter.value == 12)
	}

	@Test("Negative counts are rejected without changing the count")
	func negative() async throws(any Error) {
		let counter = DemoCounter()
		_ = try await counter.increment()
		try await withCounterClient(counter) { client throws(any Error) in
			do {
				_ = try await client.setCount(-1)
				Issue.record("A negative count was accepted")
			} catch let error as RPCError {
				#expect(error.code == .invalidArgument)
			}
		}
		#expect(await counter.value == 1)
	}

	private func withCounterClient(
		_ counter: DemoCounter,
		_ body: @Sendable (CounterClient<InProcessTransport.Client>) async throws(any Error) -> Void
	) async throws(any Error) {
		let transport = InProcessTransport()
		let server = GRPCServer(transport: transport.server, services: [CounterRPCService(counter: counter)])
		try await withThrowingDiscardingTaskGroup { tasks in
			tasks.addTask { try await server.serve() }
			try await withGRPCClient(transport: transport.client) { grpc throws(any Error) in
				try await body(CounterClient(wrapping: grpc, timeout: .seconds(5)))
			}
			server.beginGracefulShutdown()
		}
	}
}
