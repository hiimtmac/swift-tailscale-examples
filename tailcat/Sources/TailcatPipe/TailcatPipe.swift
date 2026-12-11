// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser

/// A netcat-style pipe over a Tailcat stream, compatible with the Go `tailcat`
/// CLI's default modes: `serve` accepts one connection and writes it to
/// standard output, as `tailcat` with no arguments does; `connect` sends
/// standard input and prints the reply, as `tailcat <address>` does.
@main
struct TailcatPipe: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "tailcat-pipe",
		abstract: "Pipe standard input and output over a Tailcat stream.",
		subcommands: [Serve.self, Connect.self]
	)
}
