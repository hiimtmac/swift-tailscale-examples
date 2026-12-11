// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOSSH
import PlatformFoundation
@testable import TailnetDemoSupport
import Testing

@Suite("SSH host key persistence")
struct HostKeyTests {
	@Test("The host key is created owner-only once and then reused")
	func persistent() throws(any Error) {
		let directory = FileManager.default.temporaryDirectory
			.appending(path: "hb-host-key-\(UInt64.random(in: 0...UInt64.max))")
		defer { try? FileManager.default.removeItem(at: directory) }
		let paths = try DemoPaths(stateDirectory: directory.path)
		let first = try paths.sshHostKey()
		let second = try paths.sshHostKey()
		#expect(first.publicKey == second.publicKey)
		let attributes = try FileManager.default.attributesOfItem(atPath: paths.sshHostKeyFile.path)
		#expect(attributes[.posixPermissions] as? Int == 0o600)
	}

	@Test(
		"Malformed host-key seeds are rejected",
		arguments: ["", "0", String(repeating: "z", count: 64), String(repeating: "a", count: 66)]
	)
	func malformed(_ text: String) {
		#expect(throws: DemoFailure.self) { try DemoPaths.decodeSeed(text) }
	}

	@Test("Host-key seeds keep all 32 bytes")
	func seed() throws(any Error) {
		#expect(try DemoPaths.decodeSeed(String(repeating: "aB", count: 32)) == Array(repeating: 171, count: 32))
	}
}
