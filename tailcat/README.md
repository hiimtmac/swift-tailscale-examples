# Tailcat pipe

`tailcat-pipe` is a netcat-style pipe over a Tailcat stream, using only the public `Tailcat` API. For a full command-line tool, use the official Go `tailcat`. This example interoperates with its default modes:

| Swift | Go equivalent | Behavior |
| --- | --- | --- |
| `tailcat-pipe serve` | `tailcat` | Prints an address, accepts one connection on tunnel port 1, writes what it receives to standard output, then closes and exits |
| `tailcat-pipe connect <address> [port]` | `tailcat <address> [port]` | Sends standard input, half-closes, prints what the server sends and exits when the server closes |

Unlike the Go one-shot server, which accepts a connection on any port, `serve` listens on one port (`--port`, default 1, the port Go clients dial). Both commands relay through Go Tailcat's public DERP map (`https://tailcat.dev/derpmap.json`) and upgrade to a direct path when NAT traversal allows.

```sh
swift build
# Terminal 1
.build/debug/tailcat-pipe serve --key server.json > received.txt
# Terminal 2, with the address printed by terminal 1
echo hello | .build/debug/tailcat-pipe connect tc...
```

`--key FILE` loads an identity, or creates one in Go's key file format (owner-only), so a server keeps its address across restarts and a client keeps the key a server can allow. Without it each run uses a fresh identity. The address contains the server's WireGuard pre-shared key: share it like a password.

Standard input and output go through SwiftNIO pipe channels (`NIOPipeBootstrap`), so no read or write blocks a Swift concurrency thread and backpressure keeps a slow peer from buffering a whole file. A regular file or `/dev/null`, which epoll and kqueue cannot watch, is read or written on NIO's blocking I/O thread pool instead (`NonBlockingFileIO`). `serve` waits up to five seconds for the peer to acknowledge all queued TCP data and the end-of-stream FIN.

Checked (Linux arm64, debug build) against the Go CLI at the pinned Tailcat `e00cdde`, through the public relays: Go client to Swift server, Swift client to the Go one-shot server, and an 8 MiB random file from both a Swift and a Go client to a Swift server with matching SHA-256 digests and the same address across a `--key` restart.

Run the live check with public relay access and a Go executable built from the core project's reviewed Tailcat reference pin:

```sh
swift build
python3 check-interop.py .build/debug/tailcat-pipe /path/to/go/tailcat
```
