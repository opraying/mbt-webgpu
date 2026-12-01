#!/usr/bin/env bash
# Unpack a packed SDK tarball into a temporary workspace and verify a standalone
# consumer app via moon.work on both --target native (real GPU) and --target js.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

export PATH="${PATH}:${HOME}/.moon/bin"
ROOT="$(pwd)"
if [[ -z "${MOON_HOME:-}" && -d "${ROOT}/../../mbt-platforms/local-registry/moon-home" ]]; then
  export MOON_HOME="$(cd "${ROOT}/../../mbt-platforms/local-registry/moon-home" && pwd)"
fi
unset MOON_REGISTRY_API MOONCAKES_REGISTRY

if [[ -z "${WGPU_NATIVE_DIR:-}" && -d "${ROOT}/vendor/wgpu-native" ]]; then
  export WGPU_NATIVE_DIR="$(cd "${ROOT}/vendor/wgpu-native" && pwd -P)"
fi

VERSION="$(sed -n 's/^version *= *"\([^"]*\)".*/\1/p' moon.mod | head -1)"
if [[ -z "${VERSION}" ]]; then
  echo "error: could not parse version from moon.mod" >&2
  exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/mbt-webgpu-sdk-consumer.XXXXXX")"
trap 'rm -rf "${WORK}"' EXIT

mkdir -p _release
TARBALL="${ROOT}/_release/webgpu-${VERSION}.tar.gz"
if [[ "${WEBGPU_SDK_REUSE:-0}" != 1 || ! -f "${TARBALL}" ]]; then
  echo "==> packing SDK (${VERSION})"
  ./scripts/pack-sdk.sh
fi

SDK="webgpu-${VERSION}"
tar -xzf "${TARBALL}" -C "${WORK}"

for excluded in examples bench tests scripts vendor node_modules flake.nix flake.lock .zed .envrc .mooncakes; do
  if [[ -e "${WORK}/${SDK}/${excluded}" ]]; then
    echo "error: packed SDK contains excluded path '${excluded}'" >&2
    exit 1
  fi
done

DEMO="${WORK}/hello-consumer"
mkdir -p "${DEMO}"

cat > "${WORK}/moon.work" <<EOF
members = [
  "${SDK}",
  "hello-consumer",
]
EOF

cat > "${DEMO}/moon.mod" <<EOF
name = "demo/hello_consumer"
version = "0.1.0"
import {
  "opraying/webgpu@${VERSION}",
}
preferred_target = "native"
supported_targets = "native+js"
EOF

cat > "${DEMO}/moon.pkg" <<'EOF'
import {
  "opraying/webgpu/WebGPU",
}

pkgtype(kind: "executable")

supported_targets = "native+js"
EOF

cat > "${DEMO}/main.mbt" <<'EOF'
///|
fn main {
  let fake = @WebGPU.FakeExecutor::new()
  let ctx = @WebGPU.GpuContext::new(fake)
  let device = ctx.device()
  let buf = device.create_buffer(
    size=8UL,
    usage=@WebGPU.BUFFER_USAGE_STORAGE |
      @WebGPU.BUFFER_USAGE_COPY_SRC |
      @WebGPU.BUFFER_USAGE_COPY_DST,
  ) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  buf.write(b"\x07\x00\x00\x00\x00\x00\x00\x00") catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let bytes = buf.read() catch { @WebGPU.GpuError(msg) => abort(msg) }
  println(
    "mbt-webgpu sdk consumer: ok (" +
    @WebGPU.version() +
    ", " +
    bytes[0].to_int().to_string() +
    ")",
  )
}
EOF

EXPECTED="mbt-webgpu sdk consumer: ok (${VERSION}, 7)"

echo "==> native consumer check + run"
NATIVE_OUT="$(cd "${DEMO}" && moon check . --target native --deny-warn >/dev/null && moon run . --target native)"
if [[ "${NATIVE_OUT}" != "${EXPECTED}" ]]; then
  echo "error: native output mismatch: ${NATIVE_OUT}" >&2
  exit 1
fi

echo "==> js consumer check + run"
JS_OUT="$(cd "${DEMO}" && moon check . --target js --deny-warn >/dev/null && moon run . --target js)"
if [[ "${JS_OUT}" != "${EXPECTED}" ]]; then
  echo "error: js output mismatch: ${JS_OUT}" >&2
  exit 1
fi

echo "mbt-webgpu sdk consumer: ok (native + js)"
