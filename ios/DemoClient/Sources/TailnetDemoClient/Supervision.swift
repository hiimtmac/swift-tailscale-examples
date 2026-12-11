// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

/// A supervised service returned while the foreground connection still needed it.
public struct ServiceStopped: Error, Equatable, CustomStringConvertible {
	public init() {}

	public var description: String { "The tailnet connection stopped." }
}

/// A one-shot request to end ``supervise(services:start:until:cleanup:)`` with its ordered
/// cleanup. Unlike task cancellation, it does not reach the services before `cleanup` runs.
public struct StopSignal: Sendable {
	private let stream: AsyncStream<Void>
	private let continuation: AsyncStream<Void>.Continuation

	public init() {
		(stream, continuation) = AsyncStream.makeStream(of: Void.self)
	}

	/// Requests the stop; later calls have no effect.
	public func request() {
		continuation.finish()
	}

	/// Returns `true` after ``request()``, or `false` if the waiting task is cancelled first.
	fileprivate func wait() async -> Bool {
		for await _ in stream {}
		return !Task.isCancelled
	}
}

/// Runs `services` and `start` together until the first terminal event, then cleans up.
///
/// Supervision ends at the first of: a requested `stop`, `start` throwing, any service returning
/// or throwing, or the caller's cancellation. A `start` that returns keeps its resource and does
/// not end supervision. Afterwards `start` is cancelled if it is still running, `cleanup`
/// receives the resource (`nil` if `start` never returned one), and the services are joined.
/// `cleanup` must stop them.
///
/// Prefer `stop` to cancellation for an expected end: the caller's cancellation also reaches
/// the services, which then stop alongside `cleanup` rather than after it.
///
/// - Throws: The error that ended supervision: `start`'s or a service's error,
///   ``ServiceStopped`` for a service that returned, or `CancellationError` for cancellation.
///   Returns normally after a requested stop.
public func supervise<Resource: Sendable>(
	services: [@Sendable () async throws(any Error) -> Void],
	start: @escaping @Sendable () async throws(any Error) -> Resource,
	until stop: StopSignal,
	cleanup: (Resource?) async -> Void
) async throws(any Error) {
	// swiftformat:disable:next redundantParens
	let (ended, endedSink) = AsyncStream.makeStream(of: (any Error)?.self)
	let cause = await withTaskGroup(of: Void.self) { running in
		for service in services {
			running.addTask {
				do {
					try await service()
					endedSink.yield(nil)
				} catch {
					endedSink.yield(error)
				}
			}
		}
		let (resource, cause) = await firstTerminalEvent(start: start, ended: ended, stop: stop)
		await cleanup(resource)
		endedSink.finish()
		return cause
	}
	if let cause { throw cause }
}

private enum ForegroundEvent<Resource: Sendable>: Sendable {
	case started(Resource)
	case stopRequested
	case ended(any Error)
}

/// Waits for the first terminal event while keeping `start`'s resource, then cancels and joins
/// the remaining foreground tasks. `start` returns its resource here rather than through a
/// stream, so it is kept even when another event ends supervision first. Returns a `nil` cause
/// for a requested stop.
private func firstTerminalEvent<Resource: Sendable>(
	start: @escaping @Sendable () async throws(any Error) -> Resource,
	ended: AsyncStream<any Error?>,
	stop: StopSignal
) async -> (Resource?, any Error?) {
	await withTaskGroup(of: ForegroundEvent<Resource>.self) { foreground in
		foreground.addTask {
			do {
				return try await .started(start())
			} catch {
				return .ended(error)
			}
		}
		foreground.addTask {
			// The iterator also ends when the caller is cancelled.
			for await serviceError in ended {
				return .ended(serviceError ?? ServiceStopped())
			}
			return .ended(CancellationError())
		}
		foreground.addTask {
			await stop.wait() ? .stopRequested : .ended(CancellationError())
		}
		var resource: Resource?
		var cause: any Error??
		for await event in foreground {
			switch event {
			case .started(let started):
				resource = started
			case .stopRequested where cause == nil:
				cause = .some(nil)
				foreground.cancelAll()
			case .ended(let error) where cause == nil:
				// The caller's cancellation also ends the services, which may report first.
				cause = Task.isCancelled ? CancellationError() : error
				foreground.cancelAll()
			case .stopRequested, .ended:
				break
			}
		}
		return (resource, cause ?? CancellationError())
	}
}
