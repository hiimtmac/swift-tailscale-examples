// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Crypto
import NIOSSH
@testable import TailnetDemoSupport
import Testing

@Suite("SSH admin authorization")
struct AdminAuthenticationTests {
	@Test("Only a known peer with the configured user and key is admitted", arguments: [false, true])
	func publicKey(_ known: Bool) async throws(any Error) {
		let allowed = NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey()).publicKey
		let other = NIOSSHPrivateKey(ed25519Key: Curve25519.Signing.PrivateKey()).publicKey
		let handler = AdminSSHHandler(
			knownPeer: known,
			authorizedKey: allowed,
			user: "admin",
			counter: DemoCounter(),
			peer: nil
		)
		for user in ["admin", "other"] {
			for key in [allowed, other] {
				let request = NIOSSHUserAuthenticationRequest(
					username: user,
					serviceName: "ssh-connection",
					request: .publicKey(.init(publicKey: key))
				)
				await expect(try handler.authenticate(request), accepted: known && user == "admin" && key == allowed)
			}
		}
		for request in [
			NIOSSHUserAuthenticationRequest.Request.none, .password(.init(password: "unapproved")),
		] {
			let attempt = NIOSSHUserAuthenticationRequest(
				username: "admin",
				serviceName: "ssh-connection",
				request: request
			)
			await expect(try handler.authenticate(attempt), accepted: false)
		}
	}

	private func expect(_ outcome: NIOSSHUserAuthenticationOutcome, accepted: Bool) {
		switch outcome {
		case .success: #expect(accepted)
		case .failure: #expect(!accepted)
		case .partialSuccess: Issue.record("The admin port must make a complete authorization decision")
		}
	}
}
