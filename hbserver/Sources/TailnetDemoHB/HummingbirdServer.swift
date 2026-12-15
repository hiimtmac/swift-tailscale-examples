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

	/// A Hummingbird `Application` on the node's IPv4 and IPv6 addresses. Its
	/// server waits for the first certificate before listening.
	static func httpsService(_ context: DemoServerContext) throws(any Error) -> any Service {
		let dnsName = context.dnsName
		return try Application(
			router: CounterRoutes(counter: context.counter).router(),
			server: .tailscale(
				node: context.node,
				port: 443,
				transportSecurity: .managed(context.certificate)
			) { bound in
				print("Serving https://\(dnsName)/api/count at \(bound.address):\(bound.port)")
			},
			eventLoopGroupProvider: .shared(context.loops)
		)
	}
}
