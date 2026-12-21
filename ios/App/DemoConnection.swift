// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Foundation
import TailnetDemoClient
import Tailscale
import TailscaleProxy
import TailscaleURLSession

/// Runs this installation's node and local proxy until `stop` is requested. The model
/// requests a stop when the scene goes to the background; a suspended app cannot keep an
/// embedded node running.
struct DemoConnection {
	let store: DemoStore
	let configuration: DemoConfiguration

	/// `ready` receives a proxied session and a path probe once the node is authorized;
	/// `stopped` runs after the session is invalidated and before the proxy and node shut down.
	///
	/// Returns after a requested stop. Throws if the node or proxy fails or stops while connected,
	/// or if connecting fails; cleanup has run and both are joined either way.
	func run(
		until stop: StopSignal,
		ready: @escaping @MainActor @Sendable (URLSession, DemoPathProbe, _ newlyEnrolled: Bool) async -> Void,
		stopped: @MainActor @Sendable () async -> Void
	) async throws(any Error) {
		let hosts = configuration.servers.compactMap(\.host)
		guard !hosts.isEmpty else { throw DemoClientFailure.serverURLNotConfigured }
		if store.isEnrolled, !store.hasIdentity { throw DemoClientFailure.identityMissing }
		// The auth key is needed only once: later launches reuse the saved identity.
		let enrolling = !store.isEnrolled
		let authKey: String?
		if enrolling {
			guard let key = configuration.clientAuthKey else { throw DemoClientFailure.keyNotConfigured }
			authKey = key
		} else {
			authKey = nil
		}
		let identity = try await NodeIdentity(keyFile: store.identityFile.path)
		let node = try TailscaleNode(
			configuration: .init(hostname: "ios-client", ephemeral: false),
			identity: consume identity,
			authKey: authKey
		)
		let proxy = LocalProxy(protocol: .httpConnect)
		let store = store

		try await supervise(
			services: [
				{ () async throws(any Error) in try await node.run() },
				{ () async throws(any Error) in try await proxy.run(node: node) },
			],
			start: { () async throws(any Error) -> URLSession in
				switch try await node.authorization() {
				case .authorized: break
				case .machineApprovalRequired: throw DemoClientFailure.machineApprovalRequired
				case .interactiveRequired: throw DemoClientFailure.interactiveAuthorizationRequired
				case .keyExpired: throw DemoClientFailure.keyExpired
				}
				_ = try await node.ipv4Address()
				if enrolling { try store.markEnrolled() }
				let configuration = URLSessionConfiguration.ephemeral
				configuration.timeoutIntervalForRequest = 30
				try await configuration.useTailscaleProxy(proxy.endpoint, matchingDomains: hosts)
				let session = URLSession(configuration: configuration)
				// Nothing below throws, so supervision always receives the session to invalidate.
				await ready(session, DemoPathProbe(node: node), enrolling)
				return session
			},
			until: stop,
			cleanup: { session in
				// Stop in dependency order: sessions, then the proxy, then the node.
				session?.invalidateAndCancel()
				await stopped()
				await proxy.shutdown()
				await node.shutdown()
			}
		)
	}
}

/// Reports how this node reaches a server, for automatic runs.
struct DemoPathProbe: Sendable {
	let node: TailscaleNode

	/// Like `tailscale ping`: the first answer may come through DERP before a direct path is
	/// confirmed, so this pings until one arrives directly or five attempts pass, and
	/// describes every answer.
	func path(to host: String) async -> String {
		var answers: [String] = []
		do {
			let address = try await node.resolve(host).address
			for _ in 0..<5 {
				let reply = try await node.ping(address)
				switch reply.path {
				case .direct(let endpoint):
					answers.append("direct \(endpoint) in \(reply.latency)")
					return answers.joined(separator: ", ")
				case .relay(let region):
					answers.append("DERP region \(region) in \(reply.latency)")
				}
			}
		} catch {
			answers.append("unavailable: \(error)")
		}
		return answers.joined(separator: ", ")
	}
}
