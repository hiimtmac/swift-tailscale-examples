# Tailnet examples

This proof of concept runs two HTTPS counter servers with persistent node identities, one on Hummingbird (`hb`) and one on Vapor (`vapor`), each on its own swift-tailscale node with its own counter. Four clients each enroll their own node and choose which server to call: an iOS app calling through the `TailscaleURLSession` proxy, a Kotlin/Compose Android app using swift-java JNI and a local proxy, a Swift/Wasm browser app using `TailscaleBrowser` and a command-line client using AsyncHTTPClient through `TailscaleAsyncHTTPClient`. Both servers accept the same SSH admin commands and can copy their counts to each other over gRPC when asked. All nodes join one dedicated, hosted Tailscale tailnet using separate reusable, preauthorized auth keys. The examples depend on the published packages' `main` branches (the Vapor server pins an exact adapter revision), and their tracked lockfiles record the revisions tested together; the iOS app has an Xcode project and the Android app uses Gradle with native Swift packages. No keys are tracked. Counter values stay in memory and reset when a server restarts.

- [Hummingbird server setup and commands](hbserver/README.md)
- [Vapor server](vaporserver/README.md)
- [Shared server support](shared/README.md): running both servers, SSH admin commands and gRPC sync
- [Command-line client](cli/README.md)
- [iOS app setup](ios/README.md)
- [Android Compose app and Swift → Java JNI walkthrough](android/README.md)
- [Browser Wasm bring-up and remaining work](wasm/README.md)
- [Tailcat pipe](tailcat/README.md): a netcat-style stdin/stdout pipe over Tailcat, without a tailnet, interoperating with the Go `tailcat` CLI

The servers use their own `hb.<tailnet>.ts.net` and `vapor.<tailnet>.ts.net` names, managed public certificates and a `/api/count` endpoint. The clients report enrollment separately from counter requests; the iOS app enrolls or reconnects automatically while in the foreground. It stores its node identity in app-local Application Support; Keychain and NetworkExtension support are outside this POC.

The iOS target is set to iOS 27. The Hummingbird server has run end to end on Linux and macOS: it obtained its managed certificate and served the iOS and browser demos. The two-server layout has also run live on Linux: both servers served HTTPS, SSH admin commands and gRPC sync, and the browser demo passed its Chromium checks against each server. The two-server iOS app builds with the iOS 27.2 SDK and has run against both servers in the Simulator; it has not yet been run on a physical device. See the [iOS setup](ios/README.md).

Node-key expiry is handled only partially: when control reports an expired node key, the node regenerates it (each time it expires) and saves it to its key file, but the full Go renewal/reauthorization lifecycle is unfinished. For a short demo, disable node-key expiry for the tagged nodes if the tailnet allows it; otherwise a rejected node may need local state reset and a fresh enrollment.

The browser demo uses Elementary/ElementaryUI and the `TailscaleBrowser` product from `swift-tailscale-browser` to call the same HTTPS counter server. It supports initial enrollment, localStorage-backed identity, key-free reconnect/reload and exclusive ownership across tabs. The browser's outer transport is relay-only; inner TLS and TCP run in Swift/Wasm.

Application payloads use standard Swift Codable: the Hummingbird route returns a `ResponseCodable` counter value, the Vapor route a `Content` value, and iOS/Wasm decode it with Foundation `JSONDecoder`. No demo imports or directly depends on swift-serialization. The networking library uses it internally, so it remains a transitive dependency.

[License](LICENSE) · [Third-party notices](THIRD-PARTY-NOTICES.md)
