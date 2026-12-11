// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

public import Foundation

/// The result of one increment request, decided from that request's own response.
public enum CounterOutcome: Sendable, Equatable, CustomStringConvertible {
	case count(Int)
	case unexpectedHTTPStatus(Int)
	case invalidResponse
	/// The request failed before a response arrived; holds the error's description.
	case transportFailure(String)

	/// Sends one request through `exchange`, which returns the response body and its HTTP status,
	/// or `nil` for a response that is not HTTP.
	public static func request(
		_ exchange: () async throws(any Error) -> (body: Data, status: Int?)
	) async -> CounterOutcome {
		let response: (body: Data, status: Int?)
		do {
			response = try await exchange()
		} catch {
			return .transportFailure("\(error)")
		}
		return CounterOutcome(status: response.status, body: response.body)
	}

	/// Classifies a received response: HTTP 200 with a `{"count": n}` body is a count.
	public init(status: Int?, body: Data) {
		guard let status else {
			self = .invalidResponse
			return
		}
		guard status == 200 else {
			self = .unexpectedHTTPStatus(status)
			return
		}
		do {
			self = try .count(JSONDecoder().decode(CounterResponse.self, from: body).count)
		} catch {
			self = .invalidResponse
		}
	}

	public var count: Int? {
		guard case .count(let count) = self else { return nil }
		return count
	}

	public var description: String {
		switch self {
		case .count(let count): "The server counted \(count)."
		case .unexpectedHTTPStatus(let status): "The server returned HTTP \(status)."
		case .invalidResponse: "The server returned an invalid counter response."
		case .transportFailure(let error): error
		}
	}
}

private struct CounterResponse: Decodable {
	let count: Int
}
