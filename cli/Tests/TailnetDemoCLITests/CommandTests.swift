// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import PlatformFoundation
@testable import TailnetDemoCLI
import Testing

@Suite("CLI arguments")
struct CommandTests {
	@Test(
		"Full MagicDNS server names are accepted",
		arguments: ["hb.example.ts.net", "vapor.example.ts.net"]
	)
	func accepted(_ server: String) throws(any Error) {
		let command = try CountCommand.parse(["--server", server])
		#expect(command.options.server == server)
	}

	@Test(
		"Case and one trailing dot are normalized like the resolver",
		arguments: [
			("HB.Example.TS.net", "hb.example.ts.net"), ("hb.example.ts.net.", "hb.example.ts.net"),
			("my-node1.tail-scale.ts.net", "my-node1.tail-scale.ts.net"),
		]
	)
	func normalized(_ server: String, _ expected: String) throws(any Error) {
		let command = try CountCommand.parse(["--server", server])
		#expect(command.options.server == expected)
	}

	@Test(
		"Short, wildcard, URL and non-tailnet names are rejected",
		arguments: [
			"hb", "ts.net", "example.ts.net", "*.example.ts.net", "https://hb.example.ts.net", "hb.example.com",
			"hb.example.ts.net#ignored.ts.net", "hb.example.ts.net?ignored.ts.net", "user@hb.example.ts.net",
			"hb.example.ts.net:8443", "hb%2eexample.ts.net", "hb%40example.ts.net", "hb..example.ts.net",
			".hb.example.ts.net", "hb.example.ts.net..", "-hb.example.ts.net", "hb-.example.ts.net",
			"hb_1.example.ts.net", "hb example.ts.net", "hé.example.ts.net", "",
			String(repeating: "a", count: 64) + ".example.ts.net",
			Array(repeating: String(repeating: "a", count: 62), count: 4).joined(separator: ".") + ".ts.net",
		]
	)
	func rejected(_ server: String) {
		#expect(throws: (any Error).self) { try HealthCommand.parse(["--server", server]) }
	}

	@Test("Label and name length limits are inclusive")
	func lengthLimits() {
		let label = String(repeating: "a", count: 63)
		#expect(ServerOptions.magicDNSName("\(label).example.ts.net") != nil)
		let longest =
			Array(repeating: label, count: 3).joined(separator: ".") + "." + String(repeating: "b", count: 54)
			+ ".ts.net"
		#expect(longest.utf8.count == 253)
		#expect(ServerOptions.magicDNSName(longest) == longest)
	}

	@Test("The request URL keeps the server as host and the API path intact")
	func requestURL() throws(any Error) {
		let command = try CountCommand.parse(["--server", "HB.example.ts.net."])
		let url = try #require(URL(string: command.options.url(path: "/api/count")))
		#expect(url.host == "hb.example.ts.net")
		#expect(url.path == "/api/count")
		#expect(url.query == nil && url.fragment == nil && url.user == nil && url.port == nil)
	}

	@Test(
		"Latency options are bounded",
		arguments: [
			["--requests", "0"], ["--concurrency", "0"], ["--concurrency", "65"],
			["--requests", "2", "--concurrency", "3"],
		]
	)
	func latencyBounds(_ arguments: [String]) {
		#expect(throws: (any Error).self) { try LatencyCommand.parse(["--server", "hb.example.ts.net"] + arguments) }
	}

	@Test("Latency percentiles use the nearest rank")
	func latencySummary() {
		let summary = LatencySummary(durations: (1...100).reversed().map { .milliseconds($0) }, elapsed: .seconds(2))
		#expect(summary.count == 100)
		#expect(summary.minimum == .milliseconds(1) && summary.maximum == .milliseconds(100))
		#expect(
			summary.p50 == .milliseconds(50) && summary.p90 == .milliseconds(90) && summary.p99 == .milliseconds(99)
		)
		#expect(summary.requestsPerSecond == 50)
		#expect(
			summary.description
				== "requests=100 min=1.00ms p50=50.00ms p90=90.00ms p99=99.00ms max=100.00ms rate=50.0/s"
		)
		let one = LatencySummary(durations: [.microseconds(1500)], elapsed: .milliseconds(4))
		#expect(one.p50 == .microseconds(1500) && one.p99 == .microseconds(1500))
		#expect(one.description == "requests=1 min=1.50ms p50=1.50ms p90=1.50ms p99=1.50ms max=1.50ms rate=250.0/s")
	}

	@Test("The counter reply decodes the servers' JSON")
	func reply() throws(any Error) {
		#expect(try JSONDecoder().decode(CounterReply.self, from: Data(#"{"count":7}"#.utf8)).count == 7)
	}
}
