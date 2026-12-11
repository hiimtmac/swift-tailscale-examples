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
			revision: "fb56717d13d0c972a496c1799fba0095068419aa"
		),
		.package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
		.package(name: "TailnetDemoSupport", path: "../shared"),
		// Reviewed forks until the upstream changes are released; .swiftpm/configuration/mirrors.json
		// redirects the official URLs their manifests use.
		.package(
			url: "https://github.com/hiimtmac/vapor.git",
			revision: "d18c41f08ca0b902b21858315f6e0ae0710255c2",
			traits: []
		),
		.package(
			url: "https://github.com/hiimtmac/swift-http-server.git",
			revision: "30ec52ba4bba98200f91ffc6c2ccd6d1c21055b9",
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
