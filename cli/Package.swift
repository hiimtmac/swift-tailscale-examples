// swift-tools-version: 6.4
// swift-format-ignore-file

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
	name: "TailnetDemoCLI",
	platforms: [.macOS(.v27)],
	products: [.executable(name: "tailnet-demo-cli", targets: ["TailnetDemoCLI"])],
	dependencies: [
		.package(url: "https://github.com/hiimtmac/swift-tailscale.git", .upToNextMinor(from: "0.1.0")),
		.package(url: "https://github.com/hiimtmac/swift-tailscale-service-lifecycle.git", .upToNextMinor(from: "0.1.0")),
		.package(url: "https://github.com/hiimtmac/swift-tailscale-async-http-client.git", .upToNextMinor(from: "0.1.0")),
		.package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
		.package(url: "https://github.com/swift-server/async-http-client.git", exact: "1.37.0"),
		.package(url: "https://github.com/swift-server/swift-service-lifecycle.git", exact: "2.13.0"),
		.package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.1"),
	],
	targets: [
		.executableTarget(
			name: "TailnetDemoCLI",
			dependencies: [
				.product(name: "ArgumentParser", package: "swift-argument-parser"),
				.product(name: "AsyncHTTPClient", package: "async-http-client"),
				.product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
				.product(name: "UnixSignals", package: "swift-service-lifecycle"),
				.product(name: "PlatformFoundation", package: "swift-tailscale"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleAsyncHTTPClient", package: "swift-tailscale-async-http-client"),
				.product(name: "TailscaleServiceLifecycle", package: "swift-tailscale-service-lifecycle"),
				.product(name: "NIOCore", package: "swift-nio"),
				.product(name: "NIOHTTP1", package: "swift-nio"),
			],
			swiftSettings: languageSettings
		),
		.testTarget(
			name: "TailnetDemoCLITests",
			dependencies: [
				"TailnetDemoCLI",
				.product(name: "ArgumentParser", package: "swift-argument-parser"),
				.product(name: "PlatformFoundation", package: "swift-tailscale"),
			],
			swiftSettings: languageSettings
		),
	],
	swiftLanguageModes: [.v6]
)
