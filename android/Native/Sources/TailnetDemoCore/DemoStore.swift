// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import PlatformFoundation

struct DemoStore: Sendable {
	let directory: URL

	var identityFile: URL { directory.appending(path: "node-state.json") }
	var enrollmentMarker: URL { directory.appending(path: "enrolled") }
	var hasIdentity: Bool { FileManager.default.fileExists(atPath: identityFile.path) }
	var isEnrolled: Bool { FileManager.default.fileExists(atPath: enrollmentMarker.path) }

	init(path: String) throws(any Error) {
		guard path.hasPrefix("/") else { throw DemoFailure.invalidStateDirectory }
		directory = URL(filePath: path, directoryHint: .isDirectory)
		try FileManager.default.createDirectory(
			at: directory,
			withIntermediateDirectories: true,
			attributes: [.posixPermissions: 0o700]
		)
	}

	func markEnrolled() throws(any Error) {
		try Data("authorized\n".utf8).write(to: enrollmentMarker, options: .atomic)
	}
}
