// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

private let controller = DemoController()

/// Reserves startup synchronously so disconnect can cancel even pending executor work.
/// The caller must join disconnectDemoNode even when waiting for readiness fails.
public func beginDemoNode(
	stateDirectory: String,
	authKey: String
) throws(any Error) {
	try controller.begin(stateDirectory: stateDirectory, authKey: authKey)
}

/// Returns an authenticated HTTP CONNECT endpoint as JSON once the node is ready.
public func demoProxyInfo() async throws(any Error) -> String {
	try await controller.ready()
}

/// Cancels and joins startup and the foreground services before another session starts.
public func disconnectDemoNode() async throws(any Error) {
	try await controller.stop()
}

/// Reports the observed direct endpoint or DERP relay region for a server.
public func probeDemoServer(host: String) async throws(any Error) -> String {
	try await controller.probe(host: host)
}
