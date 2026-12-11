// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import PlatformFoundation
@testable import TailnetDemoCore
import Testing

struct DemoRuntimeTests {
	@Test func missingEnrollmentKeyDoesNotStartServices() async throws {
		let runtime = DemoRuntime()
		let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
		defer {
			do { try FileManager.default.removeItem(at: directory) } catch { Issue.record(error) }
		}
		await #expect(throws: DemoFailure.authKeyRequired) {
			try await runtime.connect(stateDirectory: directory.path, authKey: "")
		}
		try await runtime.disconnect()
		try await runtime.disconnect()
		await #expect(throws: DemoFailure.notConnected) { try await runtime.probe(host: "unused.ts.net") }
	}

	@Test func enrolledInstallationRequiresItsIdentity() async throws {
		let runtime = DemoRuntime()
		let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
		defer {
			do { try FileManager.default.removeItem(at: directory) } catch { Issue.record(error) }
		}
		let store = try DemoStore(path: directory.path)
		try store.markEnrolled()
		await #expect(throws: DemoFailure.identityMissing) {
			try await runtime.connect(stateDirectory: directory.path, authKey: "")
		}
		try await runtime.disconnect()
	}

	@Test func relativeStoragePathIsRejected() throws {
		#expect(throws: DemoFailure.invalidStateDirectory) { try DemoStore(path: "relative") }
	}

	@Test func immediateStopJoinsReservedStartup() async throws {
		let controller = DemoController()
		let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
		try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
		defer {
			do { try FileManager.default.removeItem(at: directory) } catch { Issue.record(error) }
		}
		for _ in 0..<25 {
			try controller.begin(stateDirectory: directory.path, authKey: "")
			try await controller.stop()
			await #expect(throws: DemoFailure.notConnected) { try await controller.ready() }
		}
	}
}
