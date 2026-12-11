# Shared example server support

`TailnetDemoSupport` is everything the [Hummingbird](../hbserver) and [Vapor](../vaporserver) demo servers have in common. Each server package only supplies its node name and its HTTP framework through the `DemoServer` protocol; `enroll`, `run`, the managed certificate, the counter, the SSH admin commands and the gRPC counter service come from here, so both servers behave the same.

| Server | Node | Package |
| --- | --- | --- |
| Hummingbird | `hb` | [`hbserver`](../hbserver) (`tailnet-demo-server`) |
| Vapor | `vapor` | [`vaporserver`](../vaporserver) (`tailnet-demo-vapor`) |

Each server is its own tailnet device with its own in-memory counter, which starts at zero whenever the server restarts. Node identities, certificates and SSH host keys persist independently of the count. The default state directory is `~/.local/share/swift-tailscale-demo/<node>`, so both can run at the same time on one machine. Each `run` serves three things on its node:

| Port | Protocol | Purpose |
| --- | --- | --- |
| 443 | HTTPS | `POST /api/count` and `GET /health` for the iOS and browser apps |
| 8022 | SSH | Admin commands, when `--ssh-authorized-key-file` is passed |
| 50051 | gRPC over TLS | `demo.Counter` `Get`/`Set`, used by the peer server's sync commands |

## Running both servers

Enroll and start each server with its own MagicDNS name, naming the other as its peer (see the [tailnet setup](../hbserver/README.md#tailnet-setup) first):

```sh
swift run --package-path hbserver tailnet-demo-server enroll --auth-key-file /path/to/server-key
swift run --package-path vaporserver tailnet-demo-vapor enroll --auth-key-file /path/to/server-key

swift run --package-path hbserver tailnet-demo-server run --dns-name hb.example.ts.net \
  --peer vapor.example.ts.net --ssh-authorized-key-file ~/.ssh/id_ed25519.pub
swift run --package-path vaporserver tailnet-demo-vapor run --dns-name vapor.example.ts.net \
  --peer hb.example.ts.net --ssh-authorized-key-file ~/.ssh/id_ed25519.pub
```

`enroll` prints the exact MagicDNS name; if the control plane renamed the node (for example `hb-1`), use that name everywhere. When stdout is redirected to a file, the "Serving …" lines are block-buffered; run with `stdbuf -oL` to see them immediately.

## SSH admin commands

From a tailnet device holding the authorized key:

```sh
ssh -p 8022 admin@hb count            # prints this server's count
ssh -p 8022 admin@hb count reset      # sets it to 0
ssh -p 8022 admin@hb count set 41     # sets it to 41
ssh -p 8022 admin@hb peer             # prints the peer server's count
ssh -p 8022 admin@hb sync push        # sets the peer's count to this one
ssh -p 8022 admin@hb sync pull        # sets this count to the peer's
ssh -p 8022 admin@hb path             # prints the path to the peer: direct or DERP
ssh -p 8022 admin@hb help             # or: ssh -p 8022 -- admin@hb --help
```

A typical demo: tap the iOS app against `hb` a few times and the browser against `vapor` once, then run `sync push` on `hb`; both apps now read the same count.

The commands run inside the server and share its counter with `/api/count`. The count may be set as high as `Int.max`; at that value `POST /api/count` answers `409 Conflict` and leaves the count unchanged until `count reset` or `count set` lowers it. They are parsed by swift-argument-parser from a separate command tree, so `enroll` and `run` are not reachable over SSH. Output, help and usage errors go back to the caller with a normal exit status. OpenSSH joins the command's words with spaces, so quoted arguments are not preserved.

Only known tailnet peers using the configured user (`--ssh-user`, default `admin`) and key are admitted. Terminals, shells and subsystems are refused; there is no interactive mode and no OS login. The host key is created owner-only at `ssh-host-key` in the state directory on first use and reused afterwards; its public key is printed at startup for `known_hosts`. Without `--ssh-authorized-key-file` no SSH port is opened.

`path` sends Disco pings to the peer server's node, as `tailscale ping` does, and prints each answer's path (a direct UDP endpoint or a DERP region) and round trip. The first answer can arrive through DERP before a direct path is confirmed, so it pings up to five times and stops at the first direct answer. With `--verbose` and `--peer`, `run` prints the same answers as `Peer path` lines once the node is online, retrying every 30 seconds until one is direct.

## gRPC counter sync

Each server serves the generated `demo.Counter` service ([schema](counter.proto)) through `TailscaleGRPC`, with TLS from the same managed certificate as HTTPS. The `peer` and `sync` commands call the peer named by `--peer` over its full MagicDNS name, negotiating HTTP/2 and verifying its public certificate. Each command opens one connection and fails after ten seconds if the peer is unreachable; neither count changes on failure. Sync only happens when a command asks for it: there is no background replication, so the two counts diverge again with the next increment.

The service does not identify its caller, so any device the tailnet policy lets reach TCP 50051 can read or replace the count. Limit that port to the server tag in the policy. `Counter.grpc.swift` is generated by [the gRPC code generator](../../swift-tailscale-grpc/Validation/CodeGeneration) with `Generate --demo-counter`.

## Testing

`swift test --package-path shared --no-parallel` covers command parsing, help and errors, the peer, sync and path commands against an in-memory peer, the gRPC service through the generated client over an in-process transport, the SSH authorization matrix and host-key persistence. Live acceptance needs two enrolled servers and is not automated; the browser demo's Chromium checks (`../swift-tailscale-browser/Validation/WasmBrowser/run-browser.cjs --network --demo` with `SWIFT_TAILSCALE_BROWSER_TAILNET_DNS`) run against either server.
