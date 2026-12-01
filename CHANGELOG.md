# Changelog

## 0.1.0

- Initial standalone release of `opraying/webgpu` (`native + js`).
- `WebGPU`: backend-independent WebGPU IR, state machine, HGP1 binary frame batch protocol, `GpuSurfaceHost` / `GpuSurfaceSource`, `FakeExecutor`, and W3C-style typed high-level API (`GpuContext`, `GpuDevice`, `GpuBuffer`, `GpuTexture`, `GpuRenderPass`, `GpuComputePass`).
- `WebGPUWgpuFfi`: spec-generated `webgpu.h` + `wgpu.h` C FFI bindings over `wgpu-native` with synchronous polling helpers.
- `WebGPUNative`: `WgpuExecutor` and `WgpuRuntime` over Metal / Vulkan / Direct3D 12 with real GPU compute and render readback tests.
- `WebGPUBrowser`: `WebGpuExecutor` over browser `navigator.gpu` (`opraying/js/WebGPU`).
- Cross-OS `prebuild.mbtx` hook and full SDK packaging / consumer verification suite.
