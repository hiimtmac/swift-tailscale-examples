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
	name: "TailnetDemoCore",
	platforms: [.macOS(.v26)],
	products: [
		.library(name: "TailnetDemoCore", type: .dynamic, targets: ["TailnetDemoCore"])
	],
	dependencies: [
		.package(url: "https://github.com/hiimtmac/swift-tailscale.git", .upToNextMinor(from: "0.1.0"))
	],
	targets: [
		.target(
			name: "TailnetDemoCore",
			dependencies: [
				.product(name: "PlatformFoundation", package: "swift-tailscale"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleProxy", package: "swift-tailscale"),
			],
			swiftSettings: languageSettings
		),
		.testTarget(
			name: "TailnetDemoCoreTests",
			dependencies: ["TailnetDemoCore", .product(name: "PlatformFoundation", package: "swift-tailscale")],
			swiftSettings: languageSettings
		),
	],
	swiftLanguageModes: [.v6]
)
