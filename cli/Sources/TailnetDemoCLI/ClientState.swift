// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import PlatformFoundation

/// The client's persistent node identity, kept apart from the servers' state.
struct ClientState: Sendable {
	static let defaultDirectory = "~/.local/share/swift-tailscale-demo/cli"

	let directory: URL

	var identityFile: URL { directory.appending(path: "node-state.json") }
	var enrollmentMarker: URL { directory.appending(path: "enrolled") }

	init(directory path: String) throws(any Error) {
		directory = URL(fileURLWithPath: Self.expandingHomeDirectory(in: path), isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
	}

	var hasIdentity: Bool { FileManager.default.fileExists(atPath: identityFile.path) }
	var isEnrolled: Bool { FileManager.default.fileExists(atPath: enrollmentMarker.path) }

	func markEnrolled() throws(any Error) {
		try Data("authorized\n".utf8).write(to: enrollmentMarker, options: .atomic)
	}

	/// Reads a UTF-8 auth-key file, expanding `~` and trimming surrounding whitespace.
	static func authKey(file: String) throws(any Error) -> String {
		let contents = try String(contentsOfFile: expandingHomeDirectory(in: file), encoding: .utf8)
		let key = String(
			contents.drop(while: { $0.isWhitespace }).reversed().drop(while: { $0.isWhitespace }).reversed()
		)
		guard !key.isEmpty else { throw ClientFailure.authKeyFileEmpty }
		return key
	}

	static func expandingHomeDirectory(in path: String) -> String {
		guard path == "~" || path.hasPrefix("~/") else { return path }
		let home = FileManager.default.homeDirectoryForCurrentUser
		guard path != "~" else { return home.path }
		return home.appending(path: String(path.dropFirst(2))).path
	}
}

enum ClientFailure: Error, CustomStringConvertible, Sendable {
	case authKeyFileEmpty
	case authKeyFileRequired
	case missingIdentity
	case notEnrolled
	case interactiveAuthorizationRequired
	case machineApprovalRequired
	case keyExpired
	case unexpectedStatus(UInt)
	case responseTooLarge
	case unreachable(String)

	var description: String {
		switch self {
		case .authKeyFileEmpty: "The auth-key file is empty."
		case .authKeyFileRequired: "A client auth key is required for the first enrollment; pass --auth-key-file."
		case .missingIdentity: "The enrolled marker exists, but the node identity file is missing."
		case .notEnrolled: "No saved enrollment. Run the enroll command first."
		case .interactiveAuthorizationRequired:
			"The control plane requested interactive authorization; this demo uses auth keys only."
		case .machineApprovalRequired:
			"A tailnet administrator must approve this device before it can reach peers."
		case .keyExpired: "The node key expired. Extend it in the admin console, or restart to register a new key."
		case .unexpectedStatus(let status): "The server returned HTTP \(status)."
		case .responseTooLarge: "The server's response was larger than expected."
		case .unreachable(let server):
			"The tailnet could not reach \(server). Check the name, that the server is running and the tailnet policy."
		}
	}
}
