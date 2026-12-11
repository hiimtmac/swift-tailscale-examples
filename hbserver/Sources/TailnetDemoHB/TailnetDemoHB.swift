// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import TailnetDemoSupport

@main
struct TailnetDemoHB: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "tailnet-demo-server",
		abstract: "Enroll a Hummingbird server and serve a private HTTPS counter.",
		subcommands: [EnrollCommand<HummingbirdServer>.self, RunCommand<HummingbirdServer>.self]
	)
}
