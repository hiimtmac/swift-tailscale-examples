// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import PlatformFoundation

struct DemoPaths: Sendable {
	let directory: URL

	/// Each server kind keeps its own node identity, so both can run at once.
	static func defaultDirectory(hostname: String) -> String {
		"~/.local/share/swift-tailscale-demo/\(hostname)"
	}

	var identityFile: URL { directory.appending(path: "node-state.json") }
	var enrollmentMarker: URL { directory.appending(path: "enrolled") }
	var certificateDirectory: URL {
		directory.appending(path: "certificates", directoryHint: .isDirectory)
	}

	private static func expandingHomeDirectory(in path: String) -> String {
		guard path == "~" || path.hasPrefix("~/") else { return path }
		let home = FileManager.default.homeDirectoryForCurrentUser
		guard path != "~" else { return home.path }
		return home.appending(path: String(path.dropFirst(2))).path
	}

	init(stateDirectory: String) throws(any Error) {
		let expanded = Self.expandingHomeDirectory(in: stateDirectory)
		directory = URL(fileURLWithPath: expanded, isDirectory: true)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
	}

	var hasIdentity: Bool {
		FileManager.default.fileExists(atPath: identityFile.path)
	}

	var isEnrolled: Bool {
		FileManager.default.fileExists(atPath: enrollmentMarker.path)
	}

	func requireEnrolled() throws(DemoFailure) {
		guard hasIdentity else { throw .missingIdentity }
		guard isEnrolled else { throw .notEnrolled }
	}

	func authKey(file: String?) throws(any Error) -> String {
		guard let file, !file.isEmpty else { throw DemoFailure.authKeyFileRequired }
		let key = try contents(of: file)
		guard !key.isEmpty else { throw DemoFailure.authKeyFileEmpty }
		return key
	}

	/// Reads a small UTF-8 credential file, expanding `~` and trimming surrounding whitespace.
	func contents(of file: String) throws(any Error) -> String {
		let expandedFile = Self.expandingHomeDirectory(in: file)
		let contents = try String(contentsOfFile: expandedFile, encoding: .utf8)
		return String(
			contents.drop(while: { $0.isWhitespace }).reversed().drop(while: { $0.isWhitespace }).reversed()
		)
	}

	func markEnrolled() throws(any Error) {
		try Data("authorized\n".utf8).write(to: enrollmentMarker, options: .atomic)
	}
}

enum DemoFailure: Error, CustomStringConvertible, Sendable {
	case authKeyFileRequired
	case authKeyFileEmpty
	case missingIdentity
	case notEnrolled
	case interactiveAuthorizationRequired
	case machineApprovalRequired
	case keyExpired
	case sshHostKeyUnwritable
	case sshHostKeyMalformed
	case noPeer
	case peerTimedOut
	case invalidPeerCount

	var description: String {
		switch self {
		case .authKeyFileRequired: "A tagged server auth key is required; pass --auth-key-file."
		case .authKeyFileEmpty: "The auth-key file is empty."
		case .missingIdentity: "The enrolled marker exists, but the node identity file is missing."
		case .notEnrolled: "No saved enrollment. Run the enroll command first."
		case .interactiveAuthorizationRequired:
			"The control plane requested interactive authorization; this demo uses auth keys only."
		case .machineApprovalRequired:
			"A tailnet administrator must approve this device before it can reach peers."
		case .keyExpired: "The node key expired. Extend it in the admin console, or restart to register a new key."
		case .sshHostKeyUnwritable: "The SSH host-key file could not be created in the state directory."
		case .sshHostKeyMalformed: "The SSH host-key file must contain exactly 64 hexadecimal digits."
		case .noPeer: "No peer server is configured; start this server with --peer."
		case .peerTimedOut: "The peer server did not answer in time."
		case .invalidPeerCount: "The peer server returned a negative or out-of-range count."
		}
	}
}
