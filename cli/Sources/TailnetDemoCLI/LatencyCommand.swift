// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import AsyncHTTPClient
import NIOHTTP1

/// Times repeated health checks over one node session and pooled HTTPS
/// connections, so two servers can be compared through the same client and path.
struct LatencyCommand: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "latency",
		abstract: "Time repeated health checks over HTTPS and print latency percentiles."
	)

	@OptionGroup var options: ServerOptions

	@Option(help: "Number of timed requests, after one untimed warm-up request.")
	var requests = 200

	@Option(help: "Number of requests in flight at once.")
	var concurrency = 1

	mutating func validate() throws(ValidationError) {
		guard (1...100_000).contains(requests) else { throw ValidationError("--requests must be 1...100000.") }
		guard (1...64).contains(concurrency), concurrency <= requests else {
			throw ValidationError("--concurrency must be 1...64 and no more than --requests.")
		}
	}

	mutating func run() async throws(any Error) {
		let (options, requests, concurrency) = (options, requests, concurrency)
		let session = try ClientSession(state: options.enrolledState(), authKey: nil)
		let summary = try await session.run { _, client throws(any Error) in
			// The warm-up opens the pooled connection; the timed requests reuse it.
			_ = try await options.send(.GET, path: "/health", with: client)
			let clock = ContinuousClock()
			let start = clock.now
			let durations = try await withThrowingTaskGroup(of: [Duration].self) { group in
				for worker in 0..<concurrency {
					let share = requests / concurrency + (worker < requests % concurrency ? 1 : 0)
					group.addTask {
						var durations: [Duration] = []
						durations.reserveCapacity(share)
						for _ in 0..<share {
							let sent = clock.now
							_ = try await options.send(.GET, path: "/health", with: client)
							durations.append(sent.duration(to: clock.now))
						}
						return durations
					}
				}
				return try await group.reduce(into: []) { $0 += $1 }
			}
			return LatencySummary(durations: durations, elapsed: start.duration(to: clock.now))
		}
		print(summary.description)
	}
}

/// Nearest-rank percentiles of request durations and the overall request rate.
struct LatencySummary: CustomStringConvertible, Sendable {
	let count: Int
	let minimum: Duration
	let p50: Duration
	let p90: Duration
	let p99: Duration
	let maximum: Duration
	let requestsPerSecond: Double

	init(durations: [Duration], elapsed: Duration) {
		precondition(!durations.isEmpty && elapsed > .zero)
		let sorted = durations.sorted()
		func rank(_ percent: Int) -> Duration {
			// Nearest rank: ceil(count * percent / 100), as a zero-based index.
			sorted[max(0, (sorted.count * percent + 99) / 100 - 1)]
		}
		count = sorted.count
		minimum = sorted[0]
		p50 = rank(50)
		p90 = rank(90)
		p99 = rank(99)
		maximum = sorted[sorted.count - 1]
		requestsPerSecond = Double(count) / Self.seconds(elapsed)
	}

	var description: String {
		let values = [("min", minimum), ("p50", p50), ("p90", p90), ("p99", p99), ("max", maximum)]
			.map { "\($0.0)=\(Self.milliseconds($0.1))ms" }
			.joined(separator: " ")
		return "requests=\(count) \(values) rate=\(Self.rounded(requestsPerSecond, places: 1))/s"
	}

	private static func seconds(_ duration: Duration) -> Double {
		Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
	}

	private static func milliseconds(_ duration: Duration) -> String {
		rounded(seconds(duration) * 1000, places: 2)
	}

	private static func rounded(_ value: Double, places: Int) -> String {
		let scale = places == 1 ? 10.0 : 100.0
		let scaled = Int((value * scale).rounded())
		let fraction = String(scaled % Int(scale))
		let padded = String(repeating: "0", count: places - fraction.count) + fraction
		return "\(scaled / Int(scale)).\(padded)"
	}
}
