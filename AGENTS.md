# webgpu (`mbt-webgpu`)

Unified W3C WebGPU API & multi-backend runtime for MoonBit (`opraying/webgpu`, `0.4.0`): `WebGPU` (`native+js`, zero FFI), `WebGPUWgpuFfi` + `WebGPUNative` (`native` over `wgpu-native`), and `WebGPUBrowser` (`js` over `opraying/js/WebGPU`).

## Layout

| Path | Role |
| --- | --- |
| `WebGPU/` | Zero-FFI `native+js` W3C WebGPU typed API (`GpuContext`, `GpuDevice`, `GpuBuffer`, `GpuTexture`, `GpuRenderPipeline`, `GpuComputePipeline`, `GpuCommandEncoder`), spec IR, HGP1 frame batch protocol, `GpuSurfaceSource`/`GpuSurfaceHost`, `GpuExecutor` trait, and `FakeExecutor`. |
| `WebGPUWgpuFfi/` | Spec-generated `webgpu.h` + `wgpu.h` C FFI bindings over `wgpu-native` with vendored `include/webgpu/{webgpu.h,wgpu.h}` (`supported_targets = "native"`). |
| `WebGPUNative/` | `WgpuExecutor` and `WgpuRuntime` mapping neutral `GpuSurfaceSource` to Metal / Vulkan / D3D12 / Readback (`supported_targets = "native"`). |
| `WebGPUBrowser/` | `WebGpuExecutor` over browser `navigator.gpu` (`opraying/js@0.2.0`, `supported_targets = "js"`). |
| `examples/` | Runnable sample applications (`examples/hello`). |
| `tests/` | Isolated multi-platform real-GPU E2E suites (`conformance`, `js_e2e_client`, `apple_e2e`, `linux_e2e`, `win32_e2e`, `android_e2e`) excluded from published SDK archives. |
| `scripts/` | `webgpu-build.sh`, `ci.sh`, `check-tree.sh`, `check-fmt.sh`, `pack-sdk.sh`, `test-sdk-consumer.sh`, `test-platform-e2e.sh`, `api-snapshot.sh`, `check-mbt-idioms.mjs`. |

## Invariants

- **Strict target isolation**: `WebGPU` is zero-FFI `native+js`; `WebGPUWgpuFfi` + `WebGPUNative` are `native`; `WebGPUBrowser` is `js`.
- **Consumer neutrality**: Zero consumer-specific internal names or machine-local paths in source files or docs.
- **No generated TypeScript or JavaScript in git**: `check-tree.sh` rejects any `.ts`/`.js`/`.mts`/`.cjs` files outside `scripts/`.
- **Single-process checking**: `./scripts/webgpu-build.sh check` runs ONE `moon check --deny-warn` per target (`native`, `js`), never per-package loops.
- **No machine-local paths**: Resolve tools via `PATH`, `MOON_HOME`, `WGPU_NATIVE_DIR`, and `API_BASELINE_DIR`.

## Forced Recipes

| # | Situation | Command (from repo root) | Forbidden substitutes |
| --- | --- | --- | --- |
| R1 | Regenerate / stamp one package | `./scripts/webgpu-build.sh generate <Pkg> --with-deps` then `check` | per-pkg loops; `ci.sh` |
| R2 | Regenerate / stamp all packages | `./scripts/webgpu-build.sh generate` then `check` | manual `_build` deletes |
| R3 | Whole-module 0-warning check (`native` + `js`) | `./scripts/webgpu-build.sh check` | `for p in ...; moon check` |
| R4 | Package unit tests (debug and release) | `./scripts/webgpu-build.sh test` / `test --release` | skipping either target |
| R5 | Tree, formatting, and packaging checks | `./scripts/check-tree.sh`, `./scripts/webgpu-build.sh fmt-check`, `./scripts/webgpu-build.sh publish-check` | skipping `--check` |
| R6 | Full CI gate (**once** at end) | `./scripts/ci.sh` | running `ci.sh` per save |
| R7 | Consumer SDK tarball & standalone smoke | `./scripts/webgpu-build.sh pack --check` and `./scripts/test-sdk-consumer.sh` | packing without `--check` |
| R14 | Force generate hook | `./scripts/webgpu-build.sh generate --force` | `rm -rf _build` |
| R15 | Targeted generate hook | `./scripts/webgpu-build.sh generate <Pkg>` | ad-hoc scripts |

## Emitter and Performance Guardrails

- **Write-if-changed**: `prebuild.mbtx` only rewrites staged headers when bytes differ, and `moon info` / `moonfmt` remain idempotent so warm `moon check` stays incremental.
- **Regression check**: After modifying build or packaging scripts, run `../../mbt-platforms/verify-script-ux.sh` and `../../mbt-platforms/bench-platforms.py --help`.
