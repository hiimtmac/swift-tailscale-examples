// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import Tailscale

struct EnrollCommand: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "enroll",
		abstract: "Enroll this machine's persistent cli node or confirm its existing enrollment."
	)

	@Option(help: "File containing the client pre-auth key. Used only before enrollment is confirmed.")
	var authKeyFile: String?

	@Option(help: "Directory for the persistent node identity.")
	var stateDirectory = ClientState.defaultDirectory

	mutating func run() async throws(any Error) {
		let state = try ClientState(directory: stateDirectory)
		let previouslyEnrolled = state.isEnrolled
		if previouslyEnrolled, !state.hasIdentity { throw ClientFailure.missingIdentity }
		let authKey: String?
		if previouslyEnrolled {
			authKey = nil
		} else {
			guard let authKeyFile, !authKeyFile.isEmpty else { throw ClientFailure.authKeyFileRequired }
			authKey = try ClientState.authKey(file: authKeyFile)
		}
		try await ClientSession(state: state, authKey: authKey).run { node, _ throws(any Error) in
			try state.markEnrolled()
			print(previouslyEnrolled ? "Client is still enrolled." : "Client enrolled; identity saved.")
			let me = try await node.selfNode()
			try await print("Node: \(me.hostname) (\(node.ipv4Address()))")
		}
	}
}
