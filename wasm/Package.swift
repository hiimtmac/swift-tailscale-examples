// swift-tools-version: 6.4
// swift-format-ignore-file

import PackageDescription

let package = Package(
	name: "BrowserDemo",
	dependencies: [
		.package(url: "https://github.com/hiimtmac/swift-tailscale.git", .upToNextMinor(from: "0.1.0")),
		.package(url: "https://github.com/hiimtmac/swift-tailscale-browser.git", branch: "main"),
		// Wasm consumer overrides; local mirrors also redirect transitive official URLs.
		.package(url: "https://github.com/apple/swift-nio.git", from: "2.106.0"),
		.package(url: "https://github.com/hiimtmac/swift-nio-ssl.git", revision: "2c4d29605486ae53bfb484fcd19623b12e861d75"),
		.package(url: "https://github.com/elementary-swift/elementary-ui", revision: "4314c6e27b13317721fc6ef61da72cfe31e16d31"),
		.package(url: "https://github.com/elementary-swift/elementary", exact: "0.9.0"),
		.package(url: "https://github.com/swiftwasm/JavaScriptKit.git", exact: "0.65.0"),
	],
	targets: [
		.executableTarget(
			name: "BrowserDemo",
			dependencies: [
				.product(name: "TailscaleBrowser", package: "swift-tailscale-browser"),
				.product(name: "ElementaryUI", package: "elementary-ui"),
				.product(name: "JavaScriptEventLoop", package: "JavaScriptKit"),
			],
			swiftSettings: [
				.strictMemorySafety(),
				.enableExperimentalFeature("Lifetimes"),
				.enableUpcomingFeature("ExistentialAny"),
				.enableUpcomingFeature("InternalImportsByDefault"),
				.enableUpcomingFeature("MemberImportVisibility"),
				.enableUpcomingFeature("ImmutableWeakCaptures"),
				.enableUpcomingFeature("NonisolatedNonsendingByDefault"),
				.enableUpcomingFeature("InferIsolatedConformances"),
			]
		)
	],
	swiftLanguageModes: [.v6]
)
