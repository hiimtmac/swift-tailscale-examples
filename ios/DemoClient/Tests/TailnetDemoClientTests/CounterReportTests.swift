// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Foundation
import TailnetDemoClient
import Testing

private struct ConnectionLost: Error, CustomStringConvertible {
	var description: String { "The network connection was lost." }
}

@Suite("Counter outcomes")
struct CounterOutcomeTests {
	@Test(
		"Each response is classified on its own",
		arguments: [
			(200, #"{"count":7}"#, CounterOutcome.count(7)),
			(503, #"{"count":8}"#, .unexpectedHTTPStatus(503)),
			(200, #"{"total":8}"#, .invalidResponse),
			(200, "not json", .invalidResponse),
			(200, "", .invalidResponse),
		] as [(Int, String, CounterOutcome)]
	)
	func classification(status: Int, body: String, expected: CounterOutcome) {
		#expect(CounterOutcome(status: status, body: Data(body.utf8)) == expected)
	}

	@Test("A response that is not HTTP is invalid")
	func notHTTP() {
		#expect(CounterOutcome(status: nil, body: Data(#"{"count":7}"#.utf8)) == .invalidResponse)
	}

	@Test("A thrown exchange is a transport failure with the error's description")
	func transport() async {
		let outcome = await CounterOutcome.request { () throws(any Error) -> (body: Data, status: Int?) in
			throw ConnectionLost()
		}
		#expect(outcome == .transportFailure("The network connection was lost."))
		#expect(outcome.count == nil)
	}
}

@Suite("Counter report")
struct CounterReportTests {
	/// Regression: the report took success from the screen's last count, so failures after a success
	/// were written as that count again.
	@Test("Failures after a success are recorded as failures")
	func successThenFailures() async {
		var responses: [Result<(body: Data, status: Int?), ConnectionLost>] = [
			.success((Data(#"{"count":7}"#.utf8), 200)),
			.success((Data(#"{"count":7}"#.utf8), 503)),
			.failure(ConnectionLost()),
			.success((Data("<html>".utf8), 200)),
			.success((Data(#"{"count":8}"#.utf8), 200)),
		]
		var report = CounterReport()
		while !responses.isEmpty {
			let next = responses.removeFirst()
			let outcome = await CounterOutcome.request { () throws(any Error) in try next.get() }
			report.record(outcome, elapsed: .milliseconds(5))
		}
		#expect(
			report.outcomes == [
				.count(7),
				.unexpectedHTTPStatus(503),
				.transportFailure("The network connection was lost."),
				.invalidResponse,
				.count(8),
			]
		)
		#expect(
			report.summary
				== [
					"count=7 in 0.005 seconds",
					"failed in 0.005 seconds: The server returned HTTP 503.",
					"failed in 0.005 seconds: The network connection was lost.",
					"failed in 0.005 seconds: The server returned an invalid counter response.",
					"count=8 in 0.005 seconds",
				].joined(separator: " | ")
		)
	}
}
