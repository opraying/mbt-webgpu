#!/usr/bin/env bash
# Build and launch the standalone macOS AppKit + iOS Simulator UIKit
# live WebGPU windowed showcase for opraying/webgpu.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
GITHUB_ROOT="$(cd "${REPO_ROOT}/.." && pwd)"
WS_ROOT="$(cd "${GITHUB_ROOT}/.." && pwd)"

export PATH="${PATH}:${HOME}/.moon/bin"
if [[ -z "${MOON_HOME:-}" && -d "${WS_ROOT}/mbt-platforms/local-registry/moon-home" ]]; then
  export MOON_HOME="${WS_ROOT}/mbt-platforms/local-registry/moon-home"
fi
unset MOON_REGISTRY_API MOONCAKES_REGISTRY

usage() {
  cat <<'EOF'
Usage: ./examples/apple_window/run.sh [OPTIONS]

Build and launch standalone pure-MoonBit WebGPU windowed demos with live GPU
rendering and telemetry HUD across Apple platforms (macOS, iOS, visionOS,
tvOS, and watchOS Simulator).

Options:
  --macos                  Build & open visible macOS WebGPUShowcase.app window
  --ios-sim                Cross-compile, install & launch visible iOS Simulator app
  --visionos-sim           Cross-compile, install & launch visible visionOS Simulator app
  --tvos-sim               Cross-compile, install & launch visible tvOS Simulator (Apple TV) app
  --watchos-sim            Cross-compile, install & launch visible watchOS Simulator (Apple Watch) app
  --both                   Launch both macOS and iOS Simulator windows live
  --all-apple              Launch macOS, iOS, visionOS, tvOS, and watchOS Simulator apps live
  --smoke                  Run non-interactive 20-frame GPU smoke across available Apple platforms
  --frames N               Run macOS executable directly for N frames then exit
  --headless-frames N      Run simulator binaries via simctl spawn for N frames
  --foreground             Run macOS executable directly in foreground (no .app open)
  --scene N                Initial WGSL scene index for macOS (0, 1, or 2)
  -h, --help               Show this help and exit 0
EOF
}

RUN_MACOS=0
RUN_IOS=0
RUN_VISIONOS=0
RUN_TVOS=0
RUN_WATCHOS=0
RUN_SMOKE=0
MACOS_FRAMES=0
MACOS_FOREGROUND=0
MACOS_SCENE=0
IOS_HEADLESS_FRAMES=0

if [[ $# -eq 0 ]]; then
  usage
  exit 2
fi

while [[ $# -gt 0 ]]; do
  case "$1" in
    --macos) RUN_MACOS=1 ;;
    --ios-sim) RUN_IOS=1 ;;
    --visionos-sim) RUN_VISIONOS=1 ;;
    --tvos-sim) RUN_TVOS=1 ;;
    --watchos-sim) RUN_WATCHOS=1 ;;
    --both)
      RUN_MACOS=1
      RUN_IOS=1
      ;;
    --all-apple)
      RUN_MACOS=1
      RUN_IOS=1
      RUN_VISIONOS=1
      RUN_TVOS=1
      RUN_WATCHOS=1
      ;;
    --smoke) RUN_SMOKE=1 ;;
    --frames)
      MACOS_FRAMES="${2:?missing value for --frames}"
      shift
      ;;
    --headless-frames)
      IOS_HEADLESS_FRAMES="${2:?missing value for --headless-frames}"
      shift
      ;;
    --foreground) MACOS_FOREGROUND=1 ;;
    --scene)
      MACOS_SCENE="${2:?missing value for --scene}"
      shift
      ;;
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

if [[ "${RUN_SMOKE}" -eq 1 ]]; then
  RUN_MACOS=1
  RUN_IOS=1
  if xcrun simctl list runtimes available 2>/dev/null | grep -q "xrOS"; then
    RUN_VISIONOS=1
  fi
  if xcrun simctl list runtimes available 2>/dev/null | grep -q "tvOS"; then
    RUN_TVOS=1
  fi
  if xcrun simctl list runtimes available 2>/dev/null | grep -q "watchOS"; then
    RUN_WATCHOS=1
  fi
  if [[ "${MACOS_FRAMES}" -eq 0 ]]; then
    MACOS_FRAMES=20
  fi
  if [[ "${IOS_HEADLESS_FRAMES}" -eq 0 ]]; then
    IOS_HEADLESS_FRAMES=20
  fi
fi

find_or_boot_ios_sim() {
  xcrun simctl list devices available -j | python3 -c '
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
    sys.exit("error: no available iOS Simulator runtime/device found")
'
}

build_and_run_macos() {
  echo "==> [macOS] Building examples/apple_window/cmd/Macos (--target native --release)"
  (
    cd "${SCRIPT_DIR}"
    moon build cmd/Macos --target native --release --deny-warn
  )
  local bin="${SCRIPT_DIR}/_build/native/release/build/opraying/webgpu_apple_window/cmd/Macos/Macos.exe"
  if [[ ! -x "${bin}" ]]; then
    echo "error: expected macOS executable at ${bin}" >&2
    exit 1
  fi

  if [[ "${MACOS_FRAMES}" -gt 0 || "${MACOS_FOREGROUND}" -eq 1 ]]; then
    local extra=()
    if [[ "${MACOS_FRAMES}" -gt 0 ]]; then
      extra+=(--frames "${MACOS_FRAMES}")
    fi
    if [[ "${MACOS_SCENE}" -gt 0 ]]; then
      extra+=(--scene "${MACOS_SCENE}")
    fi
    echo "==> [macOS] Running ${bin} ${extra[*]}"
    "${bin}" "${extra[@]}"
    if [[ "${RUN_SMOKE}" -eq 1 ]]; then
      echo "==> [macOS] Running 4x Multi-GPU-View smoke (${MACOS_FRAMES} frames)"
      "${bin}" --frames "${MACOS_FRAMES}" --multi-view
    fi
    return
  fi

  local app_dir="${SCRIPT_DIR}/_build/macos-app/WebGPUShowcase.app"
  rm -rf "${app_dir}"
  mkdir -p "${app_dir}/Contents/MacOS"
  cp "${bin}" "${app_dir}/Contents/MacOS/WebGPUShowcase"
  chmod +x "${app_dir}/Contents/MacOS/WebGPUShowcase"
  cat > "${app_dir}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>WebGPUShowcase</string>
  <key>CFBundleIdentifier</key>
  <string>dev.opraying.webgpu-showcase-mac</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>WebGPU Showcase</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.6.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
</dict>
</plist>
PLIST
  /usr/bin/codesign --force --sign - "${app_dir}" >/dev/null 2>&1 || true
  echo "==> [macOS] Launching ${app_dir}"
  open -n "${app_dir}"
}

build_and_run_ios() {
  local apple_cc="${APPLE_CC:-${GITHUB_ROOT}/mbt-objc2/scripts/apple-cc/cc}"
  if [[ ! -x "${apple_cc}" ]]; then
    echo "error: missing Apple cross-compiler wrapper at ${apple_cc}" >&2
    exit 1
  fi
  echo "==> [iOS Simulator] Cross-compiling examples/apple_window/cmd/Ios (ios-aarch64-simulator)"
  (
    cd "${SCRIPT_DIR}"
    MOON_CC="${apple_cc}" \
      OBJC2_TARGET="ios-sim" \
      WGPU_TARGET="ios-aarch64-simulator" \
      moon build cmd/Ios --target native --target-dir _build/ios-sim --deny-warn
  )
  local bin="${SCRIPT_DIR}/_build/ios-sim/native/debug/build/opraying/webgpu_apple_window/cmd/Ios/Ios.exe"
  if [[ ! -x "${bin}" ]]; then
    echo "error: expected iOS Simulator executable at ${bin}" >&2
    exit 1
  fi
  if ! otool -l "${bin}" | grep -Eq "platform (7|IOSSIMULATOR)$"; then
    echo "error: ${bin} is not an iOS Simulator Mach-O binary" >&2
    exit 1
  fi

  local udid
  udid="$(find_or_boot_ios_sim)"
  echo "    Simulator UDID: ${udid}"

  if [[ "${IOS_HEADLESS_FRAMES}" -gt 0 ]]; then
    echo "==> [iOS Simulator] Running headless GPU smoke (${IOS_HEADLESS_FRAMES} frames)"
    xcrun simctl spawn "${udid}" "${bin}" --headless-frames "${IOS_HEADLESS_FRAMES}"
    if [[ "${RUN_SMOKE}" -eq 1 ]]; then
      echo "==> [iOS Simulator] Running 4x Multi-GPU-View headless smoke (${IOS_HEADLESS_FRAMES} frames)"
      xcrun simctl spawn "${udid}" "${bin}" --headless-frames "${IOS_HEADLESS_FRAMES}" --multi-view
    fi
    return
  fi

  local bundle_id="dev.opraying.webgpu-showcase"
  local app_dir="${SCRIPT_DIR}/_build/ios-app/WebGPUShowcase.app"
  rm -rf "${app_dir}"
  mkdir -p "${app_dir}"
  cp "${bin}" "${app_dir}/WebGPUShowcase"
  chmod +x "${app_dir}/WebGPUShowcase"
  cat > "${app_dir}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>WebGPUShowcase</string>
  <key>CFBundleIdentifier</key>
  <string>dev.opraying.webgpu-showcase</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>WebGPU Showcase</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.6.0</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>iPhoneSimulator</string>
  </array>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>DTPlatformName</key>
  <string>iphonesimulator</string>
  <key>DTSDKName</key>
  <string>iphonesimulator</string>
  <key>LSRequiresIPhoneOS</key>
  <true/>
  <key>MinimumOSVersion</key>
  <string>17.0</string>
  <key>UIDeviceFamily</key>
  <array>
    <integer>1</integer>
    <integer>2</integer>
  </array>
  <key>UILaunchScreen</key>
  <dict/>
  <key>UIApplicationSceneManifest</key>
  <dict>
    <key>UIApplicationSupportsMultipleScenes</key>
    <false/>
    <key>UISceneConfigurations</key>
    <dict>
      <key>UIWindowSceneSessionRoleApplication</key>
      <array>
        <dict>
          <key>UISceneConfigurationName</key>
          <string>Default Configuration</string>
          <key>UISceneDelegateClassName</key>
          <string>MbtWebGpuSceneDelegate</string>
        </dict>
      </array>
    </dict>
  </dict>
  <key>UIRequiredDeviceCapabilities</key>
  <array>
    <string>arm64</string>
  </array>
  <key>UISupportedInterfaceOrientations</key>
  <array>
    <string>UIInterfaceOrientationPortrait</string>
    <string>UIInterfaceOrientationLandscapeLeft</string>
    <string>UIInterfaceOrientationLandscapeRight</string>
  </array>
</dict>
</plist>
PLIST
  /usr/bin/codesign --force --sign - "${app_dir}" >/dev/null 2>&1 || true
  echo "==> [iOS Simulator] Installing & launching ${bundle_id}"
  local sim_app
  sim_app="$(xcode-select -p)/Applications/Simulator.app"
  if [[ -d "${sim_app}" ]]; then
    open -a "${sim_app}" || true
  else
    open -a Simulator >/dev/null 2>&1 || true
  fi
  xcrun simctl terminate "${udid}" "${bundle_id}" >/dev/null 2>&1 || true
  xcrun simctl install "${udid}" "${app_dir}"
  xcrun simctl launch "${udid}" "${bundle_id}"
}

stage_visionos_sim_wgpu() {
  local out_dir="${SCRIPT_DIR}/_build/wgpu-xrsim"
  local out_lib="${out_dir}/lib/libwgpu_native.a"
  if [[ -f "${out_lib}" && -f "${out_dir}/include/webgpu/webgpu.h" ]]; then
    return 0
  fi
  local src_lib=""
  for cand in \
    "${WGPU_NATIVE_DIR:-}/ios-aarch64-simulator/lib/libwgpu_native.a" \
    "${WGPU_NATIVE_DIR:-}/lib/libwgpu_native.a" \
    "${REPO_ROOT}/vendor/wgpu-native/ios-aarch64-simulator/lib/libwgpu_native.a" \
    "${WS_ROOT}/mbt-platforms/deps/wgpu-native/ios-aarch64-simulator/lib/libwgpu_native.a"; do
    if [[ -f "${cand}" ]]; then
      src_lib="${cand}"
      break
    fi
  done
  if [[ -z "${src_lib}" ]]; then
    echo "error: could not locate ios-aarch64-simulator/lib/libwgpu_native.a for visionOS staging" >&2
    exit 1
  fi
  mkdir -p "${out_dir}/include/webgpu" "${out_dir}/lib"
  cp "${REPO_ROOT}/WebGPUWgpuFfi/include/webgpu/webgpu.h" "${out_dir}/include/webgpu/webgpu.h"
  cp "${REPO_ROOT}/WebGPUWgpuFfi/include/webgpu/wgpu.h" "${out_dir}/include/webgpu/wgpu.h"
  python3 - "${src_lib}" "${out_lib}" <<'PY'
import struct, sys
src, dst = sys.argv[1], sys.argv[2]
buf = bytearray(open(src, "rb").read())
if buf[:8] != b"!<arch>\n":
    sys.exit("error: expected BSD ar static archive for libwgpu_native.a")
pos = 8
patched = 0
while pos + 60 <= len(buf):
    hdr = buf[pos:pos+60]
    name_raw = hdr[:16].decode("latin1").strip()
    size = int(hdr[48:58].decode("ascii").strip())
    body_start = pos + 60
    body_end = body_start + size
    m_start = body_start
    if name_raw.startswith("#1/"):
        m_start += int(name_raw[3:])
    if m_start + 32 <= body_end:
        magic, _, _, _, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", buf, m_start)
        if magic == 0xFEEDFACF:
            cpos = m_start + 32
            for _ in range(ncmds):
                cmd, cmdsize = struct.unpack_from("<II", buf, cpos)
                if cmd == 0x32 and cmdsize >= 24:
                    plat, _, _, _ = struct.unpack_from("<IIII", buf, cpos + 8)
                    if plat == 7:
                        struct.pack_into("<III", buf, cpos + 8, 12, 0x00020000, 0x00020000)
                        patched += 1
                cpos += cmdsize
    pos = body_end + (size % 2)
open(dst, "wb").write(buf)
print(f"    Staged visionOS Simulator wgpu kit ({patched} Mach-O members retagged IOSSIMULATOR -> XRSIMULATOR)")
PY
}

find_or_boot_visionos_sim() {
  xcrun simctl list devices available -j | python3 -c '
import json, subprocess, sys
data = json.load(sys.stdin)["devices"]
booted, fallback = [], []
for rt, devs in data.items():
    if "SimRuntime.xrOS-" not in rt:
        continue
    for d in devs:
        if not d.get("isAvailable"):
            continue
        if d.get("state") == "Booted":
            booted.append(d["udid"])
        else:
            fallback.append(d["udid"])
if booted:
    print(booted[0])
elif fallback:
    u = fallback[0]
    subprocess.check_call(["xcrun", "simctl", "boot", u])
    subprocess.call(["xcrun", "simctl", "bootstatus", u], stdout=subprocess.DEVNULL)
    print(u)
else:
    sys.exit("error: no available visionOS Simulator runtime/device found")
'
}

build_and_run_visionos() {
  local apple_cc="${APPLE_CC:-${GITHUB_ROOT}/mbt-objc2/scripts/apple-cc/cc}"
  if [[ ! -x "${apple_cc}" ]]; then
    echo "error: missing Apple cross-compiler wrapper at ${apple_cc}" >&2
    exit 1
  fi
  stage_visionos_sim_wgpu
  echo "==> [visionOS Simulator] Cross-compiling examples/apple_window/cmd/Ios (arm64-apple-xros-simulator)"
  (
    cd "${SCRIPT_DIR}"
    MOON_CC="${apple_cc}" \
      OBJC2_TARGET="visionos-sim" \
      WGPU_TARGET="ios-aarch64-simulator" \
      WGPU_NATIVE_DIR="${SCRIPT_DIR}/_build/wgpu-xrsim" \
      moon build cmd/Ios --target native --target-dir _build/visionos-sim --deny-warn
  )
  local bin="${SCRIPT_DIR}/_build/visionos-sim/native/debug/build/opraying/webgpu_apple_window/cmd/Ios/Ios.exe"
  if [[ ! -x "${bin}" ]]; then
    echo "error: expected visionOS Simulator executable at ${bin}" >&2
    exit 1
  fi
  if ! otool -l "${bin}" | grep -Eq "platform (12|XRSIMULATOR)$"; then
    echo "error: ${bin} is not a visionOS Simulator Mach-O binary" >&2
    exit 1
  fi

  local udid
  udid="$(find_or_boot_visionos_sim)"
  echo "    Vision Pro Simulator UDID: ${udid}"

  if [[ "${IOS_HEADLESS_FRAMES}" -gt 0 ]]; then
    echo "==> [visionOS Simulator] Running headless GPU smoke (${IOS_HEADLESS_FRAMES} frames)"
    xcrun simctl spawn "${udid}" "${bin}" --headless-frames "${IOS_HEADLESS_FRAMES}" --visionos
    return
  fi

  local bundle_id="dev.opraying.webgpu-showcase-visionos"
  local app_dir="${SCRIPT_DIR}/_build/visionos-app/WebGPUShowcase.app"
  rm -rf "${app_dir}"
  mkdir -p "${app_dir}"
  cp "${bin}" "${app_dir}/WebGPUShowcase"
  chmod +x "${app_dir}/WebGPUShowcase"
  cat > "${app_dir}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>WebGPUShowcase</string>
  <key>CFBundleIdentifier</key>
  <string>dev.opraying.webgpu-showcase-visionos</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>WebGPU Showcase</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.6.0</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>XRSimulator</string>
  </array>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>DTPlatformName</key>
  <string>xrsimulator</string>
  <key>DTSDKName</key>
  <string>xrsimulator</string>
  <key>MinimumOSVersion</key>
  <string>2.0</string>
  <key>UIDeviceFamily</key>
  <array>
    <integer>7</integer>
  </array>
  <key>UILaunchScreen</key>
  <dict/>
  <key>UIApplicationSceneManifest</key>
  <dict>
    <key>UIApplicationPreferredDefaultSceneSessionRole</key>
    <string>UIWindowSceneSessionRoleApplication</string>
    <key>UIApplicationSupportsMultipleScenes</key>
    <false/>
    <key>UISceneConfigurations</key>
    <dict>
      <key>UIWindowSceneSessionRoleApplication</key>
      <array>
        <dict>
          <key>UISceneConfigurationName</key>
          <string>Default Configuration</string>
          <key>UISceneDelegateClassName</key>
          <string>MbtWebGpuSceneDelegate</string>
        </dict>
      </array>
    </dict>
  </dict>
  <key>UIRequiredDeviceCapabilities</key>
  <array>
    <string>arm64</string>
  </array>
</dict>
</plist>
PLIST
  /usr/bin/codesign --force --sign - "${app_dir}" >/dev/null 2>&1 || true
  echo "==> [visionOS Simulator] Installing & launching ${bundle_id}"
  local sim_app
  sim_app="$(xcode-select -p)/Applications/Simulator.app"
  if [[ -d "${sim_app}" ]]; then
    open -a "${sim_app}" || true
  else
    open -a Simulator >/dev/null 2>&1 || true
  fi
  xcrun simctl terminate "${udid}" "${bundle_id}" >/dev/null 2>&1 || true
  xcrun simctl install "${udid}" "${app_dir}"
  xcrun simctl launch "${udid}" "${bundle_id}"
}

stage_tvos_sim_wgpu() {
  local out_dir="${SCRIPT_DIR}/_build/wgpu-tvsim"
  local out_lib="${out_dir}/lib/libwgpu_native.a"
  if [[ -f "${out_lib}" && -f "${out_dir}/include/webgpu/webgpu.h" ]]; then
    return 0
  fi
  local src_lib=""
  for cand in \
    "${WGPU_NATIVE_DIR:-}/ios-aarch64-simulator/lib/libwgpu_native.a" \
    "${WGPU_NATIVE_DIR:-}/lib/libwgpu_native.a" \
    "${REPO_ROOT}/vendor/wgpu-native/ios-aarch64-simulator/lib/libwgpu_native.a" \
    "${WS_ROOT}/mbt-platforms/deps/wgpu-native/ios-aarch64-simulator/lib/libwgpu_native.a"; do
    if [[ -f "${cand}" ]]; then
      src_lib="${cand}"
      break
    fi
  done
  if [[ -z "${src_lib}" ]]; then
    echo "error: could not locate ios-aarch64-simulator/lib/libwgpu_native.a for tvOS staging" >&2
    exit 1
  fi
  mkdir -p "${out_dir}/include/webgpu" "${out_dir}/lib"
  cp "${REPO_ROOT}/WebGPUWgpuFfi/include/webgpu/webgpu.h" "${out_dir}/include/webgpu/webgpu.h"
  cp "${REPO_ROOT}/WebGPUWgpuFfi/include/webgpu/wgpu.h" "${out_dir}/include/webgpu/wgpu.h"
  python3 - "${src_lib}" "${out_lib}" <<'PY'
import struct, sys
src, dst = sys.argv[1], sys.argv[2]
buf = bytearray(open(src, "rb").read())
if buf[:8] != b"!<arch>\n":
    sys.exit("error: expected BSD ar static archive for libwgpu_native.a")
pos = 8
patched = 0
while pos + 60 <= len(buf):
    hdr = buf[pos:pos+60]
    name_raw = hdr[:16].decode("latin1").strip()
    size = int(hdr[48:58].decode("ascii").strip())
    body_start = pos + 60
    body_end = body_start + size
    m_start = body_start
    if name_raw.startswith("#1/"):
        m_start += int(name_raw[3:])
    if m_start + 32 <= body_end:
        magic, _, _, _, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", buf, m_start)
        if magic == 0xFEEDFACF:
            cpos = m_start + 32
            for _ in range(ncmds):
                cmd, cmdsize = struct.unpack_from("<II", buf, cpos)
                if cmd == 0x32 and cmdsize >= 24:
                    plat, _, _, _ = struct.unpack_from("<IIII", buf, cpos + 8)
                    if plat == 7:
                        struct.pack_into("<III", buf, cpos + 8, 8, 0x00110000, 0x00110000)
                        patched += 1
                cpos += cmdsize
    pos = body_end + (size % 2)
open(dst, "wb").write(buf)
print(f"    Staged tvOS Simulator wgpu kit ({patched} Mach-O members retagged IOSSIMULATOR -> TVOSSIMULATOR)")
PY
}

find_or_boot_tvos_sim() {
  xcrun simctl list devices available -j | python3 -c '
import json, subprocess, sys
data = json.load(sys.stdin)["devices"]
booted, fallback = [], []
for rt, devs in data.items():
    if "SimRuntime.tvOS-" not in rt:
        continue
    for d in devs:
        if not d.get("isAvailable"):
            continue
        if d.get("state") == "Booted":
            booted.append(d["udid"])
        else:
            fallback.append(d["udid"])
if booted:
    print(booted[0])
elif fallback:
    u = fallback[0]
    subprocess.check_call(["xcrun", "simctl", "boot", u])
    subprocess.call(["xcrun", "simctl", "bootstatus", u], stdout=subprocess.DEVNULL)
    print(u)
else:
    sys.exit("error: no available tvOS Simulator runtime/device found")
'
}

build_and_run_tvos() {
  local apple_cc="${APPLE_CC:-${GITHUB_ROOT}/mbt-objc2/scripts/apple-cc/cc}"
  if [[ ! -x "${apple_cc}" ]]; then
    echo "error: missing Apple cross-compiler wrapper at ${apple_cc}" >&2
    exit 1
  fi
  stage_tvos_sim_wgpu
  echo "==> [tvOS Simulator] Cross-compiling examples/apple_window/cmd/Ios (arm64-apple-tvos-simulator)"
  (
    cd "${SCRIPT_DIR}"
    MOON_CC="${apple_cc}" \
      OBJC2_TARGET="tvos-sim" \
      WGPU_TARGET="ios-aarch64-simulator" \
      WGPU_NATIVE_DIR="${SCRIPT_DIR}/_build/wgpu-tvsim" \
      moon build cmd/Ios --target native --target-dir _build/tvos-sim --deny-warn
  )
  local bin="${SCRIPT_DIR}/_build/tvos-sim/native/debug/build/opraying/webgpu_apple_window/cmd/Ios/Ios.exe"
  if [[ ! -x "${bin}" ]]; then
    echo "error: expected tvOS Simulator executable at ${bin}" >&2
    exit 1
  fi
  if ! otool -l "${bin}" | grep -Eq "platform (8|TVOSSIMULATOR)$"; then
    echo "error: ${bin} is not a tvOS Simulator Mach-O binary" >&2
    exit 1
  fi

  local udid
  udid="$(find_or_boot_tvos_sim)"
  echo "    Apple TV Simulator UDID: ${udid}"

  if [[ "${IOS_HEADLESS_FRAMES}" -gt 0 ]]; then
    echo "==> [tvOS Simulator] Running headless GPU smoke (${IOS_HEADLESS_FRAMES} frames)"
    xcrun simctl spawn "${udid}" "${bin}" --headless-frames "${IOS_HEADLESS_FRAMES}" --tvos
    return
  fi

  local bundle_id="dev.opraying.webgpu-showcase-tvos"
  local app_dir="${SCRIPT_DIR}/_build/tvos-app/WebGPUShowcase.app"
  rm -rf "${app_dir}"
  mkdir -p "${app_dir}"
  cp "${bin}" "${app_dir}/WebGPUShowcase"
  chmod +x "${app_dir}/WebGPUShowcase"
  cat > "${app_dir}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>WebGPUShowcase</string>
  <key>CFBundleIdentifier</key>
  <string>dev.opraying.webgpu-showcase-tvos</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>WebGPU Showcase</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.6.0</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>AppleTVSimulator</string>
  </array>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>DTPlatformName</key>
  <string>appletvsimulator</string>
  <key>DTSDKName</key>
  <string>appletvsimulator</string>
  <key>MinimumOSVersion</key>
  <string>17.0</string>
  <key>UIDeviceFamily</key>
  <array>
    <integer>3</integer>
  </array>
  <key>UILaunchScreen</key>
  <dict/>
  <key>UIApplicationSceneManifest</key>
  <dict>
    <key>UIApplicationSupportsMultipleScenes</key>
    <false/>
    <key>UISceneConfigurations</key>
    <dict>
      <key>UIWindowSceneSessionRoleApplication</key>
      <array>
        <dict>
          <key>UISceneConfigurationName</key>
          <string>Default Configuration</string>
          <key>UISceneDelegateClassName</key>
          <string>MbtWebGpuSceneDelegate</string>
        </dict>
      </array>
    </dict>
  </dict>
  <key>UIRequiredDeviceCapabilities</key>
  <array>
    <string>arm64</string>
  </array>
</dict>
</plist>
PLIST
  /usr/bin/codesign --force --sign - "${app_dir}" >/dev/null 2>&1 || true
  echo "==> [tvOS Simulator] Installing & launching ${bundle_id}"
  local sim_app
  sim_app="$(xcode-select -p)/Applications/Simulator.app"
  if [[ -d "${sim_app}" ]]; then
    open -a "${sim_app}" || true
  else
    open -a Simulator >/dev/null 2>&1 || true
  fi
  xcrun simctl terminate "${udid}" "${bundle_id}" >/dev/null 2>&1 || true
  xcrun simctl install "${udid}" "${app_dir}"
  xcrun simctl launch "${udid}" "${bundle_id}"
}

stage_watchos_sim_wgpu() {
  local out_dir="${SCRIPT_DIR}/_build/wgpu-wksim"
  local out_lib="${out_dir}/lib/libwgpu_native.a"
  local watch_sdk
  watch_sdk="$(xcrun --sdk watchsimulator --show-sdk-path)"
  local ios_sdk
  ios_sdk="$(xcrun --sdk iphonesimulator --show-sdk-path)"
  local swift_tc
  swift_tc="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/watchsimulator"
  local shims_dir="${GITHUB_ROOT}/mbt-objc2/scripts/ios-shims"

  mkdir -p \
    "${out_dir}/include/webgpu" \
    "${out_dir}/lib" \
    "${out_dir}/bin" \
    "${out_dir}/Frameworks/Metal.framework" \
    "${out_dir}/Frameworks/IOSurface.framework"

  if [[ ! -f "${out_lib}" || ! -f "${out_dir}/include/webgpu/webgpu.h" ]]; then
    local src_lib=""
    for cand in \
      "${WGPU_NATIVE_DIR:-}/ios-aarch64-simulator/lib/libwgpu_native.a" \
      "${WGPU_NATIVE_DIR:-}/lib/libwgpu_native.a" \
      "${REPO_ROOT}/vendor/wgpu-native/ios-aarch64-simulator/lib/libwgpu_native.a" \
      "${WS_ROOT}/mbt-platforms/deps/wgpu-native/ios-aarch64-simulator/lib/libwgpu_native.a"; do
      if [[ -f "${cand}" ]]; then
        src_lib="${cand}"
        break
      fi
    done
    if [[ -z "${src_lib}" ]]; then
      echo "error: could not locate ios-aarch64-simulator/lib/libwgpu_native.a for watchOS staging" >&2
      exit 1
    fi
    cp "${REPO_ROOT}/WebGPUWgpuFfi/include/webgpu/webgpu.h" "${out_dir}/include/webgpu/webgpu.h"
    cp "${REPO_ROOT}/WebGPUWgpuFfi/include/webgpu/wgpu.h" "${out_dir}/include/webgpu/wgpu.h"
    python3 - "${src_lib}" "${out_lib}" <<'PY'
import struct, sys
src, dst = sys.argv[1], sys.argv[2]
buf = bytearray(open(src, "rb").read())
if buf[:8] != b"!<arch>\n":
    sys.exit("error: expected BSD ar static archive for libwgpu_native.a")
pos = 8
patched = 0
while pos + 60 <= len(buf):
    hdr = buf[pos:pos+60]
    name_raw = hdr[:16].decode("latin1").strip()
    size = int(hdr[48:58].decode("ascii").strip())
    body_start = pos + 60
    body_end = body_start + size
    m_start = body_start
    if name_raw.startswith("#1/"):
        m_start += int(name_raw[3:])
    if m_start + 32 <= body_end:
        magic, _, _, _, ncmds, _, _, _ = struct.unpack_from("<IIIIIIII", buf, m_start)
        if magic == 0xFEEDFACF:
            cpos = m_start + 32
            for _ in range(ncmds):
                cmd, cmdsize = struct.unpack_from("<II", buf, cpos)
                if cmd == 0x32 and cmdsize >= 24:
                    plat, _, _, _ = struct.unpack_from("<IIII", buf, cpos + 8)
                    if plat == 7:
                        struct.pack_into("<III", buf, cpos + 8, 9, 0x000B0000, 0x000B0000)
                        patched += 1
                cpos += cmdsize
    pos = body_end + (size % 2)
open(dst, "wb").write(buf)
print(f"    Staged watchOS Simulator wgpu kit ({patched} Mach-O members retagged IOSSIMULATOR -> WATCHOSSIMULATOR)")
PY
  fi

  # Stage Metal.tbd and IOSurface.tbd rewritten for watchos-simulator (runtime ships Metal.framework).
  for fw in Metal IOSurface; do
    local dst_tbd="${out_dir}/Frameworks/${fw}.framework/${fw}.tbd"
    if [[ ! -f "${dst_tbd}" ]]; then
      sed 's/ios-simulator/watchos-simulator/g' \
        "${ios_sdk}/System/Library/Frameworks/${fw}.framework/${fw}.tbd" \
        > "${dst_tbd}"
    fi
  done

  # Compile minimal SwiftUI WindowGroup bootstrapper so WatchKit/Carousel activates a UIWindowScene.
  local boot_swift="${out_dir}/watch_boot_v2.swift"
  local boot_obj="${out_dir}/lib/watch_boot_v2.o"
  cat > "${boot_swift}" <<'SWIFT'
import Foundation
import SwiftUI

struct MbtWatchRootView: View {
  var body: some View {
    Color.black
      .ignoresSafeArea()
      .onAppear {
        NotificationCenter.default.post(
          name: Notification.Name("MbtWatchSceneReady"),
          object: nil
        )
      }
  }
}

struct MbtWatchHostApp: App {
  var body: some Scene {
    WindowGroup {
      MbtWatchRootView()
    }
  }
}

@objc(MbtWatchSwiftBridge)
public final class MbtWatchSwiftBridge: NSObject {
  @objc public static func startApp() {
    MbtWatchHostApp.main()
  }
}
SWIFT
  if [[ ! -f "${boot_obj}" || "${boot_swift}" -nt "${boot_obj}" ]]; then
    xcrun --sdk watchsimulator swiftc \
      -target arm64-apple-watchos11.0-simulator \
      -sdk "${watch_sdk}" \
      -parse-as-library \
      -c "${boot_swift}" \
      -o "${boot_obj}"
  fi

  # Generate dedicated watchsimulator cc/ar wrapper that preserves staged Metal & IOSurface TBDs.
  cat > "${out_dir}/bin/cc" <<CCWRAP
#!/usr/bin/env bash
set -euo pipefail
is_compile=0
for a in "\$@"; do
  if [[ "\${a}" == "-c" ]]; then
    is_compile=1
    break
  fi
done
if [[ "\${is_compile}" -eq 1 ]]; then
  exec xcrun --sdk watchsimulator clang \\
    -target arm64-apple-watchos11.0-simulator \\
    -isysroot "${watch_sdk}" \\
    -isystem "${shims_dir}" \\
    "\$@"
fi
exec xcrun --sdk watchsimulator clang \\
  -target arm64-apple-watchos11.0-simulator \\
  -isysroot "${watch_sdk}" \\
  -F "${out_dir}/Frameworks" \\
  -L "${swift_tc}" \\
  -L "${watch_sdk}/usr/lib/swift" \\
  -Wl,-rpath,/usr/lib/swift \\
  "\$@" \\
  "${boot_obj}" \\
  -framework SwiftUI \\
  -framework WatchKit \\
  -framework UIKit \\
  -framework QuartzCore \\
  -framework Metal \\
  -framework IOSurface \\
  -framework CoreGraphics \\
  -framework Foundation \\
  -lobjc
CCWRAP
  chmod +x "${out_dir}/bin/cc"
  ln -sf /usr/bin/ar "${out_dir}/bin/ar"
}

find_or_boot_watchos_sim() {
  xcrun simctl list devices available -j | python3 -c '
import json, subprocess, sys
data = json.load(sys.stdin)["devices"]
booted, fallback = [], []
for rt, devs in data.items():
    if "SimRuntime.watchOS-" not in rt:
        continue
    for d in devs:
        if not d.get("isAvailable"):
            continue
        if d.get("state") == "Booted":
            booted.append(d["udid"])
        else:
            fallback.append(d["udid"])
if booted:
    print(booted[0])
elif fallback:
    u = fallback[0]
    subprocess.check_call(["xcrun", "simctl", "boot", u])
    subprocess.call(["xcrun", "simctl", "bootstatus", u], stdout=subprocess.DEVNULL)
    print(u)
else:
    sys.exit("error: no available watchOS Simulator runtime/device found")
'
}

build_and_run_watchos() {
  stage_watchos_sim_wgpu
  echo "==> [watchOS Simulator] Cross-compiling examples/apple_window/cmd/Watchos (arm64-apple-watchos11.0-simulator)"
  (
    cd "${SCRIPT_DIR}"
    MOON_CC="${SCRIPT_DIR}/_build/wgpu-wksim/bin/cc" \
      OBJC2_TARGET="watchos-sim" \
      WGPU_TARGET="ios-aarch64-simulator" \
      WGPU_NATIVE_DIR="${SCRIPT_DIR}/_build/wgpu-wksim" \
      moon build cmd/Watchos --target native --target-dir _build/watchos-sim --deny-warn
  )
  local bin="${SCRIPT_DIR}/_build/watchos-sim/native/debug/build/opraying/webgpu_apple_window/cmd/Watchos/Watchos.exe"
  if [[ ! -x "${bin}" ]]; then
    echo "error: expected watchOS Simulator executable at ${bin}" >&2
    exit 1
  fi
  if ! otool -l "${bin}" | grep -Eq "platform (9|WATCHOSSIMULATOR)$"; then
    echo "error: ${bin} is not a watchOS Simulator Mach-O binary" >&2
    exit 1
  fi

  local udid
  udid="$(find_or_boot_watchos_sim)"
  echo "    Apple Watch Simulator UDID: ${udid}"

  if [[ "${IOS_HEADLESS_FRAMES}" -gt 0 ]]; then
    echo "==> [watchOS Simulator] Running headless GPU smoke (${IOS_HEADLESS_FRAMES} frames)"
    xcrun simctl spawn "${udid}" "${bin}" --headless-frames "${IOS_HEADLESS_FRAMES}"
    return
  fi

  local bundle_id="dev.opraying.webgpu-showcase-watchos"
  local app_dir="${SCRIPT_DIR}/_build/watchos-app/WebGPUShowcase.app"
  rm -rf "${app_dir}"
  mkdir -p "${app_dir}"
  cp "${bin}" "${app_dir}/WebGPUShowcase"
  chmod +x "${app_dir}/WebGPUShowcase"
  cat > "${app_dir}/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>WebGPUShowcase</string>
  <key>CFBundleIdentifier</key>
  <string>dev.opraying.webgpu-showcase-watchos</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>WebGPU Watch</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.6.0</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>WatchSimulator</string>
  </array>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>DTPlatformName</key>
  <string>watchsimulator</string>
  <key>DTSDKName</key>
  <string>watchsimulator</string>
  <key>MinimumOSVersion</key>
  <string>11.0</string>
  <key>UIDeviceFamily</key>
  <array>
    <integer>4</integer>
  </array>
  <key>WKApplication</key>
  <true/>
  <key>WKWatchOnly</key>
  <true/>
</dict>
</plist>
PLIST
  /usr/bin/codesign --force --sign - "${app_dir}" >/dev/null 2>&1 || true
  echo "==> [watchOS Simulator] Installing & launching ${bundle_id}"
  local sim_app
  sim_app="$(xcode-select -p)/Applications/Simulator.app"
  if [[ -d "${sim_app}" ]]; then
    open -a "${sim_app}" || true
  else
    open -a Simulator >/dev/null 2>&1 || true
  fi
  xcrun simctl terminate "${udid}" "${bundle_id}" >/dev/null 2>&1 || true
  xcrun simctl install "${udid}" "${app_dir}"
  xcrun simctl launch "${udid}" "${bundle_id}"
}

if [[ "${RUN_MACOS}" -eq 1 ]]; then
  build_and_run_macos
fi

if [[ "${RUN_IOS}" -eq 1 ]]; then
  build_and_run_ios
fi

if [[ "${RUN_VISIONOS}" -eq 1 ]]; then
  build_and_run_visionos
fi

if [[ "${RUN_TVOS}" -eq 1 ]]; then
  build_and_run_tvos
fi

if [[ "${RUN_WATCHOS}" -eq 1 ]]; then
  build_and_run_watchos
fi
