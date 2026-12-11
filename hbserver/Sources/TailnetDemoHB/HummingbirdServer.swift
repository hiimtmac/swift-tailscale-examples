// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Hummingbird
import NIOCore
import ServiceLifecycle
import TailnetDemoSupport
import Tailscale
import TailscaleHTTPS
import TailscaleHummingbird

enum HummingbirdServer: DemoServer {
	static let hostname = "hb"

	static func httpsService(_ context: DemoServerContext) throws(any Error) -> any Service {
		let responder = CounterRoutes(counter: context.counter).router().buildResponder()
		return try DemoHTTPSService(
			context: context,
			handler: HTTPConnectionHandler(responder: responder, transportSecurity: .managed(context.certificate))
		)
	}
}

/// Serves the Hummingbird routes on the node's IPv4 and IPv6 addresses once the first
/// certificate exists.
private struct DemoHTTPSService: Service {
	let context: DemoServerContext
	let handler: HTTPConnectionHandler

	func run() async throws(any Error) {
		do {
			try await serve()
		} catch {
			// Shutdown can arrive before startup finishes, which cancels the wait.
			if Task.isShuttingDownGracefully { return }
			throw error
		}
	}

	private func serve() async throws(any Error) {
		try await cancelWhenGracefulShutdown { [context, handler] in
			try await context.certificate.ready()
			let endpoints = try await context.endpoints(port: 443)
			try await withThrowingTaskGroup(of: Void.self) { tasks in
				defer { tasks.cancelAll() }
				for endpoint in endpoints {
					tasks.addTask {
						let server = HTTPServer(at: endpoint, handler: handler)
						try await server.run(node: context.node, on: context.loops) { bound in
							print("Serving https://\(context.dnsName)/api/count at \(bound.address):\(bound.port)")
						}
					}
				}
				_ = try await tasks.next()
			}
		}
	}
}
