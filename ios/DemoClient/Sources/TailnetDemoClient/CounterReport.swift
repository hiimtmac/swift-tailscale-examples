// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

/// One server's automatic-request outcomes, in order, for `demo-result.json`.
public struct CounterReport: Sendable {
	public private(set) var outcomes: [CounterOutcome] = []
	private var entries: [String] = []

	public init() {}

	/// Records a request's own outcome and duration.
	public mutating func record(_ outcome: CounterOutcome, elapsed: Duration) {
		outcomes.append(outcome)
		entries.append(
			outcome.count.map { "count=\($0) in \(elapsed)" } ?? "failed in \(elapsed): \(outcome)"
		)
	}

	/// The entries joined as `count=7 in 0.35 seconds | failed in …: The server returned HTTP 503.`
	public var summary: String {
		entries.joined(separator: " | ")
	}
}
