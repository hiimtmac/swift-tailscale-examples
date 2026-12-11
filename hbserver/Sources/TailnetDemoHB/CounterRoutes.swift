// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Hummingbird
import NIOCore
import TailnetDemoSupport
import TailscaleHummingbird

struct CounterRoutes: Sendable {
	let counter: DemoCounter

	func router() -> Router<PeerRequestContext> {
		let router = Router(context: PeerRequestContext.self)
		router.get("/health") { _, _ in
			Response(
				status: .ok,
				headers: [.contentType: "text/plain; charset=utf-8"],
				body: .init(byteBuffer: ByteBuffer(string: "ok\n"))
			)
		}
		router.post("/api/count") { _, _ in
			try await Self.increment(counter)
		}
		return router
	}

	/// Increments the count, answering 409 Conflict once it is exhausted.
	static func increment(_ counter: DemoCounter) async throws(HTTPError) -> CounterReply {
		do {
			return try await CounterReply(count: counter.increment())
		} catch {
			throw HTTPError(.conflict, message: DemoCounterExhausted.message)
		}
	}
}

struct CounterReply: ResponseCodable, Sendable {
	let count: Int
}
