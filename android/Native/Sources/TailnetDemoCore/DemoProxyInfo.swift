// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import PlatformFoundation

/// A small serialized boundary keeps Swift-owned types out of generated Java APIs.
/// This value contains proxy credentials; never log or persist the encoded string.
struct DemoProxyInfo: Encodable, Sendable {
	let host: String
	let port: Int
	let username: String
	let password: String
	let newlyEnrolled: Bool
}
