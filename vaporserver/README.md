# Vapor server

This server is a Vapor 5 counterpart of the [Hummingbird demo server](../hbserver). It serves the same endpoints, SSH admin commands and gRPC counter service from the [shared support package](../shared), on its own `vapor` node with its own counter, so the [iOS](../ios) and [browser](../wasm) demos can use either server. Follow the Hummingbird server's [tailnet setup](../hbserver/README.md#tailnet-setup) first.

## Run

From this package's root, enroll the server once:

```sh
swift run --package-path vaporserver tailnet-demo-vapor enroll --auth-key-file /path/to/server-key
```

The node identity is saved under `~/.local/share/swift-tailscale-demo/vapor`. Start the HTTPS service with the server's exact full MagicDNS name:

```sh
swift run --package-path vaporserver tailnet-demo-vapor run --dns-name vapor.example.ts.net
```

The process obtains and renews the certificate, waits for the first one, then serves an ordinary Vapor application on the node's IPv4 and IPv6 addresses at port 443. `POST /api/count` returns `{"count": n}` and `GET /health` returns `ok`. Each handshake presents the current certificate, so renewal needs no restart. Control-C starts a graceful shutdown that lets in-flight requests finish. This server and the Hummingbird server are separate devices and can run at the same time.

Pass `--ssh-authorized-key-file ~/.ssh/id_ed25519.pub` to accept [SSH admin commands](../shared/README.md#ssh-admin-commands), and `--peer hb.example.ts.net` to [sync the count](../shared/README.md#grpc-counter-sync) with the Hummingbird server.

The package directory is not named `vapor`: SwiftPM derives a root package's identity from its directory, and `vapor` would collide with the Vapor dependency.

See the [adapter guide](../../swift-tailscale-vapor/Sources/TailscaleVapor/TailscaleVapor.docc/VaporGettingStarted.md) for the provider forks this package pins; its `.swiftpm/configuration/mirrors.json` redirects their official URLs.
