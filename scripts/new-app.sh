#!/usr/bin/env bash
# Scaffold a minimal standalone MoonBit app importing opraying/webgpu.
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <target-dir> [module-name]" >&2
  exit 2
fi

DEST="$1"
MOD="${2:-demo/webgpu_app}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="$(sed -n 's/^version *= *"\([^"]*\)".*/\1/p' "${SCRIPT_DIR}/../moon.mod" | head -1)"
VERSION="${VERSION:-0.2.0}"

mkdir -p "${DEST}"
cat > "${DEST}/moon.mod" <<EOF
name = "${MOD}"
version = "0.1.0"
preferred_target = "native"
supported_targets = "native+js"

import {
  "opraying/webgpu@${VERSION}",
}
EOF

cat > "${DEST}/moon.pkg" <<'EOF'
import {
  "opraying/webgpu/WebGPU",
}

pkgtype(kind: "executable")

supported_targets = "native+js"
EOF

cat > "${DEST}/main.mbt" <<'EOF'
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
    label="starter-buf",
  ) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  buf.write(b"\x2a\x00\x00\x00\x00\x00\x00\x00") catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let bytes = buf.read() catch { @WebGPU.GpuError(msg) => abort(msg) }
  println(
    "webgpu starter ok: version=" +
    @WebGPU.version() +
    " val=" +
    bytes[0].to_int().to_string(),
  )
}
EOF

echo "scaffolded ${MOD} in ${DEST} (opraying/webgpu@${VERSION})"
