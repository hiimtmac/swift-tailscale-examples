// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

/// The process-wide counter shared by the HTTPS routes, the SSH admin commands and the gRPC
/// counter service.
public actor DemoCounter {
	public private(set) var value = 0

	public init() {}

	/// Adds one and returns the new count.
	///
	/// - Throws: ``DemoCounterExhausted`` when the count is already `Int.max`;
	///   the count is unchanged until it is reset or set lower.
	public func increment() throws(DemoCounterExhausted) -> Int {
		guard value < .max else { throw DemoCounterExhausted() }
		value += 1
		return value
	}

	func reset() {
		value = 0
	}

	/// Replaces the count; callers have already rejected negative values.
	func set(_ newValue: Int) {
		precondition(newValue >= 0)
		value = newValue
	}
}

/// The counter is at `Int.max` and cannot be incremented.
public struct DemoCounterExhausted: Error, Hashable, Sendable {
	/// A description that HTTP routes can return to clients.
	public static let message = "The counter is at its maximum value; reset it or set it lower."

	public init() {}
}
