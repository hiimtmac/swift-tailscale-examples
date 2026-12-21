// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

enum DemoFailure: Error, CustomStringConvertible, Equatable {
	case alreadyRunning
	case notConnected
	case authKeyRequired
	case identityMissing
	case invalidStateDirectory
	case machineApprovalRequired
	case interactiveAuthorizationRequired
	case keyExpired

	var description: String {
		switch self {
		case .alreadyRunning: "A foreground node session already exists."
		case .notConnected: "The node is not connected."
		case .authKeyRequired: "Enter a preauthorized Tailscale auth key for first enrollment."
		case .identityMissing: "The enrollment marker exists but the saved node identity is missing."
		case .invalidStateDirectory: "Supply an absolute path in the Android app's private storage."
		case .machineApprovalRequired: "A tailnet administrator must approve this node."
		case .interactiveAuthorizationRequired: "This demo needs an auth key; browser login is not implemented."
		case .keyExpired: "The node key expired. Extend it in the admin console, or restart to register a new key."
		}
	}
}
