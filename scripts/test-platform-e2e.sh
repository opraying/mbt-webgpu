#!/usr/bin/env bash
# Multi-platform real-GPU W3C WebGPU E2E runner for opraying/webgpu.
# Executes the shared 16-suite zero-FFI conformance suite (`tests/conformance`)
# across real native GPU drivers and real browser/WebView JS engines.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
GITHUB_ROOT="$(cd "${REPO_ROOT}/.." && pwd)"
WS_ROOT="$(cd "${GITHUB_ROOT}/.." && pwd)"

export PATH="${PATH}:${HOME}/.moon/bin"
if [[ -z "${MOON_HOME:-}" && -d "${WS_ROOT}/mbt-platforms/local-registry/moon-home" ]]; then
  export MOON_HOME="${WS_ROOT}/mbt-platforms/local-registry/moon-home"
fi

usage() {
  cat <<'EOF'
Usage: ./scripts/test-platform-e2e.sh [OPTIONS]

Run real-GPU end-to-end W3C WebGPU conformance suites (16 suites, exact pixel
RGBA & buffer byte assertions) across native and JS targets.

Options:
  --macos          Build JS E2E bundle and run macOS Metal (standalone CAMetalLayer,
                   AppKit NSWindow + NSView, and WebKit WKWebView --target js)
  --ios-sim        Cross-compile for ios-aarch64-simulator and run inside booted
                   iOS Simulator via `xcrun simctl spawn`
  --linux-docker   Build/run Ubuntu 24.04 Docker container with GTK4 + GdkX11 +
                   Xvfb + Mesa Lavapipe Vulkan (`linux-aarch64` / `linux-x86_64`)
  --windows        Run Windows 11 MSVC native (Vulkan HWND :direct + DX12) and
                   Microsoft Edge (--target js) via SSH (`WEBGPU_WIN_SSH`)
  --android        Cross-compile & link android-aarch64 ELF binary via Android NDK
                   (and execute via `adb` if a device/emulator is online)
  --all            Run every available target on this host
  -h, --help       Show this help and exit 0

Environment overrides:
  MOON_HOME          MoonBit registry cache home (auto-detected if present)
  WEBGPU_WIN_SSH     Remote Windows SSH target (e.g. user@host) for --windows
  WEBGPU_WIN_DIR     Remote Windows working dir (default: C:\Temp\mbt-webgpu-e2e)
  WEBGPU_WIN_VCVARS  Visual Studio vcvars64.bat path on Windows
  ANDROID_NDK_HOME   Android NDK root (auto-detected under ANDROID_HOME if unset)
  JNI_ANDROID_ENV    Optional shell file exporting ANDROID_HOME / PATH
EOF
}

RUN_MACOS=0
RUN_IOS_SIM=0
RUN_LINUX=0
RUN_WINDOWS=0
RUN_ANDROID=0
RUN_ALL=0

if [[ $# -eq 0 ]]; then
  usage
  exit 2
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --macos) RUN_MACOS=1 ;;
    --ios-sim) RUN_IOS_SIM=1 ;;
    --linux-docker) RUN_LINUX=1 ;;
    --windows) RUN_WINDOWS=1 ;;
    --android) RUN_ANDROID=1 ;;
    --all) RUN_ALL=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

if [[ "${RUN_ALL}" -eq 1 ]]; then
  if [[ "$(uname -s)" == "Darwin" ]]; then
    RUN_MACOS=1
    RUN_IOS_SIM=1
  fi
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    RUN_LINUX=1
  fi
  if [[ -n "${WEBGPU_WIN_SSH:-}" ]]; then
    RUN_WINDOWS=1
  fi
  RUN_ANDROID=1
fi

build_js_bundle() {
  echo "==> Building tests/js_e2e_client (--target js --release)"
  (
    cd "${REPO_ROOT}/tests/js_e2e_client"
    moon build . --target js --release --deny-warn
  )
  JS_BUNDLE="${REPO_ROOT}/tests/js_e2e_client/_build/js/release/build/opraying/webgpu_js_e2e_client/webgpu_js_e2e_client.js"
  if [[ ! -f "${JS_BUNDLE}" ]]; then
    echo "error: expected JS bundle at ${JS_BUNDLE}" >&2
    exit 1
  fi
}

run_macos() {
  build_js_bundle
  echo "==> [macOS] Native Metal (CAMetalLayer + AppKit NSWindow) & WKWebView JS"
  (
    cd "${REPO_ROOT}/tests/apple_e2e"
    export MBT_WEBGPU_JS_BUNDLE="${JS_BUNDLE}"
    moon test -p opraying/webgpu_apple_e2e --target native --deny-warn -v
    moon test -p opraying/webgpu_apple_e2e/macos_e2e --target native --deny-warn -v
  )
}

run_ios_sim() {
  echo "==> [iOS Simulator] Cross-compiling & running ios-aarch64-simulator Metal E2E"
  local apple_cc="${GITHUB_ROOT}/mbt-objc2/scripts/apple-cc/cc"
  if [[ ! -x "${apple_cc}" ]]; then
    echo "error: missing Apple cross-compiler wrapper at ${apple_cc}" >&2
    exit 1
  fi
  (
    cd "${REPO_ROOT}/tests/apple_e2e"
    MOON_CC="${apple_cc}" \
      OBJC2_TARGET="ios-sim" \
      WGPU_TARGET="ios-aarch64-simulator" \
      moon test --build-only -p opraying/webgpu_apple_e2e --target native --target-dir _build/ios-sim --deny-warn
  )
  local exe="${REPO_ROOT}/tests/apple_e2e/_build/ios-sim/native/debug/test/opraying/webgpu_apple_e2e/webgpu_apple_e2e.internal_test.exe"
  if ! otool -l "${exe}" | grep -Eq "platform (7|IOSSIMULATOR)$"; then
    echo "error: ${exe} is not an iOS Simulator Mach-O binary" >&2
    exit 1
  fi
  local udid
  udid="$(xcrun simctl list devices available -j | python3 -c '
import json, subprocess, sys
data = json.load(sys.stdin)["devices"]
booted, fallback = [], []
for rt, devs in data.items():
    if "SimRuntime.iOS-" not in rt:
        continue
    for d in devs:
        if not d.get("isAvailable"):
            continue
        if d.get("state") == "Booted":
            booted.append(d["udid"])
        elif "iPhone" in d.get("name", ""):
            fallback.append(d["udid"])
if booted:
    print(booted[0])
elif fallback:
    u = fallback[0]
    subprocess.check_call(["xcrun", "simctl", "boot", u])
    subprocess.call(["xcrun", "simctl", "bootstatus", u], stdout=subprocess.DEVNULL)
    print(u)
else:
    sys.exit("no available iOS Simulator device found")
')"
  echo "    Simulator UDID: ${udid}"
  local out
  out="$(xcrun simctl spawn "${udid}" "${exe}" "metal_host.mbt:0-1")"
  echo "${out}"
  if ! printf '%s\n' "${out}" | grep -q '"ok":true.*"passed":17.*"failed":0'; then
    echo "error: iOS Simulator E2E did not report 17/17 ok" >&2
    exit 1
  fi
}

run_linux_docker() {
  echo "==> [Linux Docker] GTK4 + GdkX11 + Xvfb + Mesa Lavapipe Vulkan E2E"
  local arch target_arch
  arch="$(uname -m)"
  if [[ "${arch}" == "arm64" || "${arch}" == "aarch64" ]]; then
    target_arch="linux-aarch64"
  else
    target_arch="linux-x86_64"
  fi
  if ! docker image inspect mbt-webgpu-linux-e2e >/dev/null 2>&1; then
    docker build -t mbt-webgpu-linux-e2e \
      -f "${REPO_ROOT}/scripts/docker/Dockerfile.linux-e2e" \
      "${REPO_ROOT}/scripts/docker"
  fi
  local wgpu_deps="${WGPU_NATIVE_DIR:-${WS_ROOT}/mbt-platforms/deps/wgpu-native}"
  local moon_home_src="${MOON_HOME:-${HOME}/.moon}"
  docker run --rm \
    -v "${REPO_ROOT}:/work/github/mbt-webgpu" \
    -v "${GITHUB_ROOT}/mbt-linux:/work/github/mbt-linux" \
    -v "${wgpu_deps}:/work/mbt-platforms/deps/wgpu-native:ro" \
    -v "${moon_home_src}:/tmp/moon-home-src:ro" \
    -e "WGPU_TARGET=${target_arch}" \
    -e "WGPU_BACKEND=vulkan" \
    -e "GTK_A11Y=none" \
    -e "VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/lvp_icd.json" \
    mbt-webgpu-linux-e2e \
    bash -lc 'set -euo pipefail
      cp -a /tmp/moon-home-src /tmp/moon-home
      export MOON_HOME=/tmp/moon-home
      export WGPU_NATIVE_DIR="/work/mbt-platforms/deps/wgpu-native/${WGPU_TARGET}"
      cd /work/github/mbt-webgpu/tests/linux_e2e
      xvfb-run -a -s "-screen 0 1280x720x24" \
        moon test -p opraying/webgpu_linux_e2e --target native --target-dir /tmp/build-linux-e2e --deny-warn -v
    '
}

run_windows() {
  local host="${WEBGPU_WIN_SSH:-}"
  if [[ -z "${host}" ]]; then
    echo "error: --windows requires WEBGPU_WIN_SSH=<user@host> on non-Windows hosts" >&2
    exit 1
  fi
  build_js_bundle
  echo "==> [Windows 11 Remote: ${host}] Native Vulkan HWND (:direct) + DX12 + Edge JS"
  local rdir="${WEBGPU_WIN_DIR:-C:\\Temp\\mbt-webgpu-e2e}"
  local rdir_posix="${rdir//\\//}"
  local vcvars="${WEBGPU_WIN_VCVARS:-C:\\Program Files (x86)\\Microsoft Visual Studio\\2022\\BuildTools\\VC\\Auxiliary\\Build\\vcvars64.bat}"
  local opts=(-o StrictHostKeyChecking=no -o BatchMode=yes)
  local tmp
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' RETURN

  mkdir -p "${tmp}/stage/github" \
    "${tmp}/stage/mbt-platforms/deps/wgpu-native" \
    "${tmp}/stage/js_bundle" \
    "${tmp}/stage/moon_home/registry/cache/opraying/js"

  COPYFILE_DISABLE=1 tar -C "${GITHUB_ROOT}" \
    --exclude='mbt-webgpu/.git' \
    --exclude='mbt-webgpu/_build' \
    --exclude='mbt-webgpu/.mooncakes' \
    --exclude='mbt-webgpu/target' \
    --exclude='mbt-webgpu/tests/*/_build' \
    --exclude='mbt-webgpu/tests/*/.mooncakes' \
    -cf - mbt-webgpu | tar -C "${tmp}/stage/github" -xf -

  mkdir -p "${tmp}/stage/github/mbt-win32/generated"
  local win32_items=(moon.mod scripts Win32Runtime Winuser Libloaderapi Errhandlingapi Foundation)
  local g
  for g in Winuser Libloaderapi Errhandlingapi Foundation; do
    if [[ -d "${GITHUB_ROOT}/mbt-win32/generated/${g}" ]]; then
      win32_items+=("generated/${g}")
    fi
  done
  COPYFILE_DISABLE=1 tar -h -C "${GITHUB_ROOT}/mbt-win32" \
    --exclude='*/_build' \
    -cf - "${win32_items[@]}" \
    | tar -C "${tmp}/stage/github/mbt-win32" -xf -

  local wgpu_win="${WS_ROOT}/mbt-platforms/deps/wgpu-native/windows-x86_64-msvc"
  cp -R "${wgpu_win}" "${tmp}/stage/mbt-platforms/deps/wgpu-native/"
  cp "${JS_BUNDLE}" "${tmp}/stage/js_bundle/webgpu_js_e2e_client.js"
  if [[ -d "${MOON_HOME:-}/registry/index" ]]; then
    cp -R "${MOON_HOME}/registry/index" "${tmp}/stage/moon_home/registry/"
  fi
  if [[ -f "${MOON_HOME:-}/registry/cache/opraying/js/0.2.0.zip" ]]; then
    cp "${MOON_HOME}/registry/cache/opraying/js/0.2.0.zip" "${tmp}/stage/moon_home/registry/cache/opraying/js/"
  fi

  cat >"${tmp}/stage/run_edge_js_e2e.mjs" <<'JSEOF'
import http from "node:http";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn } from "node:child_process";

const bundlePath = process.argv[2];
const bundleJs = fs.readFileSync(bundlePath);
const html = Buffer.from(`<!doctype html>
<html><body>
<canvas id="gpu-canvas-1" width="16" height="16"></canvas>
<canvas id="gpu-canvas-2" width="16" height="16"></canvas>
<script src="/bundle.js"></script>
<script>
(async () => {
  try {
    for (let i = 0; i < 4; i++) {
      if (navigator.gpu && await navigator.gpu.requestAdapter()) break;
      await new Promise((r) => setTimeout(r, 300));
    }
    const out = await globalThis.__mbtWebgpuRunE2E();
    await fetch('/report', { method: 'POST', body: out });
  } catch (e) {
    await fetch('/report', { method: 'POST', body: JSON.stringify({ ok: false, error: String((e && e.stack) || e) }) });
  }
})();
</script>
</body></html>`);

let resolveReport;
const reportPromise = new Promise((res) => { resolveReport = res; });
const server = http.createServer((req, res) => {
  if (req.method === "GET" && req.url === "/bundle.js") {
    res.writeHead(200, { "Content-Type": "application/javascript" });
    res.end(bundleJs);
  } else if (req.method === "POST" && req.url === "/report") {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => {
      res.writeHead(200);
      res.end("ok");
      resolveReport(Buffer.concat(chunks).toString("utf8"));
    });
  } else {
    res.writeHead(200, { "Content-Type": "text/html; charset=utf-8" });
    res.end(html);
  }
});

await new Promise((res) => server.listen(0, "127.0.0.1", res));
const { port } = server.address();
const edge = [
  "C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe",
  "C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe",
].find((p) => fs.existsSync(p));
if (!edge) {
  console.error("ERROR: msedge.exe not found");
  process.exit(1);
}

const profile = fs.mkdtempSync(path.join(os.tmpdir(), "mbt_edge_"));
let stderr = "";
const child = spawn(
  edge,
  [
    "--headless=new",
    "--enable-gpu",
    "--enable-unsafe-webgpu",
    "--ignore-gpu-blocklist",
    "--no-first-run",
    "--no-default-browser-check",
    `--user-data-dir=${profile}`,
    `http://127.0.0.1:${port}/`,
  ],
  { stdio: ["ignore", "pipe", "pipe"] },
);
child.stderr.on("data", (d) => { stderr += d.toString("utf8"); });
const timer = setTimeout(() => {
  try { child.kill(); } catch {}
  console.error("ERROR: Edge WebGPU E2E timed out:", stderr.slice(-1000));
  process.exit(1);
}, 60000);

const raw = await reportPromise;
clearTimeout(timer);
try { child.kill(); } catch {}
server.close();
try { fs.rmSync(profile, { recursive: true, force: true }); } catch {}

console.log("win32-edge-js:", raw);
const data = JSON.parse(raw);
if (!(data.ok === true && data.backend === "webgpu" && data.passed === 17 && data.failed === 0)) {
  console.error("ERROR: Edge JS E2E failed:", raw);
  process.exit(1);
}
console.log("win32-edge-js: PASS (17/17)");
process.exit(0);
JSEOF

  cat >"${tmp}/stage/run_all.ps1" <<PSEOF
\$ErrorActionPreference = 'Stop'
\$root = '${rdir}'
\$env:MOON_HOME = "\$root\\moon_home"
\$env:WGPU_TARGET = 'windows-x86_64-msvc'
\$env:WGPU_NATIVE_DIR = "\$root\\mbt-platforms\\deps\\wgpu-native\\windows-x86_64-msvc"

\$bat = "\$root\\run_native.cmd"
@"
@echo off
call "${vcvars}" >nul || exit /b 1
cd /d \$root\\github\\mbt-webgpu\\tests\\win32_e2e || exit /b 1
moon build . --target native --release --deny-warn || exit /b 1
_build\\native\\release\\build\\opraying\\webgpu_win32_e2e\\webgpu_win32_e2e.exe || exit /b 1
"@ | Set-Content -Encoding ASCII \$bat

Write-Host "=== 1. Windows 11 Native Vulkan HWND (:direct) + DX12 ==="
cmd /c \$bat
if (\$LASTEXITCODE -ne 0) { exit \$LASTEXITCODE }

Write-Host "=== 2. Windows 11 Edge WebGPU JS (--target js) ==="
node "\$root\\run_edge_js_e2e.mjs" "\$root\\js_bundle\\webgpu_js_e2e_client.js"
exit \$LASTEXITCODE
PSEOF

  COPYFILE_DISABLE=1 tar -C "${tmp}/stage" -czf "${tmp}/bundle.tar.gz" .
  ssh "${opts[@]}" "${host}" "powershell -NoProfile -Command \"if (Test-Path '${rdir}') { Remove-Item -Recurse -Force '${rdir}' }; New-Item -ItemType Directory -Force -Path '${rdir}' | Out-Null\""
  scp "${opts[@]}" -q "${tmp}/bundle.tar.gz" "${host}:${rdir_posix}/bundle.tar.gz"
  ssh "${opts[@]}" "${host}" "powershell -NoProfile -Command \"tar -xzf '${rdir}\\bundle.tar.gz' -C '${rdir}'; & powershell -NoProfile -ExecutionPolicy Bypass -File '${rdir}\\run_all.ps1'; exit \$LASTEXITCODE\""
}

run_android() {
  echo "==> [Android] Cross-compiling & linking android-aarch64 NDK binary"
  if [[ -n "${JNI_ANDROID_ENV:-}" && -f "${JNI_ANDROID_ENV}" ]]; then
    # shellcheck disable=SC1090
    source "${JNI_ANDROID_ENV}"
  fi
  local ndk_home="${ANDROID_NDK_HOME:-}"
  if [[ -z "${ndk_home}" ]]; then
    local sdk="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
    if [[ -d "${sdk}/ndk" ]]; then
      ndk_home="$(ls -1d "${sdk}/ndk"/* 2>/dev/null | sort -V | tail -n 1 || true)"
    fi
  fi
  if [[ -z "${ndk_home}" || ! -d "${ndk_home}" ]]; then
    echo "error: Android NDK not found (set ANDROID_NDK_HOME or ANDROID_HOME)" >&2
    exit 1
  fi
  local host_tag="darwin-x86_64"
  if [[ "$(uname -s)" == "Linux" ]]; then
    host_tag="linux-x86_64"
  fi
  local ndk_bin="${ndk_home}/toolchains/llvm/prebuilt/${host_tag}/bin"
  local cc="${ndk_bin}/aarch64-linux-android28-clang"
  local ar="${ndk_bin}/llvm-ar"
  if [[ ! -x "${cc}" ]]; then
    echo "error: missing NDK clang at ${cc}" >&2
    exit 1
  fi
  (
    cd "${REPO_ROOT}/tests/android_e2e"
    WGPU_TARGET="android-aarch64" \
      MOON_CC="${cc}" \
      MOON_AR="${ar}" \
      moon build . --target native --target-dir _build/android-arm64 --release --deny-warn
  )
  local bin="${REPO_ROOT}/tests/android_e2e/_build/android-arm64/native/release/build/opraying/webgpu_android_e2e/webgpu_android_e2e.exe"
  file "${bin}" | grep -q "ARM aarch64"
  "${ndk_bin}/llvm-readelf" -d "${bin}" | grep -q "libandroid.so"
  "${ndk_bin}/llvm-readelf" -d "${bin}" | grep -q "liblog.so"
  echo "    android-aarch64 binary ok: ${bin}"

  if command -v adb >/dev/null 2>&1; then
    local serial
    serial="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
    if [[ -n "${serial}" ]]; then
      echo "    Running on connected Android device: ${serial}"
      adb -s "${serial}" push "${bin}" /data/local/tmp/webgpu_android_e2e >/dev/null
      adb -s "${serial}" shell "chmod +x /data/local/tmp/webgpu_android_e2e && /data/local/tmp/webgpu_android_e2e"
    fi
  fi
}

[[ "${RUN_MACOS}" -eq 1 ]] && run_macos
[[ "${RUN_IOS_SIM}" -eq 1 ]] && run_ios_sim
[[ "${RUN_LINUX}" -eq 1 ]] && run_linux_docker
[[ "${RUN_WINDOWS}" -eq 1 ]] && run_windows
[[ "${RUN_ANDROID}" -eq 1 ]] && run_android

echo "test-platform-e2e: ok"
