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

// Search paths apply only to the bridge target, never the host generator tools.
// These flags locate a separately built Swift module; they change no diagnostics.
let coreDirectory = Context.environment["TAILNET_DEMO_CORE_BIN"]
let coreImportFlags =
	Context.environment["TAILNET_DEMO_CORE_IMPORT_FLAGS"]?.split(separator: "\u{001F}").map(String.init) ?? []
let bridgeSettings: [SwiftSetting] =
	languageSettings
	+ (coreDirectory.map {
		[.unsafeFlags(["-I", $0 + "/Modules"] + coreImportFlags)]
	} ?? [])
let bridgeLinkerSettings: [LinkerSetting] =
	coreDirectory.map {
		[.unsafeFlags(["-L", $0]), .linkedLibrary("TailnetDemoCore")]
	} ?? []

// This package consumes the already built TailnetDemoCore module and dynamic library.
// build.py supplies its module and linker search paths. Keeping the graphs separate
// preserves the core's reviewed SwiftSyntax 604 pin; swift-java 0.7 uses 603.
let package = Package(
	name: "TailnetDemoJNI",
	platforms: [.macOS(.v26)],
	products: [.library(name: "TailnetDemoJNI", type: .dynamic, targets: ["TailnetDemoJNI"])],
	dependencies: [
		.package(url: "https://github.com/swiftlang/swift-java.git", revision: "e673bb0dcd35a7a65719899da1ed336d7204d811")
	],
	targets: [
		.target(
			name: "TailnetDemoJNI",
			dependencies: [.product(name: "SwiftJava", package: "swift-java")],
			exclude: ["swift-java.config"],
			swiftSettings: bridgeSettings,
			linkerSettings: bridgeLinkerSettings,
			plugins: [.plugin(name: "JExtractSwiftPlugin", package: "swift-java")]
		)
	],
	swiftLanguageModes: [.v6]
)
