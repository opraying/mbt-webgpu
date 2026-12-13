# opraying/webgpu — Consumer Guide

## Architecture

`opraying/webgpu` separates the zero-FFI typed W3C WebGPU frontend (`WebGPU`) from backend executors via `@WebGPU.GpuExecutor` and `@WebGPU.GpuSurfaceHost`. Shared application/rendering code targets `WebGPU` (`native+js`), tests run against `FakeExecutor`, native targets execute via `WgpuExecutor` / `WgpuRuntime` (`WebGPUNative` over `WebGPUWgpuFfi` and `wgpu-native`), and browser targets execute via `WebGpuExecutor` (`WebGPUBrowser` over `navigator.gpu`).

## Packages

- `WebGPU` (`native+js`): `GpuContext`, `GpuDevice`, `GpuBuffer`, `GpuTexture`, `GpuCommandEncoder`, `FakeExecutor`, `GpuExecutor`, `GpuSurfaceHost`, `FrameBatch`, `GpuError`
- `WebGPUWgpuFfi` (`native`): `wgpu-native` C FFI (`Adapter`, `Device`, `Surface`, `create_instance`, `drain_callbacks`)
- `WebGPUNative` (`native`): `WgpuExecutor`, `WgpuRuntime`
- `WebGPUBrowser` (`js`): `WebGpuExecutor`

## Common Usage Patterns

```moonbit
fn create_storage_buf(ctx : @WebGPU.GpuContext) -> @WebGPU.GpuBuffer raise @WebGPU.GpuError {
  let device = ctx.device()
  let buf = device.create_buffer(
    size=16UL,
    usage=@WebGPU.BUFFER_USAGE_STORAGE | @WebGPU.BUFFER_USAGE_COPY_DST | @WebGPU.BUFFER_USAGE_COPY_SRC,
    label="uniforms",
  )
  buf.write(b"\x01\x00\x00\x00")
  buf
}
```

- Native headless/windowed setup: `@WebGPUNative.WgpuRuntime::headless()` or `@WebGPUNative.WgpuRuntime::new(host)` then `.context()`.
- Browser setup: check `@WebGPUBrowser.WebGpuExecutor::is_webgpu_available()`, acquire via `WebGpuExecutor::request_default_async(...)`, and pass to `@WebGPU.GpuContext::new(exec)`.

## Consumer Invariants & Pitfalls

- **Strict target split**: Never import `WebGPUNative` or `WebGPUWgpuFfi` in `js` packages, and never import `WebGPUBrowser` in `native` packages. Keep shared code on `@WebGPU`.
- **Native kit path**: Linking `WebGPUWgpuFfi` requires a `wgpu-native` kit (`WGPU_NATIVE_DIR` or `~/.cache/mbt-webgpu/wgpu-native/<target>`). Set `MBT_TARGET` or `WGPU_TARGET` when cross-targeting.
- **Explicit executor teardown**: Call `destroy()` on `WgpuExecutor`, `WgpuRuntime`, or `WebGpuExecutor` before exit to release native/browser GPU resources cleanly.
- **Callback draining on raw FFI**: Direct users of `WebGPUWgpuFfi` must pump `@WebGPUWgpuFfi.drain_callbacks()` after async adapter/device/map operations.
