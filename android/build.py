#!/usr/bin/env python3
"""Build the Swift library, generate JNI with swift-java, then package Compose.

All outputs live in this example. See README.md for SDK setup and tool versions.
"""

import argparse
import importlib.util
import json
import os
import platform
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
BUILD = HERE / ".build"
SWIFT_JAVA = "e673bb0dcd35a7a65719899da1ed336d7204d811"
TRIPLE = "aarch64-unknown-linux-android28"


def run(args, **kwargs):
    command = [str(value) for value in args]
    print("+ " + " ".join(command), flush=True)
    return subprocess.run(command, cwd=HERE, check=True, **kwargs)


def checkout_runtime():
    """The Java and Swift runtime sources must come from the exact same pin."""
    checkout = BUILD / "tools/swift-java"
    if not checkout.exists():
        checkout.parent.mkdir(parents=True, exist_ok=True)
        run(["git", "clone", "--filter=blob:none", "https://github.com/swiftlang/swift-java.git", checkout])
        run(["git", "-C", checkout, "checkout", "--detach", SWIFT_JAVA])
    revision = subprocess.check_output(["git", "-C", str(checkout), "rev-parse", "HEAD"], text=True).strip()
    dirty = subprocess.check_output(["git", "-C", str(checkout), "status", "--porcelain"], text=True).strip()
    if revision != SWIFT_JAVA or dirty:
        raise RuntimeError(f"Expected unchanged swift-java {SWIFT_JAVA} in {checkout}; preserve any local work before replacing it")
    return checkout


def build_swiftkit_jar(checkout):
    # SwiftKitCore is a JVM library. Compile it with the JDK, as upstream does,
    # then let Android consume its JAR rather than javac-ing it against android.jar.
    # Its annotation definitions reference JDK Flight Recorder metadata, which is
    # available to the JDK compiler but absent from Android's source bootclasspath.
    output = BUILD / "swiftkit"
    jar = output / "swiftkit-core.jar"
    marker = output / "revision"
    layout_key = SWIFT_JAVA + ":java11-resources"
    if jar.is_file() and marker.is_file() and marker.read_text().strip() == layout_key:
        return jar
    classes = output / "classes"
    if classes.exists():
        shutil.rmtree(classes)
    classes.mkdir(parents=True)
    sources = sorted((checkout / "SwiftKitCore/src/main/java").rglob("*.java"))
    source_list = output / "sources.txt"
    source_list.write_text("\n".join('"' + str(path) + '"' for path in sources) + "\n")
    run(["javac", "--release", "11", "-d", classes, "@" + str(source_list)])
    run([
        "jar", "--create", "--file", jar, "-C", classes, ".",
        "-C", checkout / "SwiftKitCore/src/main/resources", ".", "-C", checkout, "LICENSE.txt",
    ])
    marker.write_text(layout_key + "\n")
    return jar


def swift_args(owner, profile, android):
    cache = "core" if owner == "Native" else "bindings"
    args = [
        "--package-path", HERE / owner, "--scratch-path", BUILD / f"{cache}-{profile}",
        "--build-system", "native", *(["--jobs", os.environ["SWIFT_TAILSCALE_JOBS"]] if os.environ.get("SWIFT_TAILSCALE_JOBS") else []), "--force-resolved-versions",
    ]
    if android:
        args += ["--swift-sdks-path", Path(required_env("SWIFT_ANDROID_SDKS_PATH")), "--swift-sdk", TRIPLE]
    return args


def required_env(name):
    value = os.environ.get(name)
    if not value:
        raise RuntimeError(f"Set {name}; see README.md")
    return value


def bin_path(common, env=None):
    # Metadata query only; it does not compile or resolve dependencies.
    return Path(subprocess.check_output(["swift", "build", *map(str, common), "--show-bin-path"], text=True, env=env).strip())


def generated_java(scratch):
    matches = list((scratch / "plugins").rglob("TailnetDemoJNI.java"))
    if len(matches) != 1:
        raise RuntimeError(f"Expected exactly one generated TailnetDemoJNI.java under {scratch}, got {matches}")
    # com/example/tailnet/swift/TailnetDemoJNI.java
    return matches[0].parents[4]


def check_shared_pins():
    core = json.loads((HERE / "Native/Package.resolved").read_text())
    binding = json.loads((HERE / "Bindings/Package.resolved").read_text())
    core_pins = {pin["identity"]: pin["state"] for pin in core["pins"]}
    for pin in binding["pins"]:
        identity = pin["identity"]
        if identity in core_pins and identity != "swift-syntax" and pin["state"] != core_pins[identity]:
            raise RuntimeError(f"Shared dependency {identity} differs between the core and bridge lockfiles")


def core_import_flags(core_bin):
    # A compiled Swift module can reference transitive Clang modules even when
    # its public API uses only Strings. Preserve their maps and header paths.
    description = json.loads((core_bin / "description.json").read_text())
    command = next(value for value in description["swiftCommands"].values()
                   if value["moduleName"] == "TailnetDemoCore")
    arguments = command["otherArguments"]
    flags = []
    for index, value in enumerate(arguments[:-1]):
        if value != "-Xcc":
            continue
        clang = arguments[index + 1]
        if clang.startswith("-fmodule-map-file="):
            flags += ["-Xcc", clang]
        elif clang == "-I" and arguments[index + 2] == "-Xcc":
            flags += ["-Xcc", "-I", "-Xcc", arguments[index + 3]]
    return flags


def build_native(android):
    check_shared_pins()
    checkout = checkout_runtime()
    build_swiftkit_jar(checkout)
    profile = "android" if android else "host"
    core = swift_args("Native", profile, android)
    run(["swift", "build", *core, "--product", "TailnetDemoCore"])
    core_bin = bin_path(core)
    binding = swift_args("Bindings", profile, android)
    # Build the unmodified generator/runtime in its own dependency graph, importing
    # the compiled Swift library rather than resolving its providers a second time.
    env = os.environ.copy()
    env["TAILNET_DEMO_CORE_BIN"] = str(core_bin)
    env["TAILNET_DEMO_CORE_IMPORT_FLAGS"] = "\x1f".join(core_import_flags(core_bin))
    run(["swift", "build", *binding, "--product", "TailnetDemoJNI"], env=env)
    bindings_bin = bin_path(binding, env=env)
    java = generated_java(BUILD / f"bindings-{profile}")
    if android:
        stage_android(core_bin, bindings_bin, java)
    return checkout, core_bin, bindings_bin, java


# Android provides these public system libraries. Every other DT_NEEDED library
# must be bundled; missing dependencies are errors, never silently omitted.
ANDROID_SYSTEM = {
    "libc.so", "libm.so", "libdl.so", "liblog.so", "libandroid.so", "libz.so",
}


def needed(library):
    output = subprocess.check_output(["readelf", "-d", str(library)], text=True)
    return re.findall(r"\(NEEDED\).*\[(.*?)\]", output)


def stage_android(core_bin, bindings_bin, java):
    sdk_root = Path(required_env("SWIFT_ANDROID_SDKS_PATH"))
    matches = list(sdk_root.glob("swift-6.4.1-RELEASE_android.artifactbundle/swift-android"))
    if len(matches) != 1:
        raise RuntimeError("Expected the Swift 6.4.1 Android artifact bundle; see README.md")
    sdk = matches[0]
    ndk = Path(required_env("ANDROID_NDK_HOME"))
    runtime = sdk / "swift-resources/usr/lib/swift-aarch64/android"
    cpp = list(ndk.glob("toolchains/llvm/prebuilt/*/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so"))
    if len(cpp) != 1:
        raise RuntimeError("Cannot find the NDK's arm64 libc++_shared.so")
    roots = [core_bin, bindings_bin, runtime, runtime / "aarch64", cpp[0].parent]
    output = BUILD / "generated"
    libs = output / "jniLibs/arm64-v8a"
    # Replace only this driver's generated staging tree; caches and evidence remain.
    if output.exists():
        shutil.rmtree(output)
    libs.mkdir(parents=True)
    shutil.copytree(java, output / "java")
    queue = ["libTailnetDemoCore.so", "libTailnetDemoJNI.so", "libSwiftJava.so"]
    copied = set()
    while queue:
        name = queue.pop()
        if name in copied or name in ANDROID_SYSTEM:
            continue
        candidates = [root / name for root in roots if (root / name).is_file()]
        if not candidates:
            raise RuntimeError(f"Cannot locate required native library {name}")
        library = candidates[0]
        # Swift JNI_OnLoad and DT_NEEDED dependencies are loaded by Android's linker.
        shutil.copyfile(library, libs / name)
        copied.add(name)
        queue += needed(library)
    (output / "native-libraries.json").write_text(json.dumps(sorted(copied), indent=2) + "\n")
    print(f"Staged {len(copied)} native libraries and generated Java in {output}")


def host_smoke():
    checkout, core_bin, bindings_bin, java = build_native(False)
    classes = BUILD / "host-smoke-classes"
    classes.mkdir(exist_ok=True)
    sources = sorted(java.rglob("*.java"))
    sources += [HERE / "smoke/NativeSmoke.java"]
    source_list = BUILD / "host-java-sources.txt"
    source_list.write_text("\n".join('"' + str(path) + '"' for path in sources) + "\n")
    runtime_jar = BUILD / "swiftkit/swiftkit-core.jar"
    run(["javac", "--release", "17", "-cp", runtime_jar, "-d", classes, "@" + str(source_list)])
    env = os.environ.copy()
    library_path = "DYLD_LIBRARY_PATH" if sys.platform == "darwin" else "LD_LIBRARY_PATH"
    env[library_path] = os.pathsep.join([str(core_bin), str(bindings_bin), env.get(library_path, "")])
    run([
        "java", "-Djava.library.path=" + os.pathsep.join([str(core_bin), str(bindings_bin)]),
        "-cp", os.pathsep.join([str(classes), str(runtime_jar)]), "NativeSmoke",
    ], env=env)


def host_tsan():
    # Reuse the repository's exact compiler wrapper and omission/object checks;
    # this standalone package needs its own additional object selection.
    scripts = HERE.parent.parent / "swift-tailscale/scripts"
    sys.path.insert(0, str(scripts))
    spec = importlib.util.spec_from_file_location("android_example_tsan", scripts / "test-tsan.py")
    runner = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(runner)
    common = swift_args("Native", "host-tsan", False)
    scratch = BUILD / "core-host-tsan"
    scratch.mkdir(exist_ok=True)
    env = os.environ.copy()
    env.pop("SWIFT_EXEC", None)
    version = subprocess.check_output(["swift", "--version"], text=True).splitlines()[0]
    partial = sys.platform == "linux" and platform.machine() == "aarch64" and version in {
        "Swift version 6.4 (swift-6.4-RELEASE)", "Swift version 6.4.1 (swift-6.4.1-RELEASE)",
    }
    log = scratch / "compiler-invocations.jsonl"
    if partial:
        target = json.loads(subprocess.check_output(["swiftc", "-print-target-info"], text=True))
        toolchain = Path(target["paths"]["runtimeResourcePath"]).parent.parent
        compiler = scratch / "compiler"
        (compiler / "bin").mkdir(parents=True, exist_ok=True)
        wrapper = compiler / "bin/swiftc"
        runner.write_if_changed(wrapper, (scripts / "tsan-swiftc.py").read_bytes())
        wrapper.chmod(0o755)
        if not (compiler / "lib").exists():
            (compiler / "lib").symlink_to(toolchain / "lib", target_is_directory=True)
        env.update({
            "SWIFT_EXEC": str(wrapper), "SWIFT_TAILSCALE_REAL_SWIFTC": str(toolchain / "bin/swiftc"),
            "SWIFT_TAILSCALE_TSAN_WRAPPER_LOG": str(log),
        })
        print("TSan: existing BasicContainers-only exception; every other source target stays instrumented.")
    try:
        run(["swift", "test", *common, "--sanitize", "thread", "--no-parallel", "--disable-xctest"], env=env)
    finally:
        if partial:
            runner.check_instrumentation(scratch, log, suite="android-example")
        objects = [
            ("TailnetDemoCore", "DemoController.swift.o"),
            ("TailnetDemoCore", "DemoRuntime.swift.o"),
            ("TailnetDemoCoreTests", "DemoRuntimeTests.swift.o"),
            ("TailscaleProxy", "LocalProxy.swift.o"),
        ]
        for module, filename in objects:
            matches = [path for path in scratch.rglob(filename) if path.parent.name == module + ".build"]
            if not matches or any("__tsan" not in subprocess.check_output(["nm", "-u", str(path)], text=True) for path in matches):
                raise RuntimeError(f"Missing TSan instrumentation for {module}/{filename}")
        print("Verified TSan instrumentation for example controller, runtime, tests and proxy.")


def gradle_command(*tasks):
    args = [HERE / "gradlew", "--no-daemon", "--max-workers=1"]
    if os.environ.get("AAPT2"):
        args += ["-Pandroid.aapt2FromMavenOverride=" + os.environ["AAPT2"]]
    return args + list(tasks)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["native", "assemble", "host-smoke", "host-test", "host-release-test", "host-tsan", "android-test"])
    args = parser.parse_args()
    BUILD.mkdir(exist_ok=True)
    if args.action in {"native", "assemble"}:
        required_env("JAVA_HOME")
        build_native(True)
        if args.action == "assemble":
            run(gradle_command(":app:assembleDebug"))
    elif args.action == "host-smoke":
        host_smoke()
    elif args.action == "host-tsan":
        host_tsan()
    elif args.action in {"host-test", "host-release-test"}:
        configuration = ["-c", "release"] if args.action == "host-release-test" else []
        run(["swift", "test", *swift_args("Native", "host", False), *configuration, "--no-parallel"])
    else:
        run(gradle_command(":app:connectedDebugAndroidTest"))


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
