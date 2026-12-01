# Build, Test & Packaging Guide (`opraying/webgpu`)

How to check, test, run examples, and package consumer SDKs for `opraying/webgpu` (`native + js`).
Invariants live in [`AGENTS.md`](AGENTS.md).

## 1. Prerequisites

- MoonBit toolchain (`moon` / `moonc` v0.10.22+).
- Prebuilt `wgpu-native` static kit resolved via `WGPU_NATIVE_DIR`, `vendor/wgpu-native/<target>`, or `mbt-platforms/deps/wgpu-native/<target>`.

## 2. Unified CLI and Forced Recipes

| Command | Role |
| --- | --- |
| `./scripts/webgpu-build.sh generate [Pkg ...] [--with-deps] [-j N] [--force] [--check]` | Generate/stamp hook. |
| `./scripts/webgpu-build.sh check [Pkg ...]` | Run ONE `moon check --deny-warn --target native` and ONE `moon check --deny-warn --target js`. |
| `./scripts/webgpu-build.sh test [args...]` | Run `moon test` on both `native` (real Metal/Vulkan/DX12 GPU) and `js`. |
| `./scripts/webgpu-build.sh build <path>` / `run <path>` | `moon build` / `moon run` (`MOON_TARGET=native\|js`). |
| `./scripts/webgpu-build.sh pack [--generate] [--check]` | Stage consumer tarball `_release/webgpu-<version>.tar.gz`. |
| `./scripts/webgpu-build.sh publish-check` | Tree invariants, 0-warning dual-target check, and `.moonignore` archive check. |
| `./scripts/webgpu-build.sh fmt` / `fmt-check` | Format / check MoonBit sources via `moonfmt`. |
| `./scripts/test-platform-e2e.sh [--macos\|--ios-sim\|--linux-docker\|--windows\|--android\|--all]` | Run the shared 16-suite real-GPU W3C WebGPU conformance suite across real native GPU drivers and browser/WebView JS engines. |

| # | Situation | Command |
| --- | --- | --- |
| **R1** | Stamp one package | `./scripts/webgpu-build.sh generate <Pkg> --with-deps` then `check` |
| **R2** | Stamp all packages | `./scripts/webgpu-build.sh generate` then `check` |
| **R3** | 0-warning dual-target check | `./scripts/webgpu-build.sh check` |
| **R4** | Runtime tests | `./scripts/webgpu-build.sh test` or `test --release` |
| **R5** | Tree, fmt, publish check | `./scripts/check-tree.sh` and `./scripts/webgpu-build.sh publish-check` |
| **R6** | Full CI gate, once | `./scripts/ci.sh` |
| **R7** | Consumer tarball & workspace smoke | `./scripts/webgpu-build.sh pack --check` and `./scripts/test-sdk-consumer.sh` |
| **R14** | Force generate hook | `./scripts/webgpu-build.sh generate --force` |
| **R15** | Targeted generate hook | `./scripts/webgpu-build.sh generate <Pkg>` |
