# opraying/webgpu

Cross-target W3C WebGPU API and multi-backend runtime for MoonBit (`native` and `js`). The typed object model (`GpuContext`, `GpuDevice`, `GpuBuffer`, `GpuTexture`, `GpuRenderPipeline`, `GpuComputePipeline`, `GpuCommandEncoder`) is identical across headless fake devices, native `wgpu-native` (Metal, Vulkan, D3D12), and browser `navigator.gpu`.

## Supported Targets & Environment

- **Targets**: `native+js` (`WebGPU` runs everywhere with zero FFI; `WebGPUWgpuFfi` and `WebGPUNative` target `native`; `WebGPUBrowser` targets `js`).
- **Native kit & target selection**: Native builds linking `WebGPUWgpuFfi` resolve `wgpu-native` (`include/` and `lib/`) via `WGPU_NATIVE_DIR`, `vendor/wgpu-native/<target>`, or `~/.cache/mbt-webgpu/wgpu-native/<target>`. Set `MBT_TARGET` or `WGPU_TARGET` (`macos-aarch64`, `ios-aarch64`, `ios-aarch64-simulator`, `linux-aarch64`, `linux-x86_64`, `android-aarch64`, `windows-x86_64-msvc`, `js`).

## Packages

- `WebGPU` (`native+js`, zero FFI) — Backend-independent W3C WebGPU typed API, command/descriptor IR, HGP1 frame batch protocol (`FrameBatch`, `CommandReader`, `ByteWriter`), `GpuExecutor` & `GpuSurfaceHost` traits, `GpuError` & `FrameBatchError`, and `FakeExecutor` for GPU-free headless tests.
- `WebGPUWgpuFfi` (`native`) — Spec-generated C FFI bindings over `wgpu-native` (`webgpu.h` + `wgpu.h`: `Adapter`, `Device`, `Buffer`, `Queue`, `Surface`, `create_instance`, `drain_callbacks`).
- `WebGPUNative` (`native`) — Native `WgpuExecutor` (implements `@WebGPU.GpuExecutor`) and `WgpuRuntime` (`new`, `headless`, `context`, `dispatch`, `end_frame`, `destroy`) backed by Metal, Vulkan, or D3D12.
- `WebGPUBrowser` (`js`) — Browser `WebGpuExecutor` (implements `@WebGPU.GpuExecutor`) over `navigator.gpu` (`WebGpuExecutor::new`, `request_default_async`, `is_webgpu_available`, `register_surface_context`, `destroy`).

## Usage

Add `opraying/webgpu` to `moon.mod`:

```json
{
  "deps": {
    "opraying/webgpu": "0.6.7"
  }
}
```

Create a buffer, write bytes, and read back using `FakeExecutor` (or swap in `@WebGPUNative.WgpuExecutor` / `@WebGPUBrowser.WebGpuExecutor`):

```moonbit
fn main {
  let fake = @WebGPU.FakeExecutor::new()
  let ctx = @WebGPU.GpuContext::new(fake)
  let device = ctx.device()
  let buf = device.create_buffer(
    size=8UL,
    usage=@WebGPU.BUFFER_USAGE_STORAGE |
      @WebGPU.BUFFER_USAGE_COPY_SRC |
      @WebGPU.BUFFER_USAGE_COPY_DST,
    label="hello-buf",
  ) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  buf.write(b"\x2a\x00\x00\x00\x00\x00\x00\x00") catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let bytes = buf.read() catch { @WebGPU.GpuError(msg) => abort(msg) }
  println(bytes[0].to_int())
}
```

## Runtime & Platform Notes

- **Target Isolation**: Shared `native+js` packages should depend only on `opraying/webgpu/WebGPU` (the `GpuExecutor` trait abstracts the backend). Keep `WebGPUNative`/`WebGPUWgpuFfi` in `"native"` target files and `WebGPUBrowser` in `"js"` target files.
- **No-GPU Testing vs. Native Linking**: Headless code using `FakeExecutor` and browser code using `WebGPUBrowser` do not require `wgpu-native`. Only binaries linking `WebGPUWgpuFfi` / `WebGPUNative` require `wgpu-native` via `WGPU_NATIVE_DIR` or `~/.cache/mbt-webgpu/wgpu-native/<target>`.
- **Error Handling & Cleanup**: Validation and device errors raise `@WebGPU.GpuError` (or surface via `begin_error_scope` / `end_error_scope`). Call `destroy()` on `WgpuExecutor`, `WgpuRuntime`, or `WebGpuExecutor` on teardown.

## Changelog & License

See [CHANGELOG.md](CHANGELOG.md) for release notes and [LICENSE](LICENSE) for license details (Apache-2.0).
