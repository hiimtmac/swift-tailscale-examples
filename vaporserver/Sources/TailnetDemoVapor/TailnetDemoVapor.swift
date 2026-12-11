// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import TailnetDemoSupport

@main
struct TailnetDemoVapor: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "tailnet-demo-vapor",
		abstract: "Enroll a Vapor server and serve a private HTTPS counter.",
		subcommands: [EnrollCommand<VaporServer>.self, RunCommand<VaporServer>.self]
	)
}
