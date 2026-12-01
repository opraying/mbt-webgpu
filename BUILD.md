# Building `mbt-webgpu` (`opraying/webgpu`)

## Prerequisites

- MoonBit toolchain (`moon`, `moonfmt`, `moonrun`) on `PATH` (typically `$HOME/.moon/bin`).
- Node.js (for `--target js` tests and `scripts/check-mbt-idioms.mjs`).
- Prebuilt `wgpu-native` static library kit for native builds/tests.

## `wgpu-native` Kit Resolution (`prebuild.mbtx`)

`moon.mod` configures `"--moonbit-unstable-prebuild": "prebuild.mbtx"`. For native builds, `prebuild.mbtx` searches for `<target>/{include/webgpu/{webgpu.h,wgpu.h},lib/libwgpu_native.a}` in order:

1. `$WGPU_NATIVE_DIR/<target>` (or `$WGPU_NATIVE_DIR` directly)
2. `<repo-root>/vendor/wgpu-native/<target>`
3. `<repo-root>/../../mbt-platforms/deps/wgpu-native/<target>`
4. `$HOME/.cache/mbt-webgpu/wgpu-native/<target>`
5. `$HOME/.cache/holt/wgpu-native/holt-wgpu30-589e6ca-extras/<target>`

Supported native targets: `macos-aarch64`, `ios-aarch64`, `ios-aarch64-simulator`, `linux-aarch64`, `linux-x86_64`, `android-aarch64`, `windows-x86_64-msvc`.

## Unified Build CLI

```bash
./scripts/webgpu-build.sh check           # native + js (--deny-warn)
./scripts/webgpu-build.sh test            # debug tests (native + js)
./scripts/webgpu-build.sh test --release  # release tests (native + js)
./scripts/webgpu-build.sh pack --check    # build & verify consumer SDK tarball
./scripts/test-sdk-consumer.sh            # standalone consumer app (native + js)
./scripts/ci.sh                           # full CI verification
```
