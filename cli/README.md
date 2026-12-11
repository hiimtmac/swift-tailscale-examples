# Command-line client

A third demo client next to the [iOS](../ios) and [browser](../wasm) apps. It enrolls its own persistent `cli` node and calls either demo server ([Hummingbird](../hbserver) or [Vapor](../vaporserver)) over HTTPS with AsyncHTTPClient, through the node's local proxy from `TailscaleAsyncHTTPClient`. AsyncHTTPClient keeps doing TLS and certificate verification; the embedded node carries the bytes over the tailnet. No system Tailscale client is needed.

Enroll once with the client key from the [tailnet setup](../hbserver/README.md#tailnet-setup):

```sh
swift run --package-path cli tailnet-demo-cli enroll --auth-key-file /path/to/client-key
```

The identity is saved under `~/.local/share/swift-tailscale-demo/cli`; later commands reuse it without a key. Then call a server by its full MagicDNS name:

```sh
swift run --package-path cli tailnet-demo-cli count --server hb.example.ts.net      # prints the new count
swift run --package-path cli tailnet-demo-cli count --server vapor.example.ts.net
swift run --package-path cli tailnet-demo-cli health --server vapor.example.ts.net  # prints ok
```

Each command starts the node and proxy, makes one request and shuts both down. `--server` must be a hostname of at least four DNS labels ending in `.ts.net`, each 1–63 letters, digits or interior hyphens. Like the library's resolver, the CLI ignores case and one trailing dot; URL syntax such as a scheme, port, user-info, `?`, `#` or percent-encoding is rejected before a URL is built. The counter response is decoded with standard `Codable`, like the app clients. `swift test --package-path cli --no-parallel` covers argument validation, the request URL and response decoding.
