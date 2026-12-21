// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import NIOCore
public import ServiceLifecycle
public import Tailscale
public import TailscaleHTTPS

/// What differs between the demo servers: their node name and HTTP framework. Everything else
/// (enrollment, certificates, SSH and gRPC) is shared.
public protocol DemoServer {
	/// The tailnet hostname this server enrolls as, such as `hb`.
	static var hostname: String { get }

	/// Serves `POST /api/count` and `GET /health` over HTTPS on port 443 once the first
	/// certificate is ready, until graceful shutdown.
	static func httpsService(_ context: DemoServerContext) throws(any Error) -> any Service
}

/// The running node and the state its services share.
public struct DemoServerContext: Sendable {
	public let node: TailscaleNode
	public let certificate: ManagedCertificate
	public let counter: DemoCounter
	public let loops: any EventLoopGroup
	/// The exact MagicDNS name the certificate covers.
	public let dnsName: String
	public let verbose: Bool

	/// The node's IPv4 and IPv6 addresses at `port`.
	public func endpoints(port: UInt16) async throws(any Error) -> [SocketEndpoint] {
		let local = try await node.selfNode()
		return [local.ipv4Address, local.ipv6Address].compactMap(\.self)
			.map { SocketEndpoint(address: $0, port: port) }
	}
}

extension TailscaleNode {
	/// Waits until the saved identity is authorized and the node has its tailnet address.
	func awaitOnline() async throws(any Error) {
		switch try await authorization() {
		case .authorized:
			break
		case .interactiveRequired(url: _):
			throw DemoFailure.interactiveAuthorizationRequired
		case .machineApprovalRequired:
			throw DemoFailure.machineApprovalRequired
		case .keyExpired:
			throw DemoFailure.keyExpired
		}
		_ = try await ipv4Address()
	}
}
