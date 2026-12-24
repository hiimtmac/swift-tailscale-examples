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
	name: "TailnetDemoVapor",
	platforms: [.macOS(.v27)],
	products: [.executable(name: "tailnet-demo-vapor", targets: ["TailnetDemoVapor"])],
	dependencies: [
		.package(url: "https://github.com/hiimtmac/swift-tailscale.git", branch: "main"),
		// Pinned with the Vapor forks below; see that adapter's README.
		.package(
			url: "https://github.com/hiimtmac/swift-tailscale-vapor.git",
			revision: "418e6e8239a5bb58711270045515a254deb86a05"
		),
		.package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
		.package(name: "TailnetDemoSupport", path: "../shared"),
		// Reviewed forks until the upstream changes are released; .swiftpm/configuration/mirrors.json
		// redirects the official URLs their manifests use.
		.package(
			url: "https://github.com/hiimtmac/vapor.git",
			revision: "de53fdb56fea461467e78601bf9ec08fed6b4415",
			traits: []
		),
		.package(
			url: "https://github.com/hiimtmac/swift-http-server.git",
			revision: "b7247c0e0ab160d9e36e8ad992d7c67d571fe4e2",
			traits: []
		),
		.package(
			url: "https://github.com/hiimtmac/swift-http-api-proposal.git",
			revision: "29ae69c9a68eff7fb739777988ea626def25583f"
		),
		.package(url: "https://github.com/swift-server/swift-service-lifecycle.git", exact: "2.13.0"),
		.package(url: "https://github.com/apple/swift-http-types.git", exact: "1.8.0", traits: []),
		.package(url: "https://github.com/vapor/routing-kit.git", exact: "5.0.0-beta.3"),
	],
	targets: [
		.executableTarget(
			name: "TailnetDemoVapor",
			dependencies: [
				.product(name: "ArgumentParser", package: "swift-argument-parser"),
				.product(name: "TailnetDemoSupport", package: "TailnetDemoSupport"),
				.product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleHTTPS", package: "swift-tailscale"),
				.product(name: "TailscaleVapor", package: "swift-tailscale-vapor"),
				.product(name: "Vapor", package: "vapor"),
				.product(name: "HTTPTypes", package: "swift-http-types"),
				.product(name: "RoutingKit", package: "routing-kit"),
			],
			swiftSettings: languageSettings
		),
		.testTarget(
			name: "TailnetDemoVaporTests",
			dependencies: [
				"TailnetDemoVapor",
				.product(name: "TailnetDemoSupport", package: "TailnetDemoSupport"),
				.product(name: "Vapor", package: "vapor"),
				.product(name: "HTTPTypes", package: "swift-http-types"),
			],
			swiftSettings: languageSettings
		),
	],
	swiftLanguageModes: [.v6]
)
