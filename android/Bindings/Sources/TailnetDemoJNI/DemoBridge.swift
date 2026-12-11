// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import TailnetDemoCore

/// These example-only functions are the complete surface extracted by swift-java.
/// Kotlin calls the generated TailnetDemoJNI Java class, never hand-written JNI.
public func nativeVersion() -> String {
	"TailnetDemoCore / swift-java 0.7.0 JNI"
}

public func beginNode(
	stateDirectory: String,
	authKey: String
) throws(any Error) {
	try beginDemoNode(stateDirectory: stateDirectory, authKey: authKey)
}

public func proxyInfo() async throws(any Error) -> String {
	try await demoProxyInfo()
}

public func disconnectNode() async throws(any Error) {
	try await disconnectDemoNode()
}

public func probeServer(host: String) async throws(any Error) -> String {
	try await probeDemoServer(host: host)
}
