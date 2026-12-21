// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import AsyncHTTPClient
import PlatformFoundation
import ServiceLifecycle
import Tailscale
import TailscaleAsyncHTTPClient
import TailscaleServiceLifecycle
import UnixSignals

/// Runs the client's node and local proxy for one command, then shuts both down. The HTTP
/// client sends its requests through the proxy, so TLS and certificate checks stay in
/// AsyncHTTPClient while the node carries the bytes over the tailnet.
struct ClientSession: Sendable {
	let state: ClientState
	let authKey: String?

	func run<Value: Sendable>(
		_ body: @escaping @Sendable (TailscaleNode, HTTPClient) async throws(any Error) -> Value
	) async throws(any Error) -> Value {
		let identity = try await NodeIdentity(keyFile: state.identityFile.path)
		let node = try TailscaleNode(
			configuration: .init(hostname: "cli", ephemeral: false),
			identity: consume identity,
			authKey: authKey
		)
		let proxy = ProxyService(node: node)
		let services = ServiceGroup(
			services: [NodeService(node), proxy],
			gracefulShutdownSignals: [.sigint, .sigterm]
		)
		return try await withThrowingTaskGroup(of: Value?.self) { tasks in
			tasks.addTask {
				try await services.run()
				return nil
			}
			do {
				switch try await node.authorization() {
				case .authorized: break
				case .interactiveRequired(url: _): throw ClientFailure.interactiveAuthorizationRequired
				case .machineApprovalRequired: throw ClientFailure.machineApprovalRequired
				case .keyExpired: throw ClientFailure.keyExpired
				}
				_ = try await node.ipv4Address()
				var configuration = HTTPClient.Configuration()
				configuration.proxy = try await .tailscale(proxy.endpoint)
				let client = HTTPClient(configuration: configuration)
				let value: Value
				do {
					value = try await body(node, client)
				} catch {
					// The command's failure wins; a shutdown failure after it is only reported.
					do {
						try await client.shutdown()
					} catch let cleanup {
						print("warning: HTTP client shutdown failed: \(cleanup)")
					}
					throw error
				}
				try await client.shutdown()
				await services.triggerGracefulShutdown()
				while try await tasks.next() != nil {}
				return value
			} catch {
				await services.triggerGracefulShutdown()
				do {
					while try await tasks.next() != nil {}
				} catch {
					// Preserve the command's failure; the services are already joining shutdown.
				}
				throw error
			}
		}
	}
}
