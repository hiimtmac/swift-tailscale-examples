// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import SwiftUI

@main
struct TailnetDemoApp: App {
	@State private var model = DemoModel()

	var body: some Scene {
		WindowGroup {
			ContentView(model: model)
		}
	}
}
