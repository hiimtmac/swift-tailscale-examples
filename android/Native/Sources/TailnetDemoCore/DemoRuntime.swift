// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import PlatformFoundation
import Tailscale
import TailscaleProxy

/// One foreground session per application process. Android owns its lifetime.
actor DemoRuntime {
	private var starting = false
	private var stopRequested = false
	private var nextID = 0
	private var session: Session?

	private struct Session: Sendable {
		let id: Int
		let node: TailscaleNode
		let proxy: LocalProxy
		let task: Task<Void, any Error>
	}

	func connect(
		stateDirectory: String,
		authKey: String
	) async throws(any Error) -> String {
		try Task.checkCancellation()
		guard !starting, session == nil else { throw DemoFailure.alreadyRunning }
		starting = true
		stopRequested = false
		defer { starting = false }

		let store = try DemoStore(path: stateDirectory)
		let enrolling = !store.isEnrolled
		if enrolling, !authKey.hasPrefix("tskey-auth-") || authKey.contains("REPLACE") {
			throw DemoFailure.authKeyRequired
		}
		if !enrolling, !store.hasIdentity { throw DemoFailure.identityMissing }
		let identity = try await NodeIdentity(keyFile: store.identityFile.path)
		try Task.checkCancellation()
		guard !stopRequested else { throw CancellationError() }
		let node = try TailscaleNode(
			configuration: .init(hostname: "android-client", ephemeral: false),
			identity: consume identity,
			authKey: enrolling ? authKey : nil
		)
		let proxy = LocalProxy(protocol: .httpConnect)
		nextID += 1
		let id = nextID
		// JNI is a top-level application entry point. This task owns the structured
		// node/proxy services across calls; disconnect cancels and joins it.
		let task = Task {
			try await withThrowingTaskGroup(of: Void.self) { group in
				group.addTask { try await node.run() }
				group.addTask { try await proxy.run(node: node) }
				defer { group.cancelAll() }
				_ = try await group.next()
			}
		}
		session = Session(id: id, node: node, proxy: proxy, task: task)
		do {
			switch try await node.authorization() {
			case .authorized: break
			case .machineApprovalRequired: throw DemoFailure.machineApprovalRequired
			case .interactiveRequired: throw DemoFailure.interactiveAuthorizationRequired
			case .keyExpired: throw DemoFailure.keyExpired
			}
			_ = try await node.ipv4Address()
			let endpoint = try await proxy.endpoint
			try Task.checkCancellation()
			guard session?.id == id, !stopRequested else { throw CancellationError() }
			if enrolling { try store.markEnrolled() }
			// Credentials cross JNI once and stay in memory in the Kotlin HTTP client.
			let info = DemoProxyInfo(
				host: endpoint.host,
				port: endpoint.port,
				username: proxy.credentials.username,
				password: proxy.credentials.password,
				newlyEnrolled: enrolling
			)
			return try String(decoding: JSONEncoder().encode(info), as: UTF8.self)
		} catch {
			// Preserve the initiating error. Shutdown errors are propagated by the
			// explicit disconnect call that the Kotlin lifecycle always joins.
			session?.task.cancel()
			throw error
		}
	}

	func disconnect() async throws(any Error) {
		stopRequested = true
		guard let current = session else { return }
		current.task.cancel()
		await current.proxy.shutdown()
		await current.node.shutdown()
		defer {
			if session?.id == current.id { session = nil }
		}
		do {
			try await current.task.value
		} catch is CancellationError {
			// Cancellation is normal when the app leaves the foreground.
		}
	}

	func probe(host: String) async throws(any Error) -> String {
		guard let current = session, !stopRequested else { throw DemoFailure.notConnected }
		let address = try await current.node.resolve(host).address
		var answers: [String] = []
		for _ in 0..<5 {
			let reply = try await current.node.ping(address)
			switch reply.path {
			case .direct(let endpoint):
				answers.append("direct \(endpoint) in \(reply.latency)")
				return answers.joined(separator: ", ")
			case .relay(let region):
				answers.append("DERP region \(region) in \(reply.latency)")
			}
		}
		return answers.joined(separator: ", ")
	}
}
