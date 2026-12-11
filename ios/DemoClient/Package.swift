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

/// The iOS demo's request outcomes and automatic report. It has no dependencies so its tests run
/// on any host with `swift test`, without the app or a Simulator.
let package = Package(
	name: "TailnetDemoClient",
	platforms: [.macOS(.v27), .iOS(.v27)],
	products: [.library(name: "TailnetDemoClient", targets: ["TailnetDemoClient"])],
	targets: [
		.target(name: "TailnetDemoClient", swiftSettings: languageSettings),
		.testTarget(
			name: "TailnetDemoClientTests",
			dependencies: [.target(name: "TailnetDemoClient")],
			swiftSettings: languageSettings
		),
	],
	swiftLanguageModes: [.v6]
)
