// swift-tools-version: 6.4

import PackageDescription

let languageSettings: [SwiftSetting] = [
	.strictMemorySafety(),
	.enableExperimentalFeature("Lifetimes"),
	.enableUpcomingFeature("ExistentialAny"),
	.enableUpcomingFeature("InternalImportsByDefault"),
	.enableUpcomingFeature("MemberImportVisibility"),
	.enableUpcomingFeature("ImmutableWeakCaptures"),
	.enableUpcomingFeature("NonisolatedNonsendingByDefault"),
	.enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
	name: "TailnetDemoHB",
	platforms: [.macOS(.v27)],
	products: [.executable(name: "tailnet-demo-server", targets: ["TailnetDemoHB"])],
	dependencies: [
		.package(url: "https://github.com/hiimtmac/swift-tailscale.git", branch: "main"),
		.package(url: "https://github.com/hiimtmac/swift-tailscale-hummingbird.git", branch: "main"),
		.package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
		.package(name: "TailnetDemoSupport", path: "../shared"),
		// hummingbird#959 (custom `ServerChildChannel.server`) is on main but not yet tagged.
		.package(
			url: "https://github.com/hummingbird-project/hummingbird.git",
			revision: "3be50d9eb03d2e26baca360c30c768fe561daefa",
			traits: []
		),
		.package(url: "https://github.com/swift-server/swift-service-lifecycle.git", exact: "2.13.0"),
		.package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.1"),
	],
	targets: [
		.executableTarget(
			name: "TailnetDemoHB",
			dependencies: [
				.product(name: "ArgumentParser", package: "swift-argument-parser"),
				.product(name: "TailnetDemoSupport", package: "TailnetDemoSupport"),
				.product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleHummingbird", package: "swift-tailscale-hummingbird"),
				.product(name: "TailscaleHTTPS", package: "swift-tailscale"),
				.product(name: "Hummingbird", package: "hummingbird"),
				.product(name: "NIOCore", package: "swift-nio"),
			],
			swiftSettings: languageSettings
		),
		.testTarget(
			name: "TailnetDemoHBTests",
			dependencies: [
				"TailnetDemoHB",
				.product(name: "TailnetDemoSupport", package: "TailnetDemoSupport"),
				.product(name: "Hummingbird", package: "hummingbird"),
			],
			swiftSettings: languageSettings
		),
	],
	swiftLanguageModes: [.v6]
)
