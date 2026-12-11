// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import GRPCCore
import GRPCNIOTransportHTTP2Posix
import NIOCore
import NIOSSL
import ServiceLifecycle
import SwiftProtobuf
import Tailscale
import TailscaleGRPC
import TailscaleHTTPS

/// The other demo server's counter, as seen by the SSH `peer` and `sync` commands.
protocol CounterPeer: Sendable {
	/// The peer's full MagicDNS name.
	var name: String { get }
	func count() async throws(any Error) -> Int
	/// Replaces the peer's count and returns the value it stored.
	func setCount(_ value: Int) async throws(any Error) -> Int
	/// Sends one Disco ping to the peer server's node and reports the path that answered.
	func ping() async throws(any Error) -> PeerPing
}

extension CounterPeer {
	/// Like `tailscale ping`: the first answer may come through DERP before a direct path is
	/// confirmed, so this pings again until one arrives directly or `attempts` run out. Reports
	/// every answer and returns whether the last one was direct.
	func pingUntilDirect(
		attempts: Int = 5,
		report: (PeerPing) async throws(any Error) -> Void
	) async throws(any Error) -> Bool {
		for _ in 0..<attempts {
			let reply = try await ping()
			try await report(reply)
			if reply.isDirect { return true }
		}
		return false
	}
}

/// One Disco ping answer from the peer server, as the SSH `path` command prints it.
struct PeerPing: Sendable, Equatable, CustomStringConvertible {
	let path: PingResult.Path
	let latency: Duration

	var isDirect: Bool {
		if case .direct = path { true } else { false }
	}

	var description: String {
		let route =
			switch path {
			case .direct(let endpoint): "direct \(endpoint)"
			case .relay(let region): "DERP region \(region)"
			}
		let microseconds = latency / .microseconds(1)
		let milliseconds = Int(microseconds / 1000)
		// Tenths of a millisecond.
		let fraction = Int(microseconds.truncatingRemainder(dividingBy: 1000)) / 100
		return "\(route) in \(milliseconds).\(fraction) ms"
	}
}

/// Serves the generated `demo.Counter` service over the shared counter.
struct CounterRPCService: Demo_Counter.SimpleServiceProtocol {
	let counter: DemoCounter
	/// Names the caller allowed to change the count, or nil to refuse it. The
	/// tailnet server passes a WhoIs lookup, so only a known tailnet peer can
	/// write; ACLs alone decide who may connect at all.
	var identify: @Sendable (ServerContext) async -> String? = { _ in "a gRPC peer" }

	func get(
		request: Google_Protobuf_Empty,
		context: ServerContext
	) async throws(any Error) -> Google_Protobuf_Int64Value {
		await Google_Protobuf_Int64Value(Int64(counter.value))
	}

	func set(
		request: Google_Protobuf_Int64Value,
		context: ServerContext
	) async throws(any Error) -> Google_Protobuf_Int64Value {
		guard let caller = await identify(context) else {
			throw RPCError(code: .permissionDenied, message: "Only a known tailnet peer can set the count.")
		}
		guard let value = Int(exactly: request.value), value >= 0 else {
			throw RPCError(code: .invalidArgument, message: "The count must be nonnegative.")
		}
		await counter.set(value)
		print("Count set to \(value) by \(caller)")
		return request
	}
}

/// Calls a `demo.Counter` service over any gRPC client transport.
struct CounterClient<Transport: ClientTransport>: Sendable {
	let client: Demo_Counter.Client<Transport>
	let options: CallOptions

	init(wrapping grpc: GRPCClient<Transport>, timeout: Duration) {
		client = Demo_Counter.Client(wrapping: grpc)
		var options = CallOptions.defaults
		options.timeout = timeout
		self.options = options
	}

	func count() async throws(any Error) -> Int {
		try await Self.count(from: client.get(Google_Protobuf_Empty(), options: options))
	}

	func setCount(_ value: Int) async throws(any Error) -> Int {
		try await Self.count(from: client.set(Google_Protobuf_Int64Value(Int64(value)), options: options))
	}

	private static func count(from reply: Google_Protobuf_Int64Value) throws(DemoFailure) -> Int {
		guard let value = Int(exactly: reply.value), value >= 0 else { throw .invalidPeerCount }
		return value
	}
}

/// Reaches the peer server's counter service over the tailnet. Each command opens one TLS
/// connection, so a restarted peer needs no reconnection state here. The peer presents its
/// managed public certificate, verified against the host's trust roots.
struct GRPCCounterPeer: CounterPeer {
	let name: String
	let port: UInt16
	let node: TailscaleNode
	let loops: any EventLoopGroup
	let tls: NIOSSLContext
	/// Bounds each command, including connection setup, so an offline peer fails promptly.
	let timeout: Duration

	init(name: String, port: UInt16, node: TailscaleNode, loops: any EventLoopGroup) throws(any Error) {
		self.name = name
		self.port = port
		self.node = node
		self.loops = loops
		var configuration = TLSConfiguration.makeClientConfiguration()
		// NIOSSL defaults to TLS 1.0; require TLS 1.2 as Go's crypto/tls does.
		configuration.minimumTLSVersion = .tlsv12
		// gRPC requires HTTP/2 to be negotiated during the handshake.
		configuration.applicationProtocols = ["h2"]
		tls = try NIOSSLContext(configuration: configuration)
		timeout = .seconds(10)
	}

	func count() async throws(any Error) -> Int {
		try await withClient { client throws(any Error) in try await client.count() }
	}

	func setCount(_ value: Int) async throws(any Error) -> Int {
		try await withClient { client throws(any Error) in try await client.setCount(value) }
	}

	func ping() async throws(any Error) -> PeerPing {
		let resolved = try await node.resolve(name)
		let reply = try await node.ping(resolved.address, timeout: .seconds(5))
		return PeerPing(path: reply.path, latency: reply.latency)
	}

	private func withClient(
		_ body: @escaping @Sendable (CounterClient<HTTP2ClientTransport.WrappedChannel>) async throws(any Error) -> Int
	) async throws(any Error) -> Int {
		let (node, name, port, loops, tls, timeout) = (node, name, port, loops, tls, timeout)
		return try await withDeadline(after: timeout, clock: ContinuousClock()) {
			try await node.withGRPCClient(to: name, port: port, on: loops, tls: tls) { grpc throws(any Error) in
				try await body(CounterClient(wrapping: grpc, timeout: timeout))
			}
		}
	}
}

/// Runs `operation`, failing with `DemoFailure.peerTimedOut` if it has not finished in time.
func withDeadline<C: Clock<Duration>, Value: Sendable>(
	after limit: Duration,
	clock: C,
	_ operation: @escaping @Sendable () async throws(any Error) -> Value
) async throws(any Error) -> Value {
	try await withThrowingTaskGroup(of: Value?.self) { tasks in
		tasks.addTask { try await operation() }
		tasks.addTask {
			try await clock.sleep(for: limit)
			return nil
		}
		defer { tasks.cancelAll() }
		guard case let value?? = try await tasks.next() else { throw DemoFailure.peerTimedOut }
		return value
	}
}

/// Serves the counter over gRPC with the node's managed certificate, once that exists, on the
/// node's IPv4 and IPv6 addresses.
struct CounterGRPCService: Service {
	let context: DemoServerContext
	let port: UInt16

	func run() async throws(any Error) {
		let endpoints: [SocketEndpoint]
		do {
			endpoints = try await cancelWhenGracefulShutdown { [context, port] in
				try await context.certificate.ready()
				return try await context.endpoints(port: port)
			}
		} catch {
			// Shutdown arrived before the certificate, so nothing was served.
			if Task.isShuttingDownGracefully { return }
			throw error
		}
		let dnsName = context.dnsName
		let servers = endpoints.map { endpoint in
			GRPCServer(
				transport: TailnetServerTransport(
					node: context.node,
					at: endpoint,
					on: context.loops,
					transportSecurity: .managed(context.certificate)
				) { bound in
					print("Serving gRPC counter sync for \(dnsName) at \(bound.address):\(bound.port)")
				},
				services: [
					CounterRPCService(counter: context.counter) { [node = context.node] caller in
						// TailscaleGRPC maps the RPC's remote address to its tailnet identity.
						guard let peer = try? await node.whoIs(caller) else { return nil }
						return "\(peer.node.hostname) (\(peer.user.loginName))"
					}
				]
			)
		}
		try await withGracefulShutdownHandler {
			try await withThrowingTaskGroup(of: Void.self) { tasks in
				for server in servers {
					tasks.addTask { try await server.serve() }
				}
				try await tasks.waitForAll()
			}
		} onGracefulShutdown: {
			for server in servers { server.beginGracefulShutdown() }
		}
	}
}
