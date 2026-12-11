// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import HTTPTypes
import RoutingKit
import TailnetDemoSupport
import Vapor

/// The same endpoints as the Hummingbird demo, so the iOS and browser clients
/// can use either server.
struct CounterRoutes: Sendable {
	let counter: DemoCounter

	func register(on app: Application) {
		app.routes.get("health") { _ in
			Response(status: .ok, headers: [.contentType: "text/plain; charset=utf-8"], body: .init(string: "ok\n"))
		}
		app.routes.post("api", "count") { _ in
			try await Self.increment(counter)
		}
	}

	/// Increments the count, answering 409 Conflict once it is exhausted.
	static func increment(_ counter: DemoCounter) async throws(Abort) -> CounterReply {
		do {
			return try await CounterReply(count: counter.increment())
		} catch {
			throw Abort(.conflict, reason: DemoCounterExhausted.message)
		}
	}
}

struct CounterReply: Content {
	let count: Int
}
