// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ArgumentParser
import AsyncHTTPClient
import NIOCore
import NIOHTTP1
import PlatformFoundation

/// Options shared by the commands that call a demo server.
struct ServerOptions: ParsableArguments {
	@Option(help: "The server's full MagicDNS name, such as hb.example.ts.net or vapor.example.ts.net.")
	var server: String

	@Option(help: "Directory containing the persistent node identity.")
	var stateDirectory = ClientState.defaultDirectory

	mutating func validate() throws(ValidationError) {
		guard let name = Self.magicDNSName(server) else {
			throw ValidationError("--server must be a full MagicDNS hostname, such as hb.example.ts.net.")
		}
		server = name
	}

	/// Returns the canonical form of a full MagicDNS hostname, or `nil` when
	/// `name` is not one.
	///
	/// Like the library's resolver, this ignores case and one trailing dot. Every
	/// label must be 1–63 ASCII letters, digits or interior hyphens, so URL
	/// delimiters, user-info, percent-encoding and empty labels cannot reach the
	/// request URL.
	static func magicDNSName(_ name: String) -> String? {
		let name = (name.last == "." ? name.dropLast() : name[...]).lowercased()
		let labels = name.split(separator: ".", omittingEmptySubsequences: false)
		guard name.utf8.count <= 253, labels.count >= 4, labels.suffix(2) == ["ts", "net"],
			labels.allSatisfy(isHostnameLabel)
		else { return nil }
		return name
	}

	private static func isHostnameLabel(_ label: Substring) -> Bool {
		(1...63).contains(label.utf8.count) && label.first != "-" && label.last != "-"
			&& label.utf8.allSatisfy { byte in
				(UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
					|| (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: "-")
			}
	}

	/// The HTTPS URL for `path` on the validated server.
	func url(path: String) -> String {
		"https://\(server)\(path)"
	}

	func enrolledState() throws(any Error) -> ClientState {
		let state = try ClientState(directory: stateDirectory)
		guard state.isEnrolled else { throw ClientFailure.notEnrolled }
		guard state.hasIdentity else { throw ClientFailure.missingIdentity }
		return state
	}

	/// Sends one request to the server over HTTPS and returns its body.
	func call(_ method: HTTPMethod, path: String) async throws(any Error) -> ByteBuffer {
		let options = self
		return try await ClientSession(state: enrolledState(), authKey: nil).run { _, client throws(any Error) in
			try await options.send(method, path: path, with: client)
		}
	}

	/// Sends one request through a session's client and returns its body.
	func send(_ method: HTTPMethod, path: String, with client: HTTPClient) async throws(any Error) -> ByteBuffer {
		var request = HTTPClientRequest(url: url(path: path))
		request.method = method
		let response: HTTPClientResponse
		do {
			response = try await client.execute(request, timeout: .seconds(30))
		} catch let error as HTTPClientError where error == .invalidProxyResponse {
			// The local proxy refuses a CONNECT it cannot complete over the tailnet.
			throw ClientFailure.unreachable(server)
		}
		guard response.status == .ok else { throw ClientFailure.unexpectedStatus(response.status.code) }
		do {
			return try await response.body.collect(upTo: 64 * 1024)
		} catch is NIOTooManyBytesError {
			throw ClientFailure.responseTooLarge
		}
	}
}

struct CountCommand: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "count",
		abstract: "Increment the server's counter over HTTPS and print the new count."
	)

	@OptionGroup var options: ServerOptions

	mutating func run() async throws(any Error) {
		let body = try await options.call(.POST, path: "/api/count")
		let reply = try JSONDecoder().decode(CounterReply.self, from: Data(body.readableBytesView))
		print(reply.count)
	}
}

struct HealthCommand: AsyncParsableCommand {
	static let configuration = CommandConfiguration(
		commandName: "health",
		abstract: "Check that the server answers over HTTPS."
	)

	@OptionGroup var options: ServerOptions

	mutating func run() async throws(any Error) {
		let body = try await options.call(.GET, path: "/health")
		print(String(decoding: body.readableBytesView, as: UTF8.self), terminator: "")
	}
}

/// The servers' `POST /api/count` response, decoded with standard Codable like the app clients.
struct CounterReply: Decodable, Sendable {
	let count: Int
}
