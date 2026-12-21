// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Foundation

struct DemoStore: Sendable {
	let directory: URL

	var identityFile: URL { directory.appending(path: "node-state.json") }
	var enrollmentMarker: URL { directory.appending(path: "enrolled") }

	init() throws(any Error) {
		guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
			throw DemoClientFailure.storageUnavailable
		}
		directory = base.appending(path: "TailnetDemo", directoryHint: .isDirectory)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
	}

	var hasIdentity: Bool {
		FileManager.default.fileExists(atPath: identityFile.path)
	}

	var isEnrolled: Bool {
		FileManager.default.fileExists(atPath: enrollmentMarker.path)
	}

	func markEnrolled() throws(any Error) {
		try Data("authorized\n".utf8).write(to: enrollmentMarker, options: .atomic)
	}
}

enum DemoClientFailure: Error, CustomStringConvertible, Sendable {
	case storageUnavailable
	case identityMissing
	case keyNotConfigured
	case serverURLNotConfigured
	case interactiveAuthorizationRequired
	case machineApprovalRequired
	case keyExpired

	var description: String {
		switch self {
		case .storageUnavailable: "The app's Application Support directory is unavailable."
		case .identityMissing: "The enrollment marker exists, but the saved node identity is missing."
		case .keyNotConfigured: "Set the client auth-key placeholder in DemoConfiguration.swift."
		case .serverURLNotConfigured: "Set the servers' full MagicDNS HTTPS URLs in DemoConfiguration.swift."
		case .interactiveAuthorizationRequired:
			"The control plane requires authorization. This demo enrolls with an auth key."
		case .machineApprovalRequired:
			"A tailnet administrator must approve this device before it can reach the servers."
		case .keyExpired: "The node key expired. Extend it in the admin console, or restart to register a new key."
		}
	}
}
