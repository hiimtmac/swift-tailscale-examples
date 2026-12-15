// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Foundation
import Observation
import SwiftUI
import TailnetDemoClient

@MainActor
@Observable
final class DemoModel {
	private(set) var connectionStatus = "Starting…"
	private(set) var serverStatus = "No request yet."
	private(set) var counterValue: Int?
	private(set) var isConnected = false
	private(set) var isRequesting = false
	/// The server the counter button calls; each server keeps its own count.
	private(set) var selectedServer: URL?
	@ObservationIgnored private var session: URLSession?
	@ObservationIgnored private var connection: Task<Void, Never>?
	@ObservationIgnored private var stopConnection: StopSignal?
	@ObservationIgnored private let configuration = DemoConfiguration.load()

	init() {
		selectedServer = configuration.servers.first
	}

	var servers: [URL] { configuration.servers }

	/// The MagicDNS host's first label, such as `hb`.
	nonisolated static func label(for server: URL) -> String {
		server.host.map { String($0.prefix { $0 != "." }) } ?? server.absoluteString
	}

	func select(_ server: URL) {
		guard server != selectedServer else { return }
		selectedServer = server
		counterValue = nil
		serverStatus = "No request yet."
	}

	/// Starts a connection when the scene comes to the foreground. The first connection enrolls
	/// with the auth key; later ones reconnect with the saved identity.
	///
	/// This is the app's top-level entry point for the node, so it owns an unstructured task:
	/// `enterBackground()` then asks the connection to stop in order, where a view task's
	/// cancellation would also reach the node and proxy before their cleanup.
	func enterForeground() {
		guard stopConnection == nil else { return }
		let stop = StopSignal()
		let previous = connection
		stopConnection = stop
		connection = Task {
			// One node per identity: the previous connection finishes its shutdown first.
			await previous?.value
			await connect(until: stop)
		}
	}

	/// Asks the current connection to invalidate its session and stop the proxy, then the node.
	func enterBackground() {
		stopConnection?.request()
		stopConnection = nil
	}

	private func connect(until stop: StopSignal) async {
		if let problem = configuration.fileProblem {
			connectionStatus = problem
			return
		}
		let store: DemoStore
		do {
			store = try DemoStore()
		} catch {
			connectionStatus = "\(error)"
			return
		}
		connectionStatus = store.isEnrolled ? "Connecting with saved identity…" : "Enrolling this installation…"
		do {
			try await DemoConnection(store: store, configuration: configuration).run(
				until: stop,
				ready: { [weak self] session, probe, enrolled in
					guard let self else { return }
					self.session = session
					self.isConnected = true
					self.connectionStatus = enrolled ? "Enrolled and connected." : "Connected."
					await self.runAutomaticRequests(enrolled: enrolled, probe: probe)
				},
				stopped: { [weak self] in
					self?.session = nil
					self?.isConnected = false
					self?.connectionStatus = "Disconnected while inactive."
				}
			)
		} catch {
			session = nil
			isConnected = false
			connectionStatus = "\(error)"
		}
	}

	/// Sends one increment to the selected server and returns that request's own outcome; the
	/// screen keeps the last count after a failure, so reports must not read `counterValue`.
	@discardableResult
	func increment() async -> CounterOutcome? {
		guard let session, let url = selectedServer else { return nil }
		isRequesting = true
		defer { isRequesting = false }
		var request = URLRequest(url: url)
		request.httpMethod = "POST"
		let outcome = await CounterOutcome.request { () throws(any Error) in
			let (data, response) = try await session.data(for: request)
			return (data, (response as? HTTPURLResponse)?.statusCode)
		}
		if let count = outcome.count {
			counterValue = count
			serverStatus = "Server reachable over HTTPS."
		} else {
			serverStatus = outcome.description
		}
		return outcome
	}

	/// Sends the configured number of increments to each server in turn, then records the
	/// node's path to that server. Results are keyed by the server's first label.
	private func runAutomaticRequests(enrolled: Bool, probe: DemoPathProbe) async {
		guard configuration.autoRequests > 0 else { return }
		var result: [String: String] = ["enrolled": "\(enrolled)", "connection": connectionStatus]
		for server in servers {
			select(server)
			var report = CounterReport()
			for _ in 0..<configuration.autoRequests {
				let started = ContinuousClock.now
				// Only a missing session returns nil: the connection stopped mid-run.
				let outcome = await increment() ?? .transportFailure("Disconnected before the request.")
				report.record(outcome, elapsed: started.duration(to: .now))
			}
			let label = Self.label(for: server)
			result["\(label).outcomes"] = report.summary
			if let host = server.host { result["\(label).path"] = await probe.path(to: host) }
		}
		do {
			try JSONEncoder().encode(result).write(
				to: URL.documentsDirectory.appending(path: "demo-result.json"),
				options: .atomic
			)
		} catch {
			// The on-screen status still shows the outcome.
		}
	}
}

struct ContentView: View {
	@Environment(\.scenePhase) private var scenePhase
	let model: DemoModel
	@State private var attempt = 0

	init(model: DemoModel) {
		self.model = model
	}

	var body: some View {
		VStack(alignment: .leading, spacing: 18) {
			Text("Tailnet Demo")
				.font(.largeTitle.bold())
			Text("Connection")
				.font(.headline)
			Text(model.connectionStatus)
			Text("Server")
				.font(.headline)
			if model.servers.count > 1 {
				Picker("Server", selection: Binding(get: { model.selectedServer }, set: { $0.map(model.select) })) {
					ForEach(model.servers, id: \.self) { server in
						Text(DemoModel.label(for: server)).tag(Optional(server))
					}
				}
				.pickerStyle(.segmented)
				.disabled(model.isRequesting)
			}
			Text(model.serverStatus)
			if let counterValue = model.counterValue {
				Text("Shared counter: \(counterValue)")
					.font(.title2.monospacedDigit())
			}
			Button("Increment Counter") {
				attempt += 1
			}
			.buttonStyle(.borderedProminent)
			.disabled(!model.isConnected || model.isRequesting)
			Spacer()
		}
		.padding()
		// The node runs while the app is visible and stops in order when it backgrounds.
		.onChange(of: scenePhase != .background, initial: true) { _, visible in
			if visible { model.enterForeground() } else { model.enterBackground() }
		}
		.task(id: attempt) {
			guard attempt > 0 else { return }
			await model.increment()
		}
	}
}
