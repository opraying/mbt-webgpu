# AGENTS.md — `opraying/webgpu` (`mbt-webgpu`)

Guidelines for automated agents and contributors working in this repository.

## Architecture

- **`WebGPU/`** (`supported_targets = "native+js"`): pure MoonBit, zero FFI, stdlib-only. Never introduce `extern "C"`, `extern "js"`, or target-specific imports here.
- **`WebGPUWgpuFfi/`** (`supported_targets = "native"`): spec-generated `webgpu.h` + `wgpu.h` bindings (`*.gen.mbt`, `glue.gen.c`) plus hand-written synchronous helpers (`sync.mbt`).
- **`WebGPUNative/`** (`supported_targets = "native"`): native `WgpuExecutor` and `WgpuRuntime` over `WebGPUWgpuFfi` (Metal / Vulkan / DX12).
- **`WebGPUBrowser/`** (`supported_targets = "js"`): browser `WebGpuExecutor` over `opraying/js/WebGPU`.
- **`prebuild.mbtx`**: pure-MoonBit prebuild hook that locates `wgpu-native/<target>` headers and static archive and emits `link_configs` strictly for `opraying/webgpu/WebGPUWgpuFfi`.

## Commands

Run from the repository root:

```bash
./scripts/webgpu-build.sh check           # 0-warning check on native + js
./scripts/webgpu-build.sh test            # debug tests on native (real GPU) + js
./scripts/webgpu-build.sh test --release  # release tests on native + js
./scripts/webgpu-build.sh fmt             # format non-generated .mbt files
./scripts/webgpu-build.sh publish-check   # verify tree invariants + .moonignore
./scripts/ci.sh                           # full CI gate
```

## Conventions

- Keep all hand-written `pub fn`s documented with `///` comments.
- Prefer `ArrayView[T]` over `Array[T]` for public function input parameters.
- Never hardcode user-specific absolute paths or consumer-specific internal names.
- Always run `./scripts/ci.sh` before finishing a change.
