# Hummingbird server

This small server (run end to end on Linux and macOS) demonstrates a persistent swift-tailscale node, tagged-key enrollment, MagicDNS, managed HTTPS and one Hummingbird endpoint. It uses the hosted Tailscale control plane and a dedicated demo tailnet. It enrolls as `hb`. The [Vapor server](../vaporserver) is the same demo on another node, and the [shared support package](../shared) provides their enrollment, SSH admin commands and gRPC counter sync.

## Tailnet setup

Enable MagicDNS and HTTPS certificates in the tailnet. Create two reusable, preauthorized keys in that tailnet: one tagged for the servers and one tagged for clients. Configure both keys to create persistent, non-ephemeral nodes. Both servers can enroll with the server key; the iOS and browser demos use the client key. In the tailnet policy, allow:

- the client tag to reach the server tag on TCP 443 (HTTPS);
- the server tag to reach the server tag on TCP 50051 (gRPC counter sync);
- the admin device to reach the server tag on TCP 8022 (SSH admin commands).

Keep client-to-client access disabled. With example tag names, the grants are:

```json
"grants": [
  {"src": ["tag:demo-client"], "dst": ["tag:demo-server"], "ip": ["tcp:443"]},
  {"src": ["tag:demo-server"], "dst": ["tag:demo-server"], "ip": ["tcp:50051"]},
  {"src": ["admin@example.com"], "dst": ["tag:demo-server"], "ip": ["tcp:8022"]}
]
```

Keep the actual key values out of Git. The server reads its key from a local file. The iOS demo has a clearly marked local configuration placeholder for the client key and server URLs. These shared keys are intentionally suitable only for a dedicated proof-of-concept tailnet. Restrict the server key file to its owner.

## Run

From this package's root, enroll the server once:

```sh
swift run --package-path hbserver tailnet-demo-server enroll --auth-key-file /path/to/server-key
```

The node identity is saved under `~/.local/share/swift-tailscale-demo/hb`. Repeating `enroll` checks that saved identity and does not need the auth key. Start the server with its exact full MagicDNS name, printed by `enroll`:

```sh
swift run --package-path hbserver tailnet-demo-server run --dns-name hb.example.ts.net
```

The process obtains and renews the certificate as part of `run`; it waits for the first certificate before binding HTTPS on port 443 and gRPC on port 50051. The certificate is publicly trusted and its name appears in certificate transparency logs. Press Control-C to stop the server.

The app posts to `/api/count`; the server returns a small JSON counter response. `GET /health` returns `ok`. The node identity and certificate cache are separate from the Tailscale auth key. The server uses a non-ephemeral node so the same tailnet device survives process restarts.

Pass `--ssh-authorized-key-file ~/.ssh/id_ed25519.pub` to accept [SSH admin commands](../shared/README.md#ssh-admin-commands) such as `count reset`, and `--peer vapor.example.ts.net` to [sync the count](../shared/README.md#grpc-counter-sync) with the Vapor server.

Earlier versions enrolled a single `server` node in `~/.local/share/swift-tailscale-demo`. That identity is no longer used: enroll `hb` and remove the old device from the tailnet.

Do not run `enroll` and `run` concurrently with the same state directory. If node-key expiry requires a fresh enrollment, remove that device's saved identity and marker, enroll it again, and remove any stale device entry in the tailnet.
