// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ElementaryUI
import JavaScriptEventLoop

@main
struct BrowserDemo {
	@MainActor
	static func main() {
		JavaScriptEventLoop.installGlobalExecutor()
		Application(CounterView()).mount(in: "#app")
	}
}
