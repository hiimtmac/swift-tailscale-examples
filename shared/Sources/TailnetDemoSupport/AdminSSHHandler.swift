// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import NIOCore
import NIOSSH
import TailscaleSSH

/// Accepts one admin command per session from a known tailnet peer holding the authorized key.
/// Terminals, shells and subsystems are refused: this is a command port, not a login.
struct AdminSSHHandler: SSHConnectionHandler {
	let knownPeer: Bool
	let authorizedKey: NIOSSHPublicKey
	let user: String
	let counter: DemoCounter
	let peer: any CounterPeer?

	var authenticationMethods: NIOSSHAvailableUserAuthenticationMethods { .publicKey }

	func authenticate(
		_ request: NIOSSHUserAuthenticationRequest
	) async throws(any Error) -> NIOSSHUserAuthenticationOutcome {
		guard knownPeer, request.username == user, case .publicKey(let offered) = request.request,
			offered.publicKey == authorizedKey
		else { return .failure }
		return .success
	}

	func handle(_ session: SSHSession) async throws(any Error) {
		for try await event in session.events {
			switch event {
			case .request(let request):
				guard case .execute(let commandLine) = request.kind else {
					try await request.reply(accepting: false)
					continue
				}
				try await request.reply(accepting: true)
				let context = AdminContext(counter: counter, peer: peer) { text, stderr throws(any Error) in
					try await session.write(ByteBuffer(string: text), stderr: stderr)
				}
				let status = try await AdminDispatcher.execute(commandLine, in: context)
				try await session.sendExitStatus(UInt32(bitPattern: status))
				try await session.finishSending()
				return
			case .eof, .closed: return
			case .data, .resize, .signal: break
			}
		}
	}
}
