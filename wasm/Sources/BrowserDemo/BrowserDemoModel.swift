// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import FoundationEssentials
import Reactivity
import TailscaleBrowser

private struct CounterReply: Decodable {
	let count: Int
}

/// The view owns run(). Button handlers only enqueue commands; connection and
/// request work stays inside that lifecycle task and the session's child scope.
@Reactive @MainActor
final class BrowserDemoModel {
	var hostname = ""
	var authKey = ""
	/// Empty selects Tailscale's hosted control server.
	var controlURL = ""
	var status = "Ready to connect."
	/// Set when the control server asks for an interactive login or approval.
	var loginURL: String?
	var nodeID: Int64?
	var count: Int?
	var connected = false
	var busy = false

	private enum Command: Sendable {
		case connect(authKey: String, hostname: String, configuration: BrowserConfiguration)
		case forget(BrowserConfiguration)
		case increment
		case disconnect
	}
	private let commands: AsyncStream<Command>
	private let signal: AsyncStream<Command>.Continuation
	@ReactiveIgnored private var session: BrowserConnection?
	@ReactiveIgnored private var lifecycleRunning = false
	@ReactiveIgnored private var closing = false

	init() {
		(commands, signal) = AsyncStream<Command>.makeStream(bufferingPolicy: .bufferingOldest(8))
	}

	private var configuration: BrowserConfiguration {
		BrowserConfiguration(controlURL: controlURL.isEmpty ? BrowserConfiguration.hostedControlURL : controlURL)
	}

	func connect() {
		guard !busy, !connected else { return }
		guard !hostname.isEmpty else {
			status = "Enter the server's full MagicDNS name first."
			return
		}
		let key = authKey
		authKey = ""
		busy = true
		closing = false
		loginURL = nil
		status = "Connecting…"
		signal.yield(.connect(authKey: key, hostname: hostname, configuration: configuration))
	}

	/// Deletes this browser's saved node identity so the next connection enrolls anew.
	func forget() {
		guard !busy, !connected else { return }
		busy = true
		loginURL = nil
		status = "Forgetting this browser's identity…"
		signal.yield(.forget(configuration))
	}

	func disconnect() {
		closing = true
		session?.closeNode()
		signal.yield(.disconnect)
	}

	func increment() {
		guard connected, !busy else { return }
		busy = true
		status = "Calling the HTTPS counter…"
		signal.yield(.increment)
	}

	func run() async {
		guard !lifecycleRunning else { return }
		lifecycleRunning = true
		defer {
			session?.closeNode()
			session = nil
			connected = false
			busy = false
			lifecycleRunning = false
		}
		for await command in commands {
			guard !Task.isCancelled else { return }
			switch command {
			case .connect(let key, let target, let configuration):
				await connect(authKey: key, hostname: target, configuration: configuration)
			case .forget(let configuration):
				do {
					try await BrowserClient.forgetIdentity(configuration: configuration)
					nodeID = nil
					status = "Identity forgotten. Enroll again with an auth key."
				} catch {
					status = Self.connectionMessage(for: error, hostname: hostname)
				}
				busy = false
			case .increment, .disconnect: break
			}
		}
	}

	private func connect(authKey: String, hostname: String, configuration: BrowserConfiguration) async {
		do {
			try await BrowserClient.withConnection(
				authKey: authKey,
				peerHostname: hostname,
				configuration: configuration
			) { connection in
				self.session = connection
				self.nodeID = connection.nodeID
				self.connected = true
				self.busy = false
				self.status = "Connected."
				await self.runConnected(connection)
			}
			status = "Disconnected. Your identity is saved for next time."
		} catch {
			if closing || Task.isCancelled {
				status = "Disconnected. Your identity is saved for next time."
			} else {
				if case .needsLogin(let url) = error as? BrowserClientError { loginURL = url }
				status = Self.connectionMessage(for: error, hostname: hostname)
			}
		}
		session = nil
		connected = false
		busy = false
	}

	private func runConnected(_ connection: BrowserConnection) async {
		for await command in commands {
			guard !Task.isCancelled else { return }
			switch command {
			case .increment:
				do {
					let response = try await connection.request(method: .post, path: "/api/count")
					guard response.status == 200 else { throw BrowserClientError.requestFailed }
					let reply = try JSONDecoder().decode(CounterReply.self, from: Data(response.body))
					guard reply.count > 0 else { throw BrowserClientError.requestFailed }
					count = reply.count
					status = "HTTPS counter updated."
				} catch {
					status = Self.requestMessage(for: error)
				}
				busy = false
			case .disconnect: return
			case .connect, .forget: break
			}
		}
	}

	private static func connectionMessage(for error: any Error, hostname: String) -> String {
		switch error as? BrowserClientError {
		case .identityInUse: "This browser identity is active in another tab. Disconnect or close that tab first."
		case .invalidConfiguration:
			"Check the control server URL. It must be an https:// address, such as https://headscale.example.com."
		case .peerUnavailable: "Joined the tailnet, but \(hostname) is not a reachable peer. Check the name and policy."
		case .needsLogin: "This browser node needs approval. Open the login link, then connect again."
		case .authenticationRejected:
			"Enrollment failed. Check the auth key and node approval with your control server."
		case .controlUnreachable: "Could not reach the control server. Check your network and the control URL."
		default: "Connection failed. Check the enrollment key, or enroll again if this identity was removed."
		}
	}

	private static func requestMessage(for error: any Error) -> String {
		switch error as? BrowserClientError {
		case .timedOut: "The server did not answer in time. Check that it is running."
		case .peerUnavailable: "The server is no longer reachable on the tailnet."
		default: "The HTTPS request failed. Check that the server is running."
		}
	}
}
