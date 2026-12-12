# Changelog

## [0.6.7] - 2026-12-12

_Changes since `ee75a60a00ed3909ac84f5f3068dd90001974e74`_

### Bug Fixes

- fix(package): ship only packages and standard docs (#4) (`fa383ea`)

## [0.6.6] - 2026-12-12

_Milestone m0: unpublished._

## 0.6.6

- **WinUI 3 `SwapChainPanel` surfaces (`WebGPU`, `WebGPUNative`)**: new `GpuSurfaceSource::WindowsSwapChainPanel(UInt64)` (an `ISwapChainPanelNative*`) maps to wgpu-native's `WGPUSurfaceSourceSwapChainPanel` chain, so a `GpuSurfaceHost` can present WebGPU (DX12) frames straight into a XAML `SwapChainPanel`.
- `version()` returns the module version again (it still said 0.6.4 in 0.6.5).

## 0.6.5

- **Allocation-free validation on the command hot paths (`WebGPU`)**: `ensure(cond, "…\{x}…")` checks in `commands.mbt` / `state*.mbt` built their interpolated error strings on every call (per pass command, per bind, per write). They now only format on failure; `GpuState::buffer_with` takes a static prefix/suffix instead of a pre-built message; `decode_one` no longer allocates two target-check closures per command. Error texts are unchanged.
- **HGP1 frame-batch codec (`WebGPU`)**: `BatchByteWriter` is backed by `@buffer.Buffer` (bulk LE writes, UTF-8 written in place, one memcpy in `to_bytes`) instead of per-byte `Array[Byte]` pushes + `Bytes::makei`; `read_utf8_str` no longer formats its context string per call and short-circuits empty labels; `read_bytes` slices with `to_owned`; the auto-`End` word is a shared constant.
- Bench (`moon bench -p opraying/webgpu/WebGPU`, FakeExecutor): HGP1 encode 1024 ops 498 µs → 38 µs; `passCommands` 4000 commands 1.78 ms → 351 µs; `decode_pass_commands` 4000 commands 751 µs → 288 µs.

## 0.6.2

- **Per-frame swapchain view purge (`WebGPU`, `WebGPUNative`, `WebGPUBrowser`)**:
  - `GpuCanvasContext::get_current_texture_view` now goes through the new default-implemented `GpuExecutor::acquire_surface_texture_view` (additive). `WgpuExecutor` and `WebGpuExecutor` track those handles in `frame_view_handles` and drop them from `views` / `view_formats` (and `view_regions` on native) in `present_frame()`, so per-frame views no longer leak 60–120 map entries/sec; an explicit `.release()` stays an idempotent no-op. Guest (HGP1) region views are unaffected.
- **Native callback registry hygiene (`WebGPUWgpuFfi`, `WebGPUNative`)**:
  - Added `cb_unregister_{buffer_map,compilation_info,create_compute_pipeline_async,create_render_pipeline_async,device_lost,pop_error_scope,queue_work_done,request_adapter,request_device}`, `cb_token_mark`, `cb_unregister_tokens`, `cb_pending_count`, `DeviceCallbackTokens`, and `Adapter::request_device_sync_tokens` (deterministic replacement for the global `cb_last_uncaptured_error_token`).
  - `request_adapter_sync` / `request_device_sync` / `map_read_sync` / `map_read_rows_sync`, `WgpuExecutor` error-scope pops and compilation-info queries unregister their callbacks on timeout or failure; `map_read_cancel` unregisters the pending `map_async` closure; executor teardown unregisters both device callbacks. Registries are only touched on the MoonBit thread (trampolines only push onto the `hw_q_lock`-guarded C queue).
- **Browser leaks & fast paths (`WebGPUBrowser`)**:
  - `map_read_begin` / texture readbacks destroy the staging `GPUBuffer` on every early raise, unmap + destroy it when `getMappedRange` fails, and cancel a previous read on the same id.
  - Readbacks copy once (`Uint8Array(ab, start, len)` view + `bytes_from_uint8_array`) instead of `ArrayBuffer.slice` + copy.
  - `SetBindGroup` without dynamic offsets skips the per-draw JS array; `queue_submit` reports `submit` failures as uncaptured errors and `completed_serial` arms a single lazy `onSubmittedWorkDone`.
- **Allocation trims (`WebGPU`, `WebGPUWgpuFfi`)**: 1-attachment `begin_render_pass` skips the generic `to_owned` copy; `Wire` is pre-sized (128 bytes) and `put_str` encodes UTF-8 in place.
- Dependencies: `opraying/js@0.2.2`; examples/tests on `opraying/objc2@0.2.2`, `opraying/linux@0.1.9`, `opraying/win32@0.1.9`.

## 0.6.0

- **Surface Capabilities & Presentation Modes (`WebGPU`, `WebGPUNative`, `WebGPUBrowser`)**:
  - Added `PresentMode` (`AutoVsync`, `Fifo`, `FifoRelaxed`, `Mailbox`, `Immediate`), `SurfaceCapabilities`, `GpuDevice::{surface_capabilities, preferred_surface_format}`, `GpuCanvasContext::{present_mode, set_present_mode}`, and `GpuExecutor::{surface_capabilities, region_set_present_mode}`; `GpuDevice::get_canvas_context` now defaults `format` to `preferred_surface_format(node_id)`.
- **Zero-Allocation Hot-Path Native FFI & Binary Writer (`WebGPU`, `WebGPUWgpuFfi`, `WebGPUNative`)**:
  - Added `ByteWriter` (`WebGPU/byte_writer.mbt`) for reusable `FixedArray[Byte]` uniform/vertex packing with zero-copy `bytes_view()`, and added `WebGPUWgpuFfi/fast_ffi.{c,mbt}` (`Queue::{write_buffer_view, submit_one, submit_slice}`, `Device::{create_command_encoder_unlabeled, poll_fast}`, `CommandEncoder::{finish_unlabeled, begin_compute_pass_unlabeled, begin_render_pass_1color}`, `RenderPassEncoder::set_bind_group_slice`, `ComputePassEncoder::set_bind_group_slice`, `Surface::get_current_texture_fast`), wired into `WebGPUNative`.
- **Multi-Platform Live Window Showcases (`examples/`)**:
  - Added `examples/apple_window` (`macOS` AppKit, `iOS` / `visionOS` / `tvOS` / `watchOS Simulator` UIKit Metal `:direct` + HUD) and `examples/android_window` (`Android` NativeActivity `ANativeWindow` Vulkan `:direct` + HUD).

## 0.5.0

- **Memory & GPU Resource Lifecycle (`WebGPU`, `WebGPUNative`, `WebGPUBrowser`)**:
  - Added explicit `.release()` methods across all remaining GPU handle types (`GpuShaderModule`, `GpuSampler`, `GpuBindGroupLayout`, `GpuPipelineLayout`, `GpuBindGroup`, `GpuRenderPipeline`, `GpuComputePipeline`), backed by default-implemented `GpuExecutor::release_*` trait methods (100% additive; zero breaking changes for external executors).
  - Upgraded `WebGpuExecutor::dispose` to destroy all tracked browser `GPUBuffer`, `GPUTexture`, `GPUQuerySet`, staging buffer, and `GPUCanvasContext` resources and `GPUDevice`, and added `WebGpuExecutor::destroy()` matching `WgpuExecutor::destroy()`.
  - Added a bounded `MAP_READ | COPY_DST` staging buffer pool (up to 8 bucketed buffers `<= 16 MiB`) in `WgpuExecutor`, immediately recycling unmapped staging buffers in `map_read_poll`, `read_buffer`, and `read_rows_at`, and draining completed `on_submitted_work_done` callbacks in `queue_submit` and `present_frame`.
- **Internal Performance Optimizations (`WebGPUNative`, `WebGPUBrowser`)**:
  - Added `GpuCanvasContext::set_preserve_drawing_buffer(Bool)` and `set_alpha_opaque(Bool)`; setting `preserve_drawing_buffer(false)` skips per-frame full-screen snapshot VRAM allocation, `copy_texture_to_texture`, and extra `wgpuQueueSubmit` on `:direct` surfaces. Cached snapshot dimensions/format on `RegionSurface` (eliminating 3 FFI calls/frame) and changed `present_surface` view cleanup from `O(total_views)` to `O(active_surface_views)`.
  - Eliminated redundant full-buffer copies in `WgpuExecutor::write_buffer`, rewrote unaligned `write_texture` row padding with `FixedArray::make` + `blit_from_bytes` + `unsafe_reinterpret_as_bytes()`, added an O(1) zero-copy `RGBA8Unorm` readback fast path in both `WebGPUNative::to_rgba8` and `WebGPUBrowser::js_convert_rows_to_rgba8`, and replaced `RGBA16Float` `@math.pow` per-channel decoding with pure integer bit-shift conversion (dropping the `moonbitlang/core/math` dependency from `WebGPUNative`).
- **Ergonomic W3C Public API (`WebGPU`, `WebGPUNative`)**:
  - Added `WgpuRuntime::headless(backend? : String)` for windowless compute/offscreen workloads.
  - Added `GpuDevice::create_buffer_init` (auto 4-byte alignment + `COPY_DST`), zero-FFI typed array codecs (`f32_array_to_bytes`, `u32_array_to_bytes`, `i32_array_to_bytes`, `u16_array_to_bytes`, `bytes_to_f32_array`, `bytes_to_u32_array`, `bytes_to_i32_array`), and W3C property getters (`GpuDevice::{limits, features, has_feature, adapter_info, backend, preferred_canvas_format}`, `GpuBuffer::{size, usage}`, `GpuTexture::{width, height, depth_or_array_layers, dimension, mip_level_count, sample_count, format, usage}`, `GpuQuerySet::{type_, count}`).
  - Expanded shared W3C conformance suite to **17/17** (`17_lifecycle_typed_buffers_and_surface_modes`) verified across all native and browser/WebView targets.

## 0.4.0

- **Async W3C Readback, Pipelines, Render Bundles & 3D/Array Copies (`WebGPU`, `WebGPUNative`, `WebGPUBrowser`)**:
  - Added zero-FFI `%async.suspend` / `%async.run` async W3C methods on `WebGPU`: `run_async_task`, `GpuPendingRead::wait`, `GpuBuffer::read_async_bytes`, `GpuTexture::read_rgba8_begin`/`read_rgba8_async`, `GpuCanvasContext::read_rgba8_begin`/`read_rgba8_async`, `GpuDevice::pop_error_scope_async`, `GpuShaderModule::compilation_info_async`, and `GpuDevice::submitted_work_done`.
  - Added `COLOR_WRITE_{RED,GREEN,BLUE,ALPHA}`, `GpuRenderPipeline::get_bind_group_layout`, `GpuComputePipeline::get_bind_group_layout`, `GpuQuerySet::destroy`, `GpuRenderBundle` / `GpuRenderBundleEncoder` (`create_render_bundle_encoder`, `finish`, `GpuRenderPass::execute_bundles`), and 3D/array/aspect parameters (`z`, `depth_or_array_layers`, `aspect`) on `write_texture` and `copy_*` commands.
  - Added optional `backend? : String` selection (`"metal"`, `"vulkan"`, `"dx12"`, `"gl"`) on `WgpuExecutor::new` and `WgpuRuntime::new`, and aligned default DX12 canvas format to `BGRA8Unorm`.
- **Real-GPU Bug Fixes (`WebGPUNative`, `WebGPUBrowser`)**:
  - Fixed 4-byte `COPY_BUFFER_ALIGNMENT` and zero-size buffer readback guards in both `WgpuExecutor` (`read_buffer` / `map_read_begin`) and `WebGpuExecutor` (`map_read_begin`).
  - Fixed `WgpuExecutor` `QuerySet` double-drop panic in `wgpu-native` (`destroy_query_set` and runtime teardown now release cleanly without double-removing `QuerySetId`).
  - Fixed `WebGPUBrowser` 64-bit `GPUSupportedLimits` (`maxBufferSize`, `maxUniformBufferBindingSize`, `maxStorageBufferBindingSize`) overflow, safe `requiredFeatures` negotiation, async `Promise.all` error scope popping without uncaptured error leakage, real `getCompilationInfo()`, and real `read_texture_rgba8_begin` / `read_region_rgba8_begin` with 256-byte row unpadding, `BGRA8` swizzle, and `RGBA16Float` decoding.
- **Real Multi-Platform GPU E2E Verification (`tests/`, `scripts/test-platform-e2e.sh`)**:
  - Added shared 16-suite zero-FFI W3C WebGPU conformance suite (`tests/conformance`) with exact pixel RGBA & buffer byte assertions.
  - Added platform E2E suites verified on real GPU drivers and real browser/WebView engines: macOS Metal (`CAMetalLayer`, `AppKit` `NSWindow`, and `WebKit` `WKWebView` `--target js`), iOS Simulator (`ios-aarch64-simulator` Metal), Ubuntu 24.04 Docker (`opraying/linux` GTK4 + `GdkX11` + Mesa Lavapipe Vulkan), Windows 11 (`opraying/win32` `HWND` Vulkan `:direct`, native DX12, and Microsoft Edge `--target js` Dawn D3D12), and Android (`android-aarch64` NDK cross-link).
  - Upgraded `scripts/test-sdk-consumer.sh` native consumer smoke test to execute a real `WgpuExecutor` compute shader (`7 * 6 = 42`).

## 0.3.1

- **Browser Executor (`WebGPUBrowser`)**:
  - Destroy any previous offscreen `GPUTexture` in `WebGpuExecutor::region_allocate` before overwriting an existing region slot so reconfiguring an offscreen region never leaks GPU memory.
- **Canvas Surface Lifecycle (`WebGPU`, `WebGPUNative`)**:
  - Guard `GpuCanvasContext::configure` so a `GpuError` from `region_allocate` resets `configured = false` before re-raising, preventing subsequent `get_current_texture_view()` calls from touching a broken slot.
  - Make `WgpuExecutor::allocate_region` create new offscreen textures before mutating existing slot state or destroying the old texture, releasing any newly created surface on error.

## 0.3.0

- **Multi-Region Canvas Surface API (`WebGPU`)**:
  - Added `GpuExecutor::present_frame(Self) -> Unit` to the backend executor trait, implemented across `FakeExecutor`, `WgpuExecutor`, and `WebGpuExecutor`.
  - Added first-class W3C-aligned `GpuCanvasContext` (`GpuDevice::get_canvas_context`, `configure`, `get_current_texture_view`, `unconfigure`, `node_id`, `region_handle`, `width`, `height`, `format`) and `GpuContext::present_frame()`.
- **Shared Runtime Context (`WebGPUNative`)**:
  - Exposed `WgpuRuntime::executor()` and `WgpuRuntime::context()` so native MoonBit views and JS/TS guests can render to independent `GpuSurface` nodes sharing one GPU device.
  - Made `WgpuExecutor::present_frame()` public.

## 0.2.0

- **High-level W3C API (`WebGPU`)**:
  - Added non-blocking async buffer readback (`GpuPendingRead`, `GpuDevice::map_read_begin`, `GpuBuffer::read_async`, `poll`, `cancel`).
  - Added encoder texture/buffer copies (`copy_buffer_to_texture`, `copy_texture_to_buffer`, `copy_texture_to_texture`), indirect draws/dispatches (`draw_indirect`, `draw_indexed_indirect`, `dispatch_workgroups_indirect`), queries (`GpuQuerySet`, `create_query_set`, `resolve_query_set`, `begin_occlusion_query`, `end_occlusion_query`), debug markers (`push_debug_group`, `pop_debug_group`, `insert_debug_marker`), error scopes (`push_error_scope`, `pop_error_scope`), `layout="auto"` pipelines (optional `layout?`), and typed attachment/timestamp helpers (`color_attachment`, `depth_stencil_attachment`, `timestamp_writes`, `GpuTextureView::as_storage_binding`).
  - Added bounds validation in `read_buffer` / `map_read_begin` and `bytes_per_row` validation in `write_texture`.
  - Fixed WGSL `scan_entry_points` to strip `//` line comments and nested `/* ... */` block comments.
  - Hardened `FakeExecutor` with bounds-checked `write_buffer` and simulated `BufferToBuffer` / `ClearBuffer` copies.
- **Native FFI & Executor (`WebGPUWgpuFfi`, `WebGPUNative`)**:
  - Guarded `size > INT32_MAX` before `moonbit_make_bytes` / `memcpy` in C glue and `Buffer::read_mapped_range`.
  - Fixed uncaptured-error callback table leak (`cb_unregister_uncaptured_error`) and event queue draining on `WgpuExecutor::release_all`.
  - Fixed `write_texture` unpadded last-row OOB panic and enabled region handles via `copy_texture`.
  - Hardened swapchain lifecycle (`0x0` guard, host size refresh on `Outdated | Lost`, transient `Timeout` skip, `SuccessSuboptimal` deferred reconfigure, auto-include `unorm_twin` in `view_formats`).
  - Added `defer` leak protection, concurrent `GpuCommandEncoder` support (`recordings` map), `layout="auto"` support, `StorageTextureView` region dirty tracking, and `read_region_pixel` bounds checks.
- **Browser Executor (`WebGPUBrowser`)**:
  - Fixed unsigned `UInt32` JS conversion (`multisample.mask`, `stencilClearValue`, `setStencilReference`, `dynamicOffsets`), depth-only / stencil-only aspect `readOnly` guards, 3-filter error scopes without `uncaptured` duplication, accurate `GpuErrorKind` mapping, stencil face states, `timestampWrites`, `occlusionQuerySet`, canvas `viewFormats` + `unconfigure()`, `UInt64` `.to_double()` preservation, zero-copy `Uint8Array.subarray` uploads, and real `device.limits` / `features` / `wgslLanguageFeatures`.
- **Infrastructure**:
  - Added Nix `flake.nix`, `flake.lock`, `.envrc`, `scripts/new-app.sh`, and hardened `prebuild.mbtx` (`USERPROFILE`, `.mooncakes` guard, stderr diagnostics).

## 0.1.0

- Initial standalone release of `opraying/webgpu` (`native + js`).
- `WebGPU`: backend-independent WebGPU IR, state machine, HGP1 binary frame batch protocol, `GpuSurfaceHost` / `GpuSurfaceSource`, `FakeExecutor`, and W3C-style typed high-level API (`GpuContext`, `GpuDevice`, `GpuBuffer`, `GpuTexture`, `GpuRenderPass`, `GpuComputePass`).
- `WebGPUWgpuFfi`: spec-generated `webgpu.h` + `wgpu.h` C FFI bindings over `wgpu-native` with synchronous polling helpers.
- `WebGPUNative`: `WgpuExecutor` and `WgpuRuntime` over Metal / Vulkan / Direct3D 12 with real GPU compute and render readback tests.
- `WebGPUBrowser`: `WebGpuExecutor` over browser `navigator.gpu` (`opraying/js/WebGPU`).
- Cross-OS `prebuild.mbtx` hook and full SDK packaging / consumer verification suite.


