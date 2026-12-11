// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ServiceLifecycle
import TailnetDemoSupport
import Tailscale
import TailscaleHTTPS
import TailscaleVapor
import Vapor

enum VaporServer: DemoServer {
	static let hostname = "vapor"

	static func httpsService(_ context: DemoServerContext) throws(any Error) -> any Service {
		DemoHTTPSService(context: context, routes: CounterRoutes(counter: context.counter))
	}
}

/// Runs the Vapor application on the node's IPv4 and IPv6 addresses once the
/// first certificate exists. Graceful shutdown lets in-flight requests finish.
private struct DemoHTTPSService: Service {
	let context: DemoServerContext
	let routes: CounterRoutes

	func run() async throws(any Error) {
		let endpoints: [SocketEndpoint]
		do {
			endpoints = try await cancelWhenGracefulShutdown { [context] in
				try await context.certificate.ready()
				return try await context.endpoints(port: 443)
			}
		} catch {
			// Shutdown arrived before the certificate, so the application never started.
			if Task.isShuttingDownGracefully { return }
			throw error
		}
		let app = try Application(
			.production,
			services: .init(
				server: .tailnet(node: context.node, at: endpoints, transportSecurity: .managed(context.certificate))
			)
		)
		routes.register(on: app)
		let dnsName = context.dnsName
		try await withThrowingTaskGroup(of: Void.self) { tasks in
			tasks.addTask {
				_ = try await app.server.listeningAddress
				for endpoint in endpoints {
					print("Serving https://\(dnsName)/api/count at \(endpoint.address):\(endpoint.port)")
				}
			}
			// The application returns after graceful shutdown; the startup report stops with it.
			try await app.run()
			tasks.cancelAll()
		}
	}
}
