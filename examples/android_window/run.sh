#!/usr/bin/env bash
# Build, pack, install, and launch the standalone Android Emulator windowed
# WebGPU showcase APK (opraying/webgpu + opraying/jni, arm64-v8a Vulkan).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
GITHUB_ROOT="$(cd "${REPO_ROOT}/.." && pwd)"
WS_ROOT="$(cd "${GITHUB_ROOT}/.." && pwd)"
JNI_ROOT="${GITHUB_ROOT}/mbt-jni"

export PATH="${PATH}:${HOME}/.moon/bin:/opt/homebrew/bin"
if [[ -z "${MOON_HOME:-}" && -d "${WS_ROOT}/mbt-platforms/local-registry/moon-home" ]]; then
  export MOON_HOME="${WS_ROOT}/mbt-platforms/local-registry/moon-home"
fi
unset MOON_REGISTRY_API MOONCAKES_REGISTRY

usage() {
  cat <<'EOF'
Usage: ./examples/android_window/run.sh [OPTIONS]

Build and launch the standalone pure-MoonBit Android WebGPU showcase APK
(SurfaceView + ANativeWindow + WgpuRuntime Vulkan :direct + live HUD).

Options:
  --build-only        Build arm64-v8a .so and pack signed APK only
  --run               Build APK, boot Android Emulator if needed, install & launch
  --cold-boot         Pass -no-snapshot-load when booting the emulator
  --avd NAME          AVD name to boot when no device is online (default: LabPlay35)
  -h, --help          Show this help and exit 0
EOF
}

MODE="run"
AVD_NAME="${ANDROID_AVD:-LabPlay35}"
COLD_BOOT=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-only) MODE="build" ;;
    --run|--emulator) MODE="run" ;;
    --cold-boot) COLD_BOOT=1 ;;
    --avd)
      AVD_NAME="${2:?missing value for --avd}"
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

mkdir -p "${SCRIPT_DIR}/_build"

# Resolve Android SDK & JDK cleanly without hardcoded user paths.
ANDROID_HOME="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
export ANDROID_HOME
export ANDROID_SDK_ROOT="${ANDROID_HOME}"
export ANDROID_AVD_HOME="${ANDROID_AVD_HOME:-${HOME}/.config/.android/avd}"
export PATH="${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${ANDROID_HOME}/emulator:${PATH}"

if [[ -z "${JAVA_HOME:-}" ]]; then
  for cand in \
    /opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home \
    /opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home \
    /usr/lib/jvm/java-17-openjdk; do
    if [[ -x "${cand}/bin/javac" ]]; then
      JAVA_HOME="${cand}"
      break
    fi
  done
fi
if [[ -z "${JAVA_HOME:-}" || ! -x "${JAVA_HOME}/bin/javac" ]]; then
  echo "error: JDK not found (set JAVA_HOME)" >&2
  exit 1
fi
export JAVA_HOME
export PATH="${JAVA_HOME}/bin:${PATH}"

if [[ -z "${JNI_ANDROID_ENV:-}" || ! -f "${JNI_ANDROID_ENV}" ]]; then
  cat > "${SCRIPT_DIR}/_build/android-env.sh" <<EOF
export ANDROID_HOME="${ANDROID_HOME}"
export ANDROID_SDK_ROOT="${ANDROID_HOME}"
export ANDROID_AVD_HOME="${ANDROID_AVD_HOME}"
export JAVA_HOME="${JAVA_HOME}"
export PATH="${JAVA_HOME}/bin:${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${ANDROID_HOME}/emulator:\${PATH}"
EOF
  export JNI_ANDROID_ENV="${SCRIPT_DIR}/_build/android-env.sh"
fi

# Resolve prebuilt wgpu-native android-aarch64 archive.
WGPU_ANDROID_LIB=""
for cand in \
  "${WGPU_NATIVE_DIR:-}/android-aarch64/lib/libwgpu_native.a" \
  "${WGPU_NATIVE_DIR:-}/lib/libwgpu_native.a" \
  "${REPO_ROOT}/vendor/wgpu-native/android-aarch64/lib/libwgpu_native.a" \
  "${WS_ROOT}/mbt-platforms/deps/wgpu-native/android-aarch64/lib/libwgpu_native.a"; do
  if [[ -f "${cand}" ]]; then
    WGPU_ANDROID_LIB="${cand}"
    break
  fi
done
if [[ -z "${WGPU_ANDROID_LIB}" ]]; then
  echo "error: could not locate android-aarch64/lib/libwgpu_native.a" >&2
  exit 1
fi

export ANDROID_ABI="arm64-v8a"
export ANDROID_MIN_API="${ANDROID_MIN_API:-33}"
export JNI_TARGET="android"
export WGPU_TARGET="android-aarch64"

echo "==> [Android] Building examples/android_window (arm64-v8a, API ${ANDROID_MIN_API})"
(
  cd "${SCRIPT_DIR}"
  MOON_CC="${JNI_ROOT}/scripts/android-cc/cc" \
    MOON_AR="${JNI_ROOT}/scripts/android-cc/ar" \
    JNI_OPT=1 \
    moon build . --target native --release --target-dir _build/android-arm64 --deny-warn
)

ARCHIVE="$(find "${SCRIPT_DIR}/_build/android-arm64" -name 'webgpu_android_window.a' | head -n 1)"
if [[ -z "${ARCHIVE}" || ! -f "${ARCHIVE}" ]]; then
  echo "error: expected static archive webgpu_android_window.a under _build/android-arm64" >&2
  exit 1
fi

SO_OUT="${SCRIPT_DIR}/_build/libmbt_webgpu_showcase.so"
echo "==> [Android] Linking ${SO_OUT}"
JNI_OPT=1 "${JNI_ROOT}/scripts/android-cc/cc" -shared -o "${SO_OUT}" \
  -Wl,--whole-archive "${ARCHIVE}" -Wl,--no-whole-archive \
  "${WGPU_ANDROID_LIB}" \
  -Wl,--wrap=moonbit_panic -Wl,--export-dynamic \
  -landroid -llog -lm -ldl

APK_OUT="${SCRIPT_DIR}/_build/webgpu-showcase.apk"
echo "==> [Android] Packing & signing ${APK_OUT}"
"${JNI_ROOT}/scripts/pack-apk.sh" \
  "${SCRIPT_DIR}/AndroidManifest.xml" \
  "${SO_OUT}" \
  "libmbt_webgpu_showcase.so" \
  "${APK_OUT}"

echo "    APK ready: ${APK_OUT} ($(wc -c < "${APK_OUT}" | tr -d ' ') bytes)"

if [[ "${MODE}" == "build" ]]; then
  exit 0
fi

find_online_device() {
  adb devices | awk 'NR>1 && $2=="device" {print $1; exit}'
}

SERIAL="$(find_online_device || true)"
if [[ -z "${SERIAL}" ]]; then
  echo "==> [Android Emulator] Booting AVD '${AVD_NAME}' with hardware GPU (-gpu host -feature GuestAngle)"
  # GuestAngle enables guestVulkanOnly + VulkanNativeSwapchain (MoltenVK/Metal);
  # Emulator 37.x skips Vulkan snapshots (UNSUPPORTED_VK_APP), and cold boot takes ~11s.
  EMU_ARGS=(-avd "${AVD_NAME}" -gpu host -feature GuestAngle -no-snapshot -no-boot-anim -no-audio -netdelay none -netspeed full)
  nohup "${ANDROID_HOME}/emulator/emulator" "${EMU_ARGS[@]}" \
    >"${SCRIPT_DIR}/_build/emulator.log" 2>&1 </dev/null &
  echo "    Waiting for emulator to boot..."
  adb wait-for-device
  for _i in $(seq 1 90); do
    if [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; then
      break
    fi
    sleep 1
  done
  SERIAL="$(find_online_device || true)"
fi

if [[ -z "${SERIAL}" ]]; then
  echo "error: no online Android device/emulator found" >&2
  exit 1
fi

echo "==> [Android] Installing & launching on ${SERIAL}"
adb -s "${SERIAL}" install -r "${APK_OUT}"
adb -s "${SERIAL}" shell am force-stop dev.opraying.webgpu.showcase >/dev/null 2>&1 || true
adb -s "${SERIAL}" shell am start -n dev.opraying.webgpu.showcase/mbt.runtime.MbtActivity
echo "==> [Android] Launched dev.opraying.webgpu.showcase on ${SERIAL}"
