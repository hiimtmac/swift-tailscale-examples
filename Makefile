# Entry points for the example applications; `make help` lists them. CI runs
# exactly these targets after installing the toolchain, so every CI job
# reproduces locally. Each example is its own SwiftPM package.
CORE ?= ../swift-tailscale
PYTHON ?= python3
# Build parallelism: unset uses each tool's default; JOBS=N (or SWIFT_TAILSCALE_JOBS)
# limits swift, cargo and go builds, including those the scripts run.
JOBS ?= $(SWIFT_TAILSCALE_JOBS)
ifneq ($(JOBS),)
export SWIFT_TAILSCALE_JOBS := $(JOBS)
endif
JOBS_FLAG := $(if $(JOBS),--jobs $(JOBS))
ARGS ?=
# Native example packages, and those with tests.
NATIVE := cli hbserver shared tailcat vaporserver ios/DemoClient
TESTED := cli hbserver shared vaporserver ios/DemoClient
WASM_SCRATCH := $(CURDIR)/.build/wasm-networking
CONTAINER_PACKAGES := nodejs npm
include $(CORE)/scripts/wasm.mk $(CORE)/scripts/container.mk

.DEFAULT_GOAL := help
.NOTPARALLEL:
.PHONY: help build test lint format build-wasm build-ios build-android-app test-android-app

help: ## List targets
	@awk -F':.*## ' '/^[a-z][a-z-]*:.*## / { printf "make %-18s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)
	@printf '\nVariables: JOBS=%s (empty: tool default) ARGS=<extra arguments>\n' '$(JOBS)'

build: ## Build every native example
	@set -e; for example in $(NATIVE); do echo "== $$example"; \
	  swift build --package-path $$example $(JOBS_FLAG) --force-resolved-versions $(ARGS); done

test: ## Test every example that has tests
	@set -e; for example in $(TESTED); do echo "== $$example"; \
	  swift test --package-path $$example $(JOBS_FLAG) --no-parallel --force-resolved-versions $(ARGS); done

lint: ## Strict swift-format lint of every example
	swift format lint --strict --recursive $(NATIVE) wasm android ios

format: ## Format every example in place
	swift format format --in-place --recursive $(NATIVE) wasm android ios

build-wasm: wasm-sdk ## The ElementaryUI browser demo as a deployable browser package (wasm/Package)
	swift package --package-path wasm --scratch-path "$(WASM_SCRATCH)/build" \
	  --swift-sdks-path "$(WASM_SDKS)" --swift-sdk swift-$(WASM_SDK_VERSION)-RELEASE_wasm \
	  $(JOBS_FLAG) --disable-experimental-prebuilts -Xcxx -fno-exceptions \
	  config set-mirror --original https://github.com/apple/swift-nio-ssl.git --mirror https://github.com/hiimtmac/swift-nio-ssl.git
	swift package --package-path wasm --scratch-path "$(WASM_SCRATCH)/build" \
	  --swift-sdks-path "$(WASM_SDKS)" --swift-sdk swift-$(WASM_SDK_VERSION)-RELEASE_wasm \
	  $(JOBS_FLAG) --disable-experimental-prebuilts -Xcxx -fno-exceptions \
	  js -c release --no-optimize --default-platform browser --output "$(CURDIR)/wasm/Package"

# Resolve only from the reviewed Package.resolved, and trust the package macros
# (swift-serialization's SerializationMacros) without the interactive Xcode prompt
# a fresh DerivedData needs.
build-ios: ## The iOS demo app for the Simulator (macOS with Xcode only; no signing)
	xcodebuild -project ios/TailnetDemo.xcodeproj -scheme TailnetDemo \
	  -destination 'generic/platform=iOS Simulator' \
	  -onlyUsePackageVersionsFromResolvedFile -skipMacroValidation \
	  CODE_SIGNING_ALLOWED=NO build $(ARGS)

build-android-app: ## The Compose app: Swift core, JNI bridge and Gradle assemble (Android SDK/NDK)
	cd android && $(PYTHON) build.py assemble $(ARGS)

test-android-app: ## Real JNI loading on the attached adb device or emulator
	cd android && $(PYTHON) build.py android-test $(ARGS)
