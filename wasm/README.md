# Browser tailnet example

This demo uses ElementaryUI and the adapter package's `TailscaleBrowser` product from `../swift-tailscale-browser`. It connects to one exact `.ts.net` peer and POSTs to its verified HTTPS `/api/count` endpoint. Enter an auth key for initial enrollment; subsequent connections can leave the key empty. The auth field is cleared when connecting. localStorage preserves the node identity, not the auth key. Use the same browser origin/port to retain that identity.

The optional control server field selects a self-hosted server such as Headscale; leave it empty for Tailscale. That server must allow this page's origin through CORS and serve browser-trusted HTTPS/WSS for control and relays. If the server asks for an interactive login, the page shows the login link; approve the node there and connect again. **Forget identity** deletes the saved node identity so the next connection enrolls anew, for example after the node was removed.

The counter response uses ordinary `Decodable` and the SDK's `FoundationEssentials.JSONDecoder`, matching the iOS demo and Hummingbird's Codable response. swift-serialization is an internal networking-library dependency, not part of the demo's payload model or direct package dependencies.

## Host and target

The packaged `.wasm` and JavaScript are browser artifacts, independent of the build host's OS and CPU. `Package/` is generated output and is not tracked; build it with the commands below. To try a build on another machine, copy this directory's `index.html` and complete `Package/` directory, then serve `wasm` over HTTP. You do not need to rebuild them for Safari. Linux `.build` caches, compiler plugins and native executables are host-specific and should be rebuilt on the Mac. The separate native Hummingbird server also needs a native macOS build if you move it there. Browser storage identities belong to the browser origin and profile; copying the static app does not copy enrollment state.

`swift package … js` invokes JavaScriptKit's `PackageToJS` command plugin and produces the complete browser package. Ordinary `swift build` is insufficient for serving the app. The browser adapter uses Swift host adapters with JavaScriptKit and needs no BridgeJS import-generation plugin or handwritten JavaScript. The consumer still owns its exported app bindings and runtime packaging. See the [browser product](../../swift-tailscale-browser/Sources/TailscaleBrowser/TailscaleBrowser.docc/BrowserGettingStarted.md#add-the-dependency).

The current build passes live demo acceptance and is 23.68 MB after stripping debug/name sections. Removing WebAPIKit reduced it from 26.31 MB; the earlier upstream-WebAPIKit build was 67.3 MB. The unmodified NIOSSL release still cannot build for Wasm, so this consumer selects the provider fork described below.

## Build from source

Use Swift 6.4.4, its matching official Wasm SDK, and Node/npm. Run `make wasm-sdk` in `../swift-tailscale-browser` (or `../swift-tailscale`) once: it downloads the 6.4.4 Wasm SDK from swift.org, verifies its checksum and places it in `../swift-tailscale/.build/embedded-sdk`. Despite the directory name, this demo selects ordinary Wasm, not Embedded. The same Wasm build command applies on Linux and macOS, using host-native Swift tools and a fresh local build cache. Debug stripping is optional and requires `llvm-objcopy` on PATH; omit the three stripping commands if it is unavailable.

The consumer's `Package.swift` selects the reviewed Wasm providers:

| Provider | Requirement |
| --- | --- |
| `apple/swift-nio` | `from: "2.106.0"` (2.105.3 added the WASI guard; 2.106.0 is the security floor, and the lockfile pins it) |
| `hiimtmac/swift-nio-ssl` | revision `a2634efc91f6cf18f31a2c1360ed1534a9384994` |

This demo follows the browser adapter's `main` because it is developed together with the adapter, and its tracked `Package.resolved` records the adapter and fork revisions that were tested together. An application should not copy that requirement: as the [browser README](../../swift-tailscale-browser/README.md#pin-a-revision) explains, pin the adapter to the exact revision you tested, with the provider pins from that revision, and move them together. Updating this demo's lockfile can separate the pair, so resolve only together with a fork pin change.

The consumer-local `.swiftpm/configuration/mirrors.json` maps the official NIOSSL URL to the fork so transitive dependencies use the same package. Keep that file when copying demo sources. The commands below can recreate it. The main library, Hummingbird demo and iOS demo retain their official NIO dependencies. These overrides apply to this consumer workspace, not to the entire repository or every library consumer.

No source patching or `swift package edit` is needed. SwiftPM fetches ordinary checkouts into its build cache.

The public [mirror setup guide](../../swift-tailscale-browser/Sources/TailscaleBrowser/TailscaleBrowser.docc/BrowserProviderSetup.md) explains configuration verification, source control/CI, migration from editable snapshots and eventual removal after upstream fixes. Run the demo commands from the `swift-tailscale-examples` root, one build at a time; the Wasm SDK is the one the core package's tooling installs under `../swift-tailscale/.build`:

```sh
wasm_package=(swift package --package-path wasm
  --scratch-path "$PWD/.build/wasm-networking/build"
  --swift-sdks-path "$PWD/../swift-tailscale/.build/embedded-sdk" --swift-sdk swift-6.4.4-RELEASE_wasm
  --disable-experimental-prebuilts -Xcxx -fno-exceptions)
"${wasm_package[@]}" config set-mirror \
  --original https://github.com/apple/swift-nio-ssl.git \
  --mirror https://github.com/hiimtmac/swift-nio-ssl.git
"${wasm_package[@]}" resolve
"${wasm_package[@]}" js -c release --no-optimize --default-platform browser --output "$PWD/wasm/Package"
# Preserve a debugging copy, then strip deployment-only debug/name payloads.
cp wasm/Package/BrowserDemo.wasm .build/wasm-networking/BrowserDemo.debug.wasm
llvm-objcopy --strip-debug --remove-section=name wasm/Package/BrowserDemo.wasm .build/wasm-networking/BrowserDemo.stripped.wasm
cp .build/wasm-networking/BrowserDemo.stripped.wasm wasm/Package/BrowserDemo.wasm
cp ../swift-tailscale-browser/Validation/WasmBrowser/package-lock.json wasm/Package/package-lock.json
npm ci --prefix wasm/Package --ignore-scripts --no-audit --no-fund
python3 -m http.server 8080 --bind 127.0.0.1 --directory wasm
```

On macOS, SwiftPM sandboxes plugins, so the `js` step also needs `--allow-writing-to-directory "$PWD/wasm/Package"` before `js`, and the swift.org 6.4.4 toolchain, because the Wasm SDK must match the compiler version and Xcode ships Swift 6.4.2. This build passed the Safari demo acceptance with Swift 6.4.1 and packages on macOS with Swift 6.4.3.

For subsequent source edits, keep the exact pins and consumer mirrors and rerun the `js` command, optional stripping and npm steps. Packaging replaces the output directory, so reinstall the pinned npm runtime after every package build.

When migrating an existing workspace from an older `swift package edit` snapshot recipe, first run `"${wasm_package[@]}" unedit swift-nio-http2` and `"${wasm_package[@]}" unedit swift-nio-ssl` with its old configuration, then use the fork configuration above. Once upstream releases contain these fixes, update the library's reviewed official pins, remove the demo fork declarations and mirrors, and resolve/revalidate the consumer normally.

Open `http://127.0.0.1:8080`. Keep either demo server (`hb` or `vapor`) running on the selected tailnet hostname. Browser CORS and certificate verification stay enabled; the browser client performs inner HTTPS through Swift's own encrypted network stack.

Reproducible checks live under `../swift-tailscale-browser/Validation/WasmBrowser`. Its `--demo` harness uses the actual rendered controls and can read a private auth-key file without printing or embedding it in output files. Embedded mode and outer direct UDP are not part of this demo.

The fork-built expanded-node demo is 23.53 MB after debug/name stripping (80.37 MB before). Its actual Chromium UI passes six counter increments across idle, simulated network/page recovery, reconnect and reload, including exclusive tab ownership and zero remaining socket handles. No Embedded build is needed for debug stripping. Keep the narrow `FoundationEssentials` import for the JSON payload: the same demo with the broad `Foundation` import measured 64.56 MB after stripping.

## Smaller downloads

The stripped module is 23.68 MB, but most of that compresses well. Two optional steps reduce what a browser downloads; neither changes the Swift build or the library.

**Serve it compressed.** Measured on the current stripped module with Node's built-in zlib:

| Encoding | Bytes | Decimal MB |
| --- | ---: | ---: |
| None | 23,678,828 | 23.68 |
| gzip level 9 | 7,052,041 | 7.05 |
| Brotli quality 11 | 4,754,871 | 4.75 |

Compress once at deploy time and let the web server send the precompressed file with `Content-Encoding`. Keep `Content-Type: application/wasm` so the browser can still compile while it downloads. The browser decompresses before compiling, so this saves transfer only, not memory or compile time.

```sh
# Writes BrowserDemo.wasm.br and BrowserDemo.wasm.gz next to the module.
node -e '
const zlib = require("zlib"), fs = require("fs"), file = process.argv[1];
const bytes = fs.readFileSync(file);
fs.writeFileSync(file + ".br", zlib.brotliCompressSync(bytes, { params: {
  [zlib.constants.BROTLI_PARAM_QUALITY]: 11,
  [zlib.constants.BROTLI_PARAM_SIZE_HINT]: bytes.length } }));
fs.writeFileSync(file + ".gz", zlib.gzipSync(bytes, { level: 9 }));
' wasm/Package/BrowserDemo.wasm
```

Caddy serves those files with `file_server { precompressed br gzip }`. nginx serves the `.gz` file with `gzip_static on;` and needs the separate `ngx_brotli` module for `brotli_static on;`. The `python3 -m http.server` command above never compresses; it is only for local testing.

**Optimize with `wasm-opt -Oz`.** `wasm-opt` is the optimizer from [Binaryen](https://github.com/WebAssembly/binaryen). Install it so it is on `PATH`, then run it on the stripped module before compressing:

```sh
wasm-opt -Oz wasm/Package/BrowserDemo.wasm -o .build/wasm-networking/BrowserDemo.opt.wasm
cp .build/wasm-networking/BrowserDemo.opt.wasm wasm/Package/BrowserDemo.wasm
```

The module keeps its `target_features` section, so `wasm-opt` detects the enabled Wasm features without extra flags. Alternatively, remove `--no-optimize` from the `js` command: PackageToJS then strips DWARF and runs `wasm-opt -Os` itself whenever `wasm-opt` is on `PATH`, and silently skips the step otherwise. Neither path has been measured or run against the live demo yet. Rerun the `../swift-tailscale-browser/Validation/WasmBrowser` `--demo` acceptance after optimizing, and keep the unoptimized debugging copy.
