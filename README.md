# mbt-webgpu (`opraying/webgpu`)

Cross-target WebGPU stack for MoonBit (`supported_targets = "native+js"`, `preferred_target = "native"`):

- **`WebGPU`** (`native+js`, zero FFI): backend-independent WebGPU IR, enums, descriptors, handle tables, WGSL parser helpers, state machine, binary `HGP1` frame batch protocol, `GpuExecutor` & `GpuSurfaceHost` traits, `FakeExecutor`, and ergonomic W3C-style typed high-level API (`GpuContext`, `GpuDevice`, `GpuBuffer`, `GpuTexture`, `GpuRenderPass`, `GpuComputePass`, etc.).
- **`WebGPUWgpuFfi`** (`native`): spec-generated C FFI bindings over `webgpu.h` + `wgpu.h` (`wgpu-native` static archive) plus synchronous polling helpers (`request_adapter_sync`, `request_device_sync`, `map_read_sync`, `create_shader_module_wgsl`).
- **`WebGPUNative`** (`native`): `WgpuExecutor` and `WgpuRuntime` implementing `@WebGPU.GpuExecutor` over Metal, Vulkan, and Direct3D 12 via `wgpu-native`.
- **`WebGPUBrowser`** (`js`): `WebGpuExecutor` implementing `@WebGPU.GpuExecutor` over browser `navigator.gpu` via `opraying/js/WebGPU`.

## Quick Start

```moonbit
// Works identically on WgpuExecutor (native Metal/Vulkan/DX12),
// WebGpuExecutor (browser navigator.gpu), or FakeExecutor (headless tests).
let ctx = @WebGPU.GpuContext::new(executor)
let device = ctx.device()

let buf = device.create_buffer(
  size=16UL,
  usage=@WebGPU.BUFFER_USAGE_STORAGE |
    @WebGPU.BUFFER_USAGE_COPY_SRC |
    @WebGPU.BUFFER_USAGE_COPY_DST,
)
buf.write(data)
```

## Build & Test

```bash
./scripts/webgpu-build.sh check
./scripts/webgpu-build.sh test
./scripts/webgpu-build.sh test --release
./scripts/ci.sh

# Real-GPU multi-platform E2E (16 W3C conformance suites, native + JS):
./scripts/test-platform-e2e.sh --macos
./scripts/test-platform-e2e.sh --ios-sim
./scripts/test-platform-e2e.sh --linux-docker
./scripts/test-platform-e2e.sh --android
WEBGPU_WIN_SSH=user@windows-host ./scripts/test-platform-e2e.sh --windows
```

See [BUILD.md](BUILD.md) for `wgpu-native` kit resolution (`WGPU_NATIVE_DIR`, `vendor/wgpu-native/<target>`, and prebuild hook details).

## License

Apache-2.0 — see [LICENSE](LICENSE).
