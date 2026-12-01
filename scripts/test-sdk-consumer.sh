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

DEMO_NATIVE="${WORK}/hello-consumer-native"
DEMO_JS="${WORK}/hello-consumer-js"
mkdir -p "${DEMO_NATIVE}" "${DEMO_JS}"

cat > "${WORK}/moon.work" <<EOF
members = [
  "${SDK}",
  "hello-consumer-native",
  "hello-consumer-js",
]
EOF

cat > "${DEMO_NATIVE}/moon.mod" <<EOF
name = "demo/hello_consumer_native"
version = "0.1.0"
import {
  "opraying/webgpu@${VERSION}",
}
preferred_target = "native"
supported_targets = "native"
EOF

cat > "${DEMO_NATIVE}/moon.pkg" <<'EOF'
import {
  "opraying/webgpu/WebGPU",
  "opraying/webgpu/WebGPUNative",
}

pkgtype(kind: "executable")

supported_targets = "native"
EOF

cat > "${DEMO_NATIVE}/main.mbt" <<'EOF'
///|
fn main {
  let exec = @WebGPUNative.WgpuExecutor::new() catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  defer exec.destroy()
  let ctx = @WebGPU.GpuContext::new(exec)
  let device = ctx.device()
  let buf = device.create_buffer(
    size=16UL,
    usage=@WebGPU.BUFFER_USAGE_STORAGE |
      @WebGPU.BUFFER_USAGE_COPY_SRC |
      @WebGPU.BUFFER_USAGE_COPY_DST,
  ) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  buf.write(b"\x07\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00") catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let shader = device.create_shader_module(
    "@group(0) @binding(0) var<storage, read_write> d: array<u32, 4>; @compute @workgroup_size(1) fn main() { d[0] = d[0] * 6u; }",
  ) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let pipe = device.create_compute_pipeline(shader, entry_point="main") catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let bgl = pipe.get_bind_group_layout(0U) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let bg = device.create_bind_group(bgl, [
    { binding: 0U, resource: buf.as_binding(), },
  ]) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let enc = device.create_command_encoder() catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let cp = enc.begin_compute_pass() catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  cp.set_pipeline(pipe) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  cp.set_bind_group(0U, bg) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  cp.dispatch_workgroups(1U) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  cp.end() catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let cb = enc.finish() catch { @WebGPU.GpuError(msg) => abort(msg) }
  ignore(device.submit([cb]))
  let bytes = buf.read() catch { @WebGPU.GpuError(msg) => abort(msg) }
  if bytes[0].to_int() != 42 {
    abort("expected GPU compute result 42, got " + bytes[0].to_int().to_string())
  }
  buf.destroy()
  println(
    "mbt-webgpu sdk consumer native: ok (" +
    @WebGPU.version() +
    ", " +
    ctx.facts().backend +
    ", 42)",
  )
}
EOF

cat > "${DEMO_JS}/moon.mod" <<EOF
name = "demo/hello_consumer_js"
version = "0.1.0"
import {
  "opraying/webgpu@${VERSION}",
}
preferred_target = "js"
supported_targets = "js"
EOF

cat > "${DEMO_JS}/moon.pkg" <<'EOF'
import {
  "opraying/webgpu/WebGPU",
  "opraying/webgpu/WebGPUBrowser",
}

pkgtype(kind: "executable")

supported_targets = "js"
EOF

cat > "${DEMO_JS}/main.mbt" <<'EOF'
///|
fn main {
  let avail = @WebGPUBrowser.WebGpuExecutor::is_webgpu_available()
  println(
    "mbt-webgpu sdk consumer js: ok (" +
    @WebGPU.version() +
    ", webgpu=" +
    avail.to_string() +
    ")",
  )
}
EOF

echo "==> native consumer check + real GPU run"
NATIVE_OUT="$(cd "${DEMO_NATIVE}" && moon check . --target native --deny-warn >/dev/null && moon run . --target native)"
case "${NATIVE_OUT}" in
  "mbt-webgpu sdk consumer native: ok (${VERSION}, "*", 42)") ;;
  *)
    echo "error: native output mismatch: ${NATIVE_OUT}" >&2
    exit 1
    ;;
esac
echo "    ${NATIVE_OUT}"

echo "==> js consumer check + run"
JS_OUT="$(cd "${DEMO_JS}" && moon check . --target js --deny-warn >/dev/null && moon run . --target js)"
case "${JS_OUT}" in
  "mbt-webgpu sdk consumer js: ok (${VERSION}, webgpu="*) ;;
  *)
    echo "error: js output mismatch: ${JS_OUT}" >&2
    exit 1
    ;;
esac
echo "    ${JS_OUT}"

echo "mbt-webgpu sdk consumer: ok (native real GPU + js)"
