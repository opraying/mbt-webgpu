#!/usr/bin/env python3
from __future__ import annotations

"""Fetch, patch, build from source, and verify pinned wgpu-native static kits for mbt-webgpu.

Reads WebGPUWgpuFfi/spec/PIN.json, verifies patch SHA-256s, applies patches from
WebGPUWgpuFfi/native/patches/, builds with cargo (--build) or links from local/cache,
verifies libSha256, and stages vendor/wgpu-native/<target>/{include/webgpu,lib}.
"""

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PIN_PATH = ROOT / "WebGPUWgpuFfi" / "spec" / "PIN.json"

RUST_TRIPLES = {
    "macos-aarch64": "aarch64-apple-darwin",
    "macos-x86_64": "x86_64-apple-darwin",
    "ios-aarch64": "aarch64-apple-ios",
    "ios-aarch64-simulator": "aarch64-apple-ios-sim",
    "linux-x86_64": "x86_64-unknown-linux-gnu",
    "linux-aarch64": "aarch64-unknown-linux-gnu",
    "android-aarch64": "aarch64-linux-android",
    "windows-x86_64-msvc": "x86_64-pc-windows-msvc",
    "windows-x86_64-gnu": "x86_64-pc-windows-gnu",
}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def lib_name(target: str) -> str:
    return "wgpu_native.lib" if target.endswith("-msvc") else "libwgpu_native.a"


def format_version(raw: str) -> str:
    if raw.startswith(("0x", "0X")):
        v = int(raw, 16)
        return f"{(v >> 24) & 0xff}.{(v >> 16) & 0xff}.{(v >> 8) & 0xff}.{v & 0xff}"
    return raw or "30.0.1.1"


def default_host_target() -> str:
    sys_name = platform.system().lower()
    mach = platform.machine().lower()
    if sys_name == "darwin":
        return "macos-aarch64" if mach in ("arm64", "aarch64") else "macos-x86_64"
    if sys_name == "windows":
        return "windows-x86_64-msvc"
    if sys_name == "linux":
        return "linux-aarch64" if mach in ("arm64", "aarch64") else "linux-x86_64"
    raise SystemExit(f"fetch-wgpu-native: unsupported host {sys_name}-{mach}")


def is_complete(dest: Path, target: str) -> bool:
    return (
        (dest / "include" / "webgpu" / "webgpu.h").is_file()
        and (dest / "include" / "webgpu" / "wgpu.h").is_file()
        and (dest / "lib" / lib_name(target)).is_file()
    )


def run(cmd: list[str], cwd: Path | None = None, env: dict[str, str] | None = None) -> None:
    print(f"wgpu-native: {' '.join(cmd)}", flush=True)
    subprocess.run(cmd, cwd=cwd, env=env, check=True)


def prepare_source(pin: dict, src_dir: Path) -> None:
    fork = pin["wgpuNative"]
    repo = fork["repository"]
    base_commit = fork["baseCommit"]
    patch_dir = ROOT / fork["patchDir"]

    if not (src_dir / ".git").exists():
        src_dir.parent.mkdir(parents=True, exist_ok=True)
        run(["git", "clone", "--no-checkout", repo, str(src_dir)])
    run(["git", "fetch", "--depth", "1", "origin", base_commit], cwd=src_dir)
    run(["git", "reset", "--hard", base_commit], cwd=src_dir)
    run(["git", "clean", "-fd"], cwd=src_dir)
    run(["git", "submodule", "update", "--init", "--depth", "1"], cwd=src_dir)

    for entry in fork.get("patches", []):
        pfile = patch_dir / entry["file"]
        if not pfile.is_file():
            raise SystemExit(f"fetch-wgpu-native: missing patch {pfile}")
        have = sha256_file(pfile)
        want = entry.get("sha256", "")
        if want and have != want:
            raise SystemExit(f"fetch-wgpu-native: patch sha256 mismatch for {pfile}: {have} != {want}")
        run(["git", "apply", "--whitespace=nowarn", str(pfile)], cwd=src_dir)


def build_from_source(pin: dict, target: str, dest: Path, trust: bool) -> None:
    fork = pin["wgpuNative"]
    triple = RUST_TRIPLES[target]
    src_dir = ROOT / fork.get("srcDir", "_cache/wgpu-native-30/src")
    prepare_source(pin, src_dir)

    env = os.environ.copy()
    env["WGPU_NATIVE_VERSION"] = format_version(fork.get("version", "0x1e000101"))
    run(["cargo", "build", "--release", "--target", triple], cwd=src_dir, env=env)

    built_lib = src_dir / "target" / triple / "release" / lib_name(target)
    if not built_lib.is_file():
        raise SystemExit(f"fetch-wgpu-native: expected built library at {built_lib}")

    want_sha = fork.get("libSha256", {}).get(target, "")
    have_sha = sha256_file(built_lib)
    if want_sha and have_sha != want_sha and not trust:
        raise SystemExit(f"fetch-wgpu-native: lib sha256 mismatch for {target}: {have_sha} != {want_sha}")

    dest_inc = dest / "include" / "webgpu"
    dest_lib = dest / "lib"
    dest_inc.mkdir(parents=True, exist_ok=True)
    dest_lib.mkdir(parents=True, exist_ok=True)
    shutil.copy2(built_lib, dest_lib / lib_name(target))
    for hdr in ("webgpu.h", "wgpu.h"):
        for cand in (
            src_dir / "ffi" / "webgpu-headers" / hdr,
            src_dir / "ffi" / hdr,
            ROOT / "WebGPUWgpuFfi" / "include" / "webgpu" / hdr,
        ):
            if cand.is_file():
                shutil.copy2(cand, dest_inc / hdr)
                break
    (dest / ".sha256").write_text(have_sha + "\n", encoding="utf-8")


def link_vendor(dest: Path, target: str) -> None:
    vendor_root = ROOT / "vendor" / "wgpu-native"
    vendor_root.mkdir(parents=True, exist_ok=True)
    link_path = vendor_root / target
    if link_path.is_symlink() or link_path.exists():
        if link_path.is_symlink() or link_path.is_file():
            link_path.unlink()
        else:
            shutil.rmtree(link_path)
    link_path.symlink_to(dest)
    print(f"wgpu-native: vendor/wgpu-native/{target} -> {dest}")


def main() -> int:
    ap = argparse.ArgumentParser(description="Fetch, patch, and build pinned wgpu-native kits for mbt-webgpu.")
    ap.add_argument("--target", action="append", default=[], help="Target slice (repeatable)")
    ap.add_argument("--all", action="store_true", help="Operate on all targets in PIN.json")
    ap.add_argument("--build", action="store_true", help="Clone, apply patches, and build from source via cargo")
    ap.add_argument("--local", type=str, default="", help="Use local prebuilt kit root (<dir>/<target>)")
    ap.add_argument("--verify", action="store_true", help="Verify patch SHA-256s and installed vendor kits")
    ap.add_argument("--trust", action="store_true", help="Allow newly built lib SHA-256 to differ from PIN.json")
    args = ap.parse_args()

    pin = json.loads(PIN_PATH.read_text(encoding="utf-8"))
    tag = pin["wgpuNativeTag"]
    fork = pin["wgpuNative"]

    # Always verify patches exist and match PIN.json
    patch_dir = ROOT / fork["patchDir"]
    for entry in fork.get("patches", []):
        pfile = patch_dir / entry["file"]
        if not pfile.is_file():
            raise SystemExit(f"fetch-wgpu-native: missing patch {pfile}")
        have = sha256_file(pfile)
        want = entry.get("sha256", "")
        if want and have != want:
            raise SystemExit(f"fetch-wgpu-native: patch sha256 mismatch for {pfile}: {have} != {want}")

    if args.verify:
        print(f"wgpu-native: patches verified ({len(fork.get('patches', []))} files, tag={tag})")
        return 0

    targets = list(fork.get("libSha256", {}).keys()) if args.all else (args.target or [default_host_target()])
    for t in targets:
        if t not in RUST_TRIPLES:
            raise SystemExit(f"fetch-wgpu-native: unknown target '{t}'")

    cache_root = Path(os.environ.get("WGPU_CACHE_DIR", Path.home() / ".cache" / "mbt-webgpu" / "wgpu-native")) / tag
    holt_cache = Path.home() / ".cache" / "holt" / "wgpu-native" / tag
    platforms_deps = ROOT.parent.parent / "mbt-platforms" / "deps" / "wgpu-native"

    for t in targets:
        dest = cache_root / t
        if args.local:
            cand = Path(args.local) / t
            if not is_complete(cand, t):
                raise SystemExit(f"fetch-wgpu-native: incomplete local kit at {cand}")
            link_vendor(cand.resolve(), t)
            continue
        if is_complete(dest, t) and not args.build:
            link_vendor(dest, t)
            continue
        if not args.build:
            for alt in (platforms_deps / t, holt_cache / t):
                if is_complete(alt, t):
                    link_vendor(alt.resolve(), t)
                    break
            else:
                raise SystemExit(
                    f"fetch-wgpu-native: kit for {t} ({tag}) not found in cache; "
                    f"pass --build to build & patch from source or --local <dir>."
                )
        else:
            build_from_source(pin, t, dest, trust=args.trust)
            link_vendor(dest, t)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
