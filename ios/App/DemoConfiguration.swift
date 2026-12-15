// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import Foundation

/// Demo settings. A `demo-config.json` in the app's Documents directory (written by
/// a Simulator runner or Xcode's container tools) overrides the constants below:
/// `{"clientAuthKey": "tskey-auth-…", "serverURLs": ["https://hb.<tailnet>.ts.net/api/count",
/// "https://vapor.<tailnet>.ts.net/api/count"]}`. A single `"serverURL"` is also accepted.
struct DemoConfiguration: Sendable {
	// Prefer demo-config.json. An auth key compiled into an app ships to everyone
	// who has the binary and can be extracted: if you must, use a one-off,
	// ephemeral, pre-approved key, never a reusable one. Real apps should obtain
	// keys at runtime (or log in interactively) and keep node state in the Keychain.
	static let defaultClientAuthKey = "tskey-auth-REPLACE_WITH_CLIENT_KEY"
	static let defaultServerURLs = [
		"https://hb.example.ts.net/api/count", "https://vapor.example.ts.net/api/count",
	]

	let clientAuthKey: String?
	/// The counter servers the app can choose between, in display order.
	let servers: [URL]
	/// Development aid: increments to send automatically after connecting, with
	/// results written to Documents/demo-result.json.
	let autoRequests: Int
	/// Why an existing demo-config.json was not used. A missing file is not a
	/// problem; an unreadable or invalid one is reported instead of silently
	/// selecting the defaults.
	let fileProblem: String?

	private struct File: Decodable {
		var clientAuthKey: String?
		var serverURLs: [String]?
		var serverURL: String?
		var autoRequests: String?
	}

	static func load() -> DemoConfiguration {
		let file = URL.documentsDirectory.appending(path: "demo-config.json")
		var key = defaultClientAuthKey
		var servers = defaultServerURLs
		var autoRequests = 0
		var problem: String?
		do {
			let values = try JSONDecoder().decode(File.self, from: Data(contentsOf: file))
			key = values.clientAuthKey ?? key
			servers = values.serverURLs ?? values.serverURL.map { [$0] } ?? servers
			autoRequests = values.autoRequests.flatMap(Int.init) ?? 0
		} catch let error as CocoaError where error.code == .fileReadNoSuchFile {
			// No file: the constants above apply.
		} catch let error as DecodingError {
			problem = "demo-config.json is not valid: \(error)"
		} catch {
			problem = "demo-config.json could not be read: \(error.localizedDescription)"
		}
		return DemoConfiguration(
			clientAuthKey: key.hasPrefix("tskey-auth-") && !key.contains("REPLACE") ? key : nil,
			servers: servers.compactMap(Self.validServerURL),
			autoRequests: autoRequests,
			fileProblem: problem
		)
	}

	private static func validServerURL(_ text: String) -> URL? {
		guard let url = URL(string: text), url.scheme == "https", let host = url.host,
			host.hasSuffix(".ts.net"), !host.hasSuffix(".example.ts.net")
		else { return nil }
		return url
	}
}
