// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Synchronization

/// A synchronous JNI call reserves startup before returning to Kotlin. Cancellation
/// can therefore reach the owned task even before Swift's executor begins running it.
final class DemoController: Sendable {
	private let startup = Mutex<Task<String, any Error>?>(nil)
	private let runtime = DemoRuntime()

	func begin(
		stateDirectory: String,
		authKey: String
	) throws(any Error) {
		try startup.withLock { task throws(any Error) in
			guard task == nil else { throw DemoFailure.alreadyRunning }
			let runtime = runtime
			// Top-level Android application task, explicitly cancelled and joined by stop.
			task = Task { try await runtime.connect(stateDirectory: stateDirectory, authKey: authKey) }
		}
	}

	func ready() async throws(any Error) -> String {
		guard let task = startup.withLock({ $0 }) else { throw DemoFailure.notConnected }
		return try await task.value
	}

	func stop() async throws(any Error) {
		let task = startup.withLock { $0 }
		task?.cancel()
		defer { startup.withLock { $0 = nil } }
		// Disconnect first wakes authorization/endpoint waiters. Join startup before
		// releasing the reservation, so a later foreground cannot overlap this one.
		var shutdownError: any Error?
		do { try await runtime.disconnect() } catch { shutdownError = error }
		_ = await task?.result
		if let shutdownError { throw shutdownError }
	}

	func probe(host: String) async throws(any Error) -> String {
		try await runtime.probe(host: host)
	}
}
