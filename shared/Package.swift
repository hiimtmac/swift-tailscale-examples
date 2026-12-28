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

/// Everything the Hummingbird and Vapor demo servers share: enrollment, the counter, SSH admin
/// commands and the gRPC counter service that keeps two servers in sync on request.
let package = Package(
	name: "TailnetDemoSupport",
	platforms: [.macOS(.v27)],
	products: [.library(name: "TailnetDemoSupport", targets: ["TailnetDemoSupport"])],
	dependencies: [
		.package(url: "https://github.com/hiimtmac/swift-tailscale.git", .upToNextMinor(from: "0.1.0")),
		.package(url: "https://github.com/hiimtmac/swift-tailscale-grpc.git", .upToNextMinor(from: "0.1.0")),
		.package(url: "https://github.com/hiimtmac/swift-tailscale-ssh.git", branch: "main"),
		.package(url: "https://github.com/hiimtmac/swift-tailscale-service-lifecycle.git", .upToNextMinor(from: "0.1.0")),
		.package(url: "https://github.com/apple/swift-argument-parser.git", exact: "1.8.2"),
		.package(url: "https://github.com/grpc/grpc-swift-2.git", exact: "2.4.4"),
		.package(url: "https://github.com/grpc/grpc-swift-nio-transport.git", exact: "2.13.3"),
		.package(url: "https://github.com/grpc/grpc-swift-protobuf.git", exact: "2.5.0"),
		.package(url: "https://github.com/apple/swift-protobuf.git", exact: "1.44.0", traits: []),
		.package(url: "https://github.com/swift-server/swift-service-lifecycle.git", exact: "2.13.0"),
		.package(url: "https://github.com/apple/swift-log.git", exact: "1.18.0"),
		.package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.1"),
		.package(url: "https://github.com/apple/swift-nio-ssl.git", exact: "2.39.1"),
		.package(url: "https://github.com/hiimtmac/swift-nio-ssh.git", revision: "b5ec5b2a4de9293e4076c0df8c6d026d15508ed3"),
		.package(url: "https://github.com/apple/swift-crypto.git", exact: "5.1.2"),
	],
	targets: [
		.target(
			name: "TailnetDemoSupport",
			dependencies: [
				.product(name: "ArgumentParser", package: "swift-argument-parser"),
				.product(name: "ServiceLifecycle", package: "swift-service-lifecycle"),
				.product(name: "UnixSignals", package: "swift-service-lifecycle"),
				.product(name: "Logging", package: "swift-log"),
				.product(name: "PlatformFoundation", package: "swift-tailscale"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "TailscaleHTTPS", package: "swift-tailscale"),
				.product(name: "TailscaleGRPC", package: "swift-tailscale-grpc"),
				.product(name: "TailscaleServiceLifecycle", package: "swift-tailscale-service-lifecycle"),
				.product(name: "TailscaleSSH", package: "swift-tailscale-ssh"),
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCNIOTransportHTTP2Posix", package: "grpc-swift-nio-transport"),
				.product(name: "GRPCProtobuf", package: "grpc-swift-protobuf"),
				.product(name: "SwiftProtobuf", package: "swift-protobuf"),
				.product(name: "NIOCore", package: "swift-nio"),
				.product(name: "NIOPosix", package: "swift-nio"),
				.product(name: "NIOSSL", package: "swift-nio-ssl"),
				.product(name: "NIOSSH", package: "swift-nio-ssh"),
				.product(name: "Crypto", package: "swift-crypto"),
			],
			swiftSettings: languageSettings
		),
		.testTarget(
			name: "TailnetDemoSupportTests",
			dependencies: [
				"TailnetDemoSupport",
				.product(name: "PlatformFoundation", package: "swift-tailscale"),
				.product(name: "Tailscale", package: "swift-tailscale"),
				.product(name: "GRPCCore", package: "grpc-swift-2"),
				.product(name: "GRPCInProcessTransport", package: "grpc-swift-2"),
				.product(name: "SwiftProtobuf", package: "swift-protobuf"),
				.product(name: "NIOSSH", package: "swift-nio-ssh"),
				.product(name: "Crypto", package: "swift-crypto"),
			],
			swiftSettings: languageSettings
		),
	],
	swiftLanguageModes: [.v6]
)
