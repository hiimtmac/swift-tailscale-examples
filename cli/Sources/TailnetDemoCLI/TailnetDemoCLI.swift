// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser

@main
struct TailnetDemoCLI: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "tailnet-demo-cli",
		abstract: "Call the demo counter servers from a persistent tailnet node.",
		subcommands: [EnrollCommand.self, CountCommand.self, HealthCommand.self, LatencyCommand.self]
	)
}
