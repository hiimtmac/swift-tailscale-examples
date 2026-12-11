// Copyright (c) Tailscale Inc & AUTHORS
// SPDX-License-Identifier: BSD-3-Clause

import ElementaryUI
import Reactivity
import TailscaleBrowser

@View @MainActor
struct CounterView {
	@State var model = BrowserDemoModel()

	var body: some View {
		div(.class("brand")) { "Swift Tailnet / Browser demo" }
		h1 { "Your tailnet, in this tab." }
		p(.class("intro")) {
			"Connect to your HTTPS counter. Enroll once, then reconnect with the identity saved in this browser."
		}
		div(.class("card")) {
			label {
				"Server hostname"
				input(.type(.text), .id("hostname"), .autocomplete(.off), .placeholder("hb.example.ts.net"))
					.bindValue(#Binding(model.hostname))
					.attributes(.disabled, when: model.busy || model.connected)
			}
			if !model.connected {
				label {
					"Auth key"
					input(.type(.password), .id("auth-key"), .autocomplete(.off))
						.bindValue(#Binding(model.authKey))
						.attributes(.disabled, when: model.busy)
				}
				p(.class("hint")) { "Used for enrollment only. Leave empty to reconnect with a saved identity." }
				label {
					"Control server (optional)"
					input(
						.type(.url),
						.id("control-url"),
						.autocomplete(.off),
						.placeholder(BrowserConfiguration.hostedControlURL)
					)
					.bindValue(#Binding(model.controlURL))
					.attributes(.disabled, when: model.busy)
				}
				p(.class("hint")) {
					"Leave empty for Tailscale. Self-hosted servers must allow this page's origin (CORS)."
				}
				button(.id("connect")) { "Connect" }
					.attributes(.disabled, when: model.busy)
					.onClick { model.connect() }
				button(.class("secondary"), .id("forget")) { "Forget identity" }
					.attributes(.disabled, when: model.busy)
					.onClick { model.forget() }
			} else {
				button(.class("secondary"), .id("disconnect")) { "Disconnect" }
					.onClick { model.disconnect() }
			}
			p(.id("status")) { model.status }
			if let loginURL = model.loginURL {
				p {
					a(.id("login"), .href(loginURL), .target(.blank)) { "Open the login page" }
				}
			}
			if let nodeID = model.nodeID {
				p(.class("identity"), .id("node-id")) { "Browser node \(nodeID)" }
			}
			div(.class("counter")) {
				p(.class("counter-label")) { "Server counter" }
				span(.id("count")) { model.count.map { String($0) } ?? "—" }
				button(.id("increment")) { "Increment counter" }
					.attributes(.disabled, when: !model.connected || model.busy)
					.onClick { model.increment() }
			}
		}
		footer { "The auth key is never saved. Your node identity stays in this browser’s local storage." }
			.task { await model.run() }
			.onDisappear { model.disconnect() }
	}
}
