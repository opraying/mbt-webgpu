///|
/// - **Overlay**: higher-order
///
/// Ergonomic W3C-style typed MoonBit API over `&GpuExecutor` (zero FFI; works
/// identically on `WgpuExecutor`, `BrowserExecutor`, and `FakeExecutor`).

///|
/// Returns the `opraying/webgpu` module version string.
pub fn version() -> String {
  "0.6.7"
}

///|
/// `GPUColorWrite.RED` (`0x1`).
pub const COLOR_WRITE_RED : UInt32 = 0x1U

///|
/// `GPUColorWrite.GREEN` (`0x2`).
pub const COLOR_WRITE_GREEN : UInt32 = 0x2U

///|
/// `GPUColorWrite.BLUE` (`0x4`).
pub const COLOR_WRITE_BLUE : UInt32 = 0x4U

///|
/// `GPUColorWrite.ALPHA` (`0x8`).
pub const COLOR_WRITE_ALPHA : UInt32 = 0x8U

///|
/// `GPUBufferUsage.MAP_READ` (`0x0001`).
pub const BUFFER_USAGE_MAP_READ : UInt32 = 0x0001U

///|
/// `GPUBufferUsage.MAP_WRITE` (`0x0002`).
pub const BUFFER_USAGE_MAP_WRITE : UInt32 = 0x0002U

///|
/// `GPUBufferUsage.COPY_SRC` (`0x0004`).
pub const BUFFER_USAGE_COPY_SRC : UInt32 = 0x0004U

///|
/// `GPUBufferUsage.COPY_DST` (`0x0008`).
pub const BUFFER_USAGE_COPY_DST : UInt32 = 0x0008U

///|
/// `GPUBufferUsage.INDEX` (`0x0010`).
pub const BUFFER_USAGE_INDEX : UInt32 = 0x0010U

///|
/// `GPUBufferUsage.VERTEX` (`0x0020`).
pub const BUFFER_USAGE_VERTEX : UInt32 = 0x0020U

///|
/// `GPUBufferUsage.UNIFORM` (`0x0040`).
pub const BUFFER_USAGE_UNIFORM : UInt32 = 0x0040U

///|
/// `GPUBufferUsage.STORAGE` (`0x0080`).
pub const BUFFER_USAGE_STORAGE : UInt32 = 0x0080U

///|
/// `GPUBufferUsage.INDIRECT` (`0x0100`).
pub const BUFFER_USAGE_INDIRECT : UInt32 = 0x0100U

///|
/// `GPUBufferUsage.QUERY_RESOLVE` (`0x0200`).
pub const BUFFER_USAGE_QUERY_RESOLVE : UInt32 = 0x0200U

///|
/// `GPUTextureUsage.COPY_SRC` (`0x01`).
pub const TEXTURE_USAGE_COPY_SRC : UInt32 = 0x01U

///|
/// `GPUTextureUsage.COPY_DST` (`0x02`).
pub const TEXTURE_USAGE_COPY_DST : UInt32 = 0x02U

///|
/// `GPUTextureUsage.TEXTURE_BINDING` (`0x04`).
pub const TEXTURE_USAGE_TEXTURE_BINDING : UInt32 = 0x04U

///|
/// `GPUTextureUsage.STORAGE_BINDING` (`0x08`).
pub const TEXTURE_USAGE_STORAGE_BINDING : UInt32 = 0x08U

///|
/// `GPUTextureUsage.RENDER_ATTACHMENT` (`0x10`).
pub const TEXTURE_USAGE_RENDER_ATTACHMENT : UInt32 = 0x10U

///|
/// `GPUShaderStage.VERTEX` (`0x1`).
pub const SHADER_STAGE_VERTEX : UInt32 = 0x1U

///|
/// `GPUShaderStage.FRAGMENT` (`0x2`).
pub const SHADER_STAGE_FRAGMENT : UInt32 = 0x2U

///|
/// `GPUShaderStage.COMPUTE` (`0x4`).
pub const SHADER_STAGE_COMPUTE : UInt32 = 0x4U

///|
/// Entry point wrapping a `&GpuExecutor` (analogous to `navigator.gpu`).
pub struct GpuContext {
  device : GpuDevice
}

///|
/// Create a high-level `GpuContext` backed by any `&GpuExecutor`.
pub fn GpuContext::new(executor : &GpuExecutor) -> GpuContext {
  { device: GpuDevice::new(executor), }
}

///|
/// Obtain the `GpuDevice` owned by this context.
pub fn GpuContext::device(self : GpuContext) -> GpuDevice {
  self.device
}

///|
/// Query adapter/device backend facts, features, and limits.
pub fn GpuContext::facts(self : GpuContext) -> DeviceFacts {
  self.device.facts()
}

///|
/// Perform a non-blocking poll of the underlying GPU device.
pub fn GpuContext::poll(self : GpuContext) -> Unit {
  self.device.poll()
}

///|
/// Drain uncaptured device errors accumulated since the last call.
pub fn GpuContext::take_uncaptured_errors(
  self : GpuContext,
) -> Array[GpuErrorReport] {
  self.device.take_uncaptured_errors()
}

///|
/// Present all configured canvas surface regions at the frame boundary.
pub fn GpuContext::present_frame(self : GpuContext) -> Unit {
  self.device.executor.present_frame()
}

///|
/// High-level typed WebGPU device over `&GpuExecutor`.
pub struct GpuDevice {
  executor : &GpuExecutor
  mut submit_serial : UInt64
}

///|
/// Object and region handles of every `GpuDevice` come from process-wide
/// counters: two devices over one executor (`WgpuRuntime::context` hands
/// out a new one per call) never name each other's objects.
let native_next_handle : Ref[UInt32] = { val: NATIVE_HANDLE_BASE, }

///|
let native_next_region : Ref[UInt32] = { val: REGION_HANDLE_BASE + 1_000_000U, }

///|
/// Create a `GpuDevice` wrapping `executor`.
pub fn GpuDevice::new(executor : &GpuExecutor) -> GpuDevice {
  { executor, submit_serial: 0UL, }
}

///|
fn GpuDevice::alloc_handle(_self : GpuDevice) -> UInt32 {
  let h = native_next_handle.val
  native_next_handle.val = h + 1U
  h
}

///|
fn GpuDevice::alloc_region(_self : GpuDevice) -> UInt32 {
  let r = native_next_region.val
  native_next_region.val = r + 1U
  r
}

///|
/// Query adapter/device facts, features, and limits.
pub fn GpuDevice::facts(self : GpuDevice) -> DeviceFacts {
  self.executor.device_facts()
}

///|
/// Poll the underlying device for completed work and callbacks.
pub fn GpuDevice::poll(self : GpuDevice) -> Unit {
  self.executor.poll()
}

///|
/// Drain uncaptured errors reported by the device.
pub fn GpuDevice::take_uncaptured_errors(
  self : GpuDevice,
) -> Array[GpuErrorReport] {
  self.executor.take_uncaptured_errors()
}

///|
/// Push a new error scope onto the device (captures validation, out-of-memory,
/// and internal errors until the matching `pop_error_scope`).
pub fn GpuDevice::push_error_scope(self : GpuDevice) -> Unit {
  self.executor.begin_error_scope()
}

///|
/// Pop the most recent error scope and return any errors captured within it.
pub fn GpuDevice::pop_error_scope(self : GpuDevice) -> Array[GpuErrorReport] {
  self.executor.end_error_scope()
}

///|
async fn[T, E : Error] suspend_gpu(
  f : ((T) -> Unit, (E) -> Unit) -> Unit,
) -> T raise E = "%async.suspend"

///|
/// Launch a non-failing MoonBit `async` task on both `native` and `js` targets.
pub fn run_async_task(f : async () -> Unit noraise) -> Unit = "%async.run"

///|
async fn yield_gpu_executor(executor : &GpuExecutor) -> Unit noraise {
  suspend_gpu(fn(ok, _err : (GpuError) -> Unit) {
    executor.wait_async(fn() { ok(()) })
  }) catch {
    _ => ()
  }
}

///|
/// Pop the most recent error scope asynchronously, returning all errors
/// captured within it on both native and browser WebGPU backends.
pub async fn GpuDevice::pop_error_scope_async(
  self : GpuDevice,
) -> Array[GpuErrorReport] noraise {
  let id = self.alloc_handle()
  self.executor.pop_error_scope_begin(id)
  for _i = 0; _i < 100000; _i = _i + 1 {
    match self.executor.pop_error_scope_poll(id) {
      Some(errs) => return errs
      None => yield_gpu_executor(self.executor)
    }
  }
  []
}

///|
/// Wait until all previously submitted queue work has completed on the GPU.
pub async fn GpuDevice::submitted_work_done(self : GpuDevice) -> Unit noraise {
  let target = self.submit_serial
  for _i = 0; _i < 100000; _i = _i + 1 {
    self.executor.poll()
    if self.executor.completed_serial() >= target {
      return
    }
    yield_gpu_executor(self.executor)
  }
}

///|
/// Typed GPU buffer handle.
pub struct GpuBuffer {
  device : GpuDevice
  handle : UInt32
  size : UInt64
  usage : UInt32
}

///|
/// Typed GPU texture handle.
pub struct GpuTexture {
  device : GpuDevice
  handle : UInt32
  width : UInt32
  height : UInt32
  depth_or_array_layers : UInt32
  dimension : TextureDimension
  mip_level_count : UInt32
  sample_count : UInt32
  format : TextureFormat
  usage : UInt32
}

///|
/// Typed GPU texture view handle.
pub struct GpuTextureView {
  device : GpuDevice
  handle : UInt32
}

///|
/// Typed GPU sampler handle.
pub struct GpuSampler {
  device : GpuDevice
  handle : UInt32
}

///|
/// Typed WGSL shader module handle.
pub struct GpuShaderModule {
  device : GpuDevice
  handle : UInt32
}

///|
/// Typed bind group layout handle.
pub struct GpuBindGroupLayout {
  device : GpuDevice
  handle : UInt32
}

///|
/// Typed pipeline layout handle.
pub struct GpuPipelineLayout {
  device : GpuDevice
  handle : UInt32
}

///|
/// Typed bind group handle.
pub struct GpuBindGroup {
  device : GpuDevice
  handle : UInt32
}

///|
/// Typed render pipeline handle.
pub struct GpuRenderPipeline {
  device : GpuDevice
  handle : UInt32
}

///|
/// Typed compute pipeline handle.
pub struct GpuComputePipeline {
  device : GpuDevice
  handle : UInt32
}

///|
/// Pre-recorded reusable render bundle (`GPURenderBundle`).
pub struct GpuRenderBundle {
  priv commands : Array[PassCommand]
}

///|
/// Encoder for recording a reusable `GpuRenderBundle` (`GPURenderBundleEncoder`).
pub struct GpuRenderBundleEncoder {
  priv commands : Array[PassCommand]
  mut finished : Bool
}

///|
/// Finished GPU command buffer ready for `GpuDevice::submit`.
pub struct GpuCommandBuffer {
  handle : UInt32
}

///|
/// Active GPU command encoder for recording passes and copies.
pub struct GpuCommandEncoder {
  device : GpuDevice
  handle : UInt32
}

///|
/// Active render pass encoder.
pub struct GpuRenderPass {
  device : GpuDevice
  encoder : UInt32
}

///|
/// Active compute pass encoder.
pub struct GpuComputePass {
  device : GpuDevice
  encoder : UInt32
}

///|
/// Typed GPU query set handle (occlusion or timestamp queries).
pub struct GpuQuerySet {
  device : GpuDevice
  handle : UInt32
  type_ : QueryType
  count : UInt32
}

///|
/// Return the query type of this query set.
pub fn GpuQuerySet::type_(self : GpuQuerySet) -> QueryType {
  self.type_
}

///|
/// Return the number of query slots in this query set.
pub fn GpuQuerySet::count(self : GpuQuerySet) -> UInt32 {
  self.count
}

///|
/// Destroy this query set on the device.
pub fn GpuQuerySet::destroy(self : GpuQuerySet) -> Unit {
  self.device.executor.destroy_query_set(self.handle)
}

///|
/// Handle for a non-blocking asynchronous buffer readback (`mapAsync`).
pub struct GpuPendingRead {
  device : GpuDevice
  id : UInt32
}

///|
/// Poll the status of a pending asynchronous buffer readback.
pub fn GpuPendingRead::poll(self : GpuPendingRead) -> MapReadStatus {
  self.device.executor.map_read_poll(self.id)
}

///|
/// Cancel and release a pending asynchronous buffer readback.
pub fn GpuPendingRead::cancel(self : GpuPendingRead) -> Unit {
  self.device.executor.map_read_cancel(self.id)
}

///|
/// Await completion of this pending readback asynchronously on both native
/// and browser WebGPU, releasing its staging slot before returning.
pub async fn GpuPendingRead::wait(
  self : GpuPendingRead,
) -> Bytes raise GpuError {
  defer self.cancel()
  for _i = 0; _i < 100000; _i = _i + 1 {
    match self.poll() {
      Ready(bytes) => return bytes
      Failed => raise GpuError("async GPU readback failed")
      Pending => yield_gpu_executor(self.device.executor)
    }
  }
  raise GpuError("async GPU readback timed out")
}

///|
/// Build a `ColorAttachment` from typed `GpuTextureView` handles.
pub fn color_attachment(
  view : GpuTextureView,
  resolve_target? : GpuTextureView,
  load~ : LoadOp = Clear,
  store~ : StoreOp = Store,
  clear~ : Color = { r: 0.0, g: 0.0, b: 0.0, a: 1.0, },
) -> ColorAttachment {
  {
    view: view.handle,
    resolve_target: resolve_target.map(fn(v) { v.handle }),
    load,
    store,
    clear,
  }
}

///|
/// Build a `DepthStencilAttachment` from a typed `GpuTextureView` handle.
pub fn depth_stencil_attachment(
  view : GpuTextureView,
  depth? : DepthOps,
  stencil? : StencilOps,
) -> DepthStencilAttachment {
  { view: view.handle, depth, stencil, }
}

///|
/// Build a `TimestampWrites` descriptor from a typed `GpuQuerySet`.
pub fn timestamp_writes(
  query_set : GpuQuerySet,
  beginning_of_pass_write_index? : UInt32,
  end_of_pass_write_index? : UInt32,
) -> TimestampWrites {
  {
    query_set: query_set.handle,
    beginning_of_pass_write_index,
    end_of_pass_write_index,
  }
}

///|
/// Create a GPU buffer. `MAP_READ` and `MAP_WRITE` flags are translated to
/// `COPY_SRC` / `COPY_DST` for executor-managed staging transfers.
pub fn GpuDevice::create_buffer(
  self : GpuDevice,
  size~ : UInt64,
  usage~ : UInt32,
  label? : String,
) -> GpuBuffer raise GpuError {
  let mut translated = usage
  if (translated & BUFFER_USAGE_MAP_READ) != 0U {
    translated = (translated & BUFFER_USAGE_MAP_READ.lnot()) |
      BUFFER_USAGE_COPY_SRC
  }
  if (translated & BUFFER_USAGE_MAP_WRITE) != 0U {
    translated = (translated & BUFFER_USAGE_MAP_WRITE.lnot()) |
      BUFFER_USAGE_COPY_DST
  }
  let handle = self.alloc_handle()
  self.executor.create_buffer(handle, { label, size, usage: translated, })
  { device: self, handle, size, usage: translated, }
}

///|
/// Return the active GPU device limits.
pub fn GpuDevice::limits(self : GpuDevice) -> GpuLimits {
  self.facts().limits
}

///|
/// Return the enabled feature names on this device.
pub fn GpuDevice::features(self : GpuDevice) -> Array[String] {
  self.facts().features
}

///|
/// Return `true` when this device has enabled the WebGPU feature `name`.
pub fn GpuDevice::has_feature(self : GpuDevice, name : String) -> Bool {
  self.facts().features.contains(name)
}

///|
/// Return adapter identification metadata for this device.
pub fn GpuDevice::adapter_info(self : GpuDevice) -> AdapterInfo {
  self.facts().adapter_info
}

///|
/// Return the active backend name (`"metal"`, `"vulkan"`, `"dx12"`, `"gl"`, `"webgpu"`, or `"fake"`).
pub fn GpuDevice::backend(self : GpuDevice) -> String {
  self.facts().backend
}

///|
/// Return the preferred swapchain canvas format for this device's backend.
pub fn GpuDevice::preferred_canvas_format(self : GpuDevice) -> TextureFormat {
  let b = self.facts().backend
  if b == "metal" || b == "dx12" {
    TextureFormat::BGRA8Unorm
  } else {
    region_format
  }
}

///|
/// Query hardware swapchain capabilities for the UI surface bound to `node_id`.
pub fn GpuDevice::surface_capabilities(
  self : GpuDevice,
  node_id : Int32,
) -> SurfaceCapabilities {
  self.executor.surface_capabilities(node_id)
}

///|
/// Return the hardware-preferred native swapchain format for surface `node_id`,
/// falling back to `preferred_canvas_format()` when no surface is mounted yet.
pub fn GpuDevice::preferred_surface_format(
  self : GpuDevice,
  node_id : Int32,
) -> TextureFormat {
  let caps = self.executor.surface_capabilities(node_id)
  if caps.formats.length() > 0 {
    caps.formats[0]
  } else {
    self.preferred_canvas_format()
  }
}

///|
/// Create a GPU buffer initialized with `data`, automatically aligning size to
/// WebGPU's 4-byte `COPY_BUFFER_ALIGNMENT` and adding `BUFFER_USAGE_COPY_DST`.
pub fn GpuDevice::create_buffer_init(
  self : GpuDevice,
  data : BytesView,
  usage~ : UInt32,
  label? : String,
) -> GpuBuffer raise GpuError {
  let raw_len = data.length()
  let aligned_len = if raw_len == 0 { 4 } else { (raw_len + 3) & -4 }
  let buf = self.create_buffer(
    size=aligned_len.to_uint64(),
    usage=usage | BUFFER_USAGE_COPY_DST,
    label?,
  )
  if raw_len > 0 {
    if raw_len == aligned_len {
      self.write_buffer(buf, data, offset=0UL)
    } else {
      let padded = FixedArray::make(aligned_len, b'\x00')
      padded.blit_from_bytes(0, data.data(), data.start_offset(), raw_len)
      self.write_buffer(
        buf,
        padded.unsafe_reinterpret_as_bytes()[:],
        offset=0UL,
      )
    }
  }
  buf
}

///|
/// Write `data` into `buffer` starting at `offset` via the device queue.
pub fn GpuDevice::write_buffer(
  self : GpuDevice,
  buffer : GpuBuffer,
  data : BytesView,
  offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  self.executor.write_buffer(buffer.handle, offset, data)
}

///|
/// Blocking readback of `size` bytes (defaults to remaining buffer length) from
/// `buffer` starting at `offset`.
pub fn GpuDevice::read_buffer(
  self : GpuDevice,
  buffer : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Bytes raise GpuError {
  if offset > buffer.size {
    raise GpuError(
      "read_buffer: offset \{offset} exceeds buffer size \{buffer.size}",
    )
  }
  let remaining = buffer.size - offset
  let len = match size {
    Some(n) => {
      if n > remaining {
        raise GpuError(
          "read_buffer: range \{offset}..+\{n} exceeds buffer size \{buffer.size}",
        )
      }
      n
    }
    None => remaining
  }
  self.executor.read_buffer(buffer.handle, offset, len)
}

///|
/// Begin a non-blocking asynchronous buffer readback (`mapAsync`). Works on
/// both native (`WgpuExecutor`) and browser (`WebGpuExecutor`).
pub fn GpuDevice::map_read_begin(
  self : GpuDevice,
  buffer : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> GpuPendingRead raise GpuError {
  if offset > buffer.size {
    raise GpuError(
      "map_read_begin: offset \{offset} exceeds buffer size \{buffer.size}",
    )
  }
  let remaining = buffer.size - offset
  let len = match size {
    Some(n) => {
      if n > remaining {
        raise GpuError(
          "map_read_begin: range \{offset}..+\{n} exceeds buffer size \{buffer.size}",
        )
      }
      n
    }
    None => remaining
  }
  let id = self.alloc_handle()
  self.executor.map_read_begin(id, buffer.handle, offset, len)
  { device: self, id, }
}

///|
/// Create a GPU query set for occlusion or timestamp queries.
pub fn GpuDevice::create_query_set(
  self : GpuDevice,
  type_~ : QueryType,
  count~ : UInt32,
  label? : String,
) -> GpuQuerySet raise GpuError {
  let handle = self.alloc_handle()
  self.executor.create_query_set(handle, { label, type_, count, })
  { device: self, handle, type_, count, }
}

///|
/// Create a 2D/1D/3D GPU texture.
pub fn GpuDevice::create_texture(
  self : GpuDevice,
  width~ : UInt32,
  height~ : UInt32,
  format~ : TextureFormat,
  usage~ : UInt32,
  depth_or_array_layers~ : UInt32 = 1U,
  dimension~ : TextureDimension = D2,
  mip_level_count~ : UInt32 = 1U,
  sample_count~ : UInt32 = 1U,
  view_formats~ : ArrayView[TextureFormat] = [],
  label? : String,
) -> GpuTexture raise GpuError {
  let handle = self.alloc_handle()
  self.executor.create_texture(handle, {
    label,
    width,
    height,
    depth_or_array_layers,
    dimension,
    mip_level_count,
    sample_count,
    format,
    usage,
    view_formats: view_formats.to_owned(),
  })
  {
    device: self,
    handle,
    width,
    height,
    depth_or_array_layers,
    dimension,
    mip_level_count,
    sample_count,
    format,
    usage,
  }
}

///|
/// Upload pixel data to a texture via the device queue.
pub fn GpuDevice::write_texture(
  self : GpuDevice,
  texture : GpuTexture,
  data : BytesView,
  bytes_per_row~ : UInt32,
  width? : UInt32,
  height? : UInt32,
  depth_or_array_layers~ : UInt32 = 1U,
  mip_level~ : UInt32 = 0U,
  x~ : UInt32 = 0U,
  y~ : UInt32 = 0U,
  z~ : UInt32 = 0U,
) -> Unit raise GpuError {
  let w = width.unwrap_or(texture.width)
  let h = height.unwrap_or(texture.height)
  if w > 0U && h > 0U && bytes_per_row == 0U {
    raise GpuError(
      "write_texture: bytes_per_row must be > 0 for non-empty upload",
    )
  }
  self.executor.write_texture(
    {
      texture: texture.handle,
      mip_level,
      x,
      y,
      z,
      bytes_per_row,
      width: w,
      height: h,
      depth_or_array_layers,
    },
    data,
  )
}

///|
/// Read back tightly packed RGBA8 pixels from `texture`.
pub fn GpuDevice::read_texture_rgba8(
  self : GpuDevice,
  texture : GpuTexture,
) -> Bytes raise GpuError {
  self.executor.read_texture_rgba8(
    texture.handle,
    texture.width,
    texture.height,
  )
}

///|
/// Create a GPU sampler.
pub fn GpuDevice::create_sampler(
  self : GpuDevice,
  address_mode_u~ : AddressMode = ClampToEdge,
  address_mode_v~ : AddressMode = ClampToEdge,
  address_mode_w~ : AddressMode = ClampToEdge,
  mag_filter~ : FilterMode = Nearest,
  min_filter~ : FilterMode = Nearest,
  mipmap_filter~ : MipmapFilterMode = Nearest,
  lod_min_clamp~ : Float = 0.0,
  lod_max_clamp~ : Float = 32.0,
  compare? : CompareFunction,
  max_anisotropy~ : UInt32 = 1U,
  label? : String,
) -> GpuSampler raise GpuError {
  let handle = self.alloc_handle()
  self.executor.create_sampler(handle, {
    label,
    address_mode_u,
    address_mode_v,
    address_mode_w,
    mag_filter,
    min_filter,
    mipmap_filter,
    lod_min_clamp,
    lod_max_clamp,
    compare,
    max_anisotropy,
  })
  { device: self, handle, }
}

///|
/// Compile a WGSL shader module.
pub fn GpuDevice::create_shader_module(
  self : GpuDevice,
  code : String,
  label? : String,
) -> GpuShaderModule raise GpuError {
  let handle = self.alloc_handle()
  self.executor.create_shader(handle, label, code)
  { device: self, handle, }
}

///|
/// Create a bind group layout from binding entries.
pub fn GpuDevice::create_bind_group_layout(
  self : GpuDevice,
  entries : ArrayView[BindGroupLayoutEntry],
  label? : String,
) -> GpuBindGroupLayout raise GpuError {
  let handle = self.alloc_handle()
  self.executor.create_bind_group_layout(handle, {
    label,
    entries: entries.to_owned(),
  })
  { device: self, handle, }
}

///|
/// Create a pipeline layout from bind group layouts.
pub fn GpuDevice::create_pipeline_layout(
  self : GpuDevice,
  bind_group_layouts : ArrayView[GpuBindGroupLayout],
  label? : String,
) -> GpuPipelineLayout raise GpuError {
  let handle = self.alloc_handle()
  let ids : Array[UInt32] = []
  for bgl in bind_group_layouts {
    ids.push(bgl.handle)
  }
  self.executor.create_pipeline_layout(handle, {
    label,
    bind_group_layouts: ids,
  })
  { device: self, handle, }
}

///|
/// Create a bind group matching `layout`.
pub fn GpuDevice::create_bind_group(
  self : GpuDevice,
  layout : GpuBindGroupLayout,
  entries : ArrayView[BindGroupEntry],
  label? : String,
) -> GpuBindGroup raise GpuError {
  let handle = self.alloc_handle()
  self.executor.create_bind_group(handle, {
    label,
    layout: layout.handle,
    entries: entries.to_owned(),
  })
  { device: self, handle, }
}

///|
/// Create a render pipeline. Omit `layout` for `layout="auto"`.
pub fn GpuDevice::create_render_pipeline(
  self : GpuDevice,
  layout? : GpuPipelineLayout,
  vertex_module : GpuShaderModule,
  vertex_entry_point~ : String = "vs",
  fragment_module? : GpuShaderModule,
  fragment_entry_point~ : String = "fs",
  targets~ : ArrayView[ColorTargetState?] = [],
  vertex_buffers~ : ArrayView[VertexBufferLayout] = [],
  topology~ : PrimitiveTopology = TriangleList,
  strip_index_format? : IndexFormat,
  front_face~ : FrontFace = CCW,
  cull_mode~ : CullMode = NoCull,
  unclipped_depth~ : Bool = false,
  depth_stencil? : DepthStencilState,
  sample_count~ : UInt32 = 1U,
  sample_mask~ : UInt32 = 0xFFFFFFFFU,
  alpha_to_coverage_enabled~ : Bool = false,
  label? : String,
) -> GpuRenderPipeline raise GpuError {
  let handle = self.alloc_handle()
  let fragment : FragmentStage? = match fragment_module {
    Some(fm) =>
      Some({
        shader: fm.handle,
        entry_point: fragment_entry_point,
        targets: targets.to_owned(),
      })
    None => None
  }
  self.executor.create_render_pipeline(handle, {
    label,
    layout: match layout {
      Some(pl) => pl.handle
      None => 0U
    },
    vertex_module: vertex_module.handle,
    vertex_entry_point,
    vertex_buffers: vertex_buffers.to_owned(),
    fragment,
    primitive: {
      topology,
      strip_index_format,
      front_face,
      cull_mode,
      unclipped_depth,
    },
    depth_stencil,
    multisample: {
      count: sample_count,
      mask: sample_mask,
      alpha_to_coverage_enabled,
    },
  })
  { device: self, handle, }
}

///|
/// Reflect the bind group layout at `index` from this render pipeline
/// (works with both explicit layouts and `layout="auto"`).
pub fn GpuRenderPipeline::get_bind_group_layout(
  self : GpuRenderPipeline,
  index : UInt32,
) -> GpuBindGroupLayout raise GpuError {
  let layout_handle = self.device.alloc_handle()
  self.device.executor.render_pipeline_bind_group_layout(
    self.handle,
    index,
    layout_handle,
  )
  { device: self.device, handle: layout_handle, }
}

///|
/// Release this render pipeline on the device.
pub fn GpuRenderPipeline::release(self : GpuRenderPipeline) -> Unit {
  self.device.executor.release_render_pipeline(self.handle)
}

///|
/// Create a compute pipeline. Omit `layout` for `layout="auto"`.
pub fn GpuDevice::create_compute_pipeline(
  self : GpuDevice,
  layout? : GpuPipelineLayout,
  shader : GpuShaderModule,
  entry_point~ : String = "main",
  label? : String,
) -> GpuComputePipeline raise GpuError {
  let handle = self.alloc_handle()
  self.executor.create_compute_pipeline(handle, {
    label,
    layout: match layout {
      Some(pl) => pl.handle
      None => 0U
    },
    shader: shader.handle,
    entry_point,
  })
  { device: self, handle, }
}

///|
/// Reflect the bind group layout at `index` from this compute pipeline
/// (works with both explicit layouts and `layout="auto"`).
pub fn GpuComputePipeline::get_bind_group_layout(
  self : GpuComputePipeline,
  index : UInt32,
) -> GpuBindGroupLayout raise GpuError {
  let layout_handle = self.device.alloc_handle()
  self.device.executor.compute_pipeline_bind_group_layout(
    self.handle,
    index,
    layout_handle,
  )
  { device: self.device, handle: layout_handle, }
}

///|
/// Release this compute pipeline on the device.
pub fn GpuComputePipeline::release(self : GpuComputePipeline) -> Unit {
  self.device.executor.release_compute_pipeline(self.handle)
}

///|
/// Create a `GpuRenderBundleEncoder` for recording reusable draw commands.
pub fn GpuDevice::create_render_bundle_encoder(
  _self : GpuDevice,
  color_formats~ : ArrayView[TextureFormat?] = [],
  depth_stencil_format? : TextureFormat,
  sample_count~ : UInt32 = 1U,
  label? : String,
) -> GpuRenderBundleEncoder {
  ignore(color_formats)
  ignore(depth_stencil_format)
  ignore(sample_count)
  ignore(label)
  { commands: [], finished: false, }
}

///|
/// Bind a render pipeline inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::set_pipeline(
  self : GpuRenderBundleEncoder,
  pipeline : GpuRenderPipeline,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(SetPipeline(pipeline.handle))
}

///|
/// Bind a bind group inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::set_bind_group(
  self : GpuRenderBundleEncoder,
  index : UInt32,
  group : GpuBindGroup,
  dynamic_offsets~ : ArrayView[UInt32] = [],
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(
    SetBindGroup(
      index~,
      group=group.handle,
      dynamic_offsets=dynamic_offsets.to_owned(),
    ),
  )
}

///|
/// Bind a vertex buffer inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::set_vertex_buffer(
  self : GpuRenderBundleEncoder,
  slot : UInt32,
  buffer : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(
    SetVertexBuffer(slot~, buffer=buffer.handle, offset~, size~),
  )
}

///|
/// Bind an index buffer inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::set_index_buffer(
  self : GpuRenderBundleEncoder,
  buffer : GpuBuffer,
  format : IndexFormat,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(
    SetIndexBuffer(buffer=buffer.handle, format~, offset~, size~),
  )
}

///|
/// Record a non-indexed draw call inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::draw(
  self : GpuRenderBundleEncoder,
  vertex_count : UInt32,
  instance_count~ : UInt32 = 1U,
  first_vertex~ : UInt32 = 0U,
  first_instance~ : UInt32 = 0U,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(
    Draw(vertex_count~, instance_count~, first_vertex~, first_instance~),
  )
}

///|
/// Record an indexed draw call inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::draw_indexed(
  self : GpuRenderBundleEncoder,
  index_count : UInt32,
  instance_count~ : UInt32 = 1U,
  first_index~ : UInt32 = 0U,
  base_vertex~ : Int32 = 0,
  first_instance~ : UInt32 = 0U,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(
    DrawIndexed(
      index_count~,
      instance_count~,
      first_index~,
      base_vertex~,
      first_instance~,
    ),
  )
}

///|
/// Record an indirect non-indexed draw call inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::draw_indirect(
  self : GpuRenderBundleEncoder,
  indirect_buffer : GpuBuffer,
  indirect_offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(
    DrawIndirect(
      buffer=indirect_buffer.handle,
      offset=indirect_offset,
      indexed=false,
    ),
  )
}

///|
/// Record an indirect indexed draw call inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::draw_indexed_indirect(
  self : GpuRenderBundleEncoder,
  indirect_buffer : GpuBuffer,
  indirect_offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(
    DrawIndirect(
      buffer=indirect_buffer.handle,
      offset=indirect_offset,
      indexed=true,
    ),
  )
}

///|
/// Push a labeled debug group inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::push_debug_group(
  self : GpuRenderBundleEncoder,
  label : String,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(PushDebugGroup(label))
}

///|
/// Pop the active debug group inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::pop_debug_group(
  self : GpuRenderBundleEncoder,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(PopDebugGroup)
}

///|
/// Insert a debug marker inside this render bundle encoder.
pub fn GpuRenderBundleEncoder::insert_debug_marker(
  self : GpuRenderBundleEncoder,
  label : String,
) -> Unit raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.commands.push(InsertDebugMarker(label))
}

///|
/// Finish recording commands and produce a reusable `GpuRenderBundle`.
pub fn GpuRenderBundleEncoder::finish(
  self : GpuRenderBundleEncoder,
) -> GpuRenderBundle raise GpuError {
  ensure(!self.finished, "render bundle encoder already finished")
  self.finished = true
  { commands: self.commands.copy(), }
}

///|
/// Create a new command encoder.
pub fn GpuDevice::create_command_encoder(
  self : GpuDevice,
  label? : String,
) -> GpuCommandEncoder raise GpuError {
  let handle = self.alloc_handle()
  self.executor.begin_encoder(handle, label)
  { device: self, handle, }
}

///|
/// Submit one or more finished command buffers to the device queue.
pub fn GpuDevice::submit(
  self : GpuDevice,
  command_buffers : ArrayView[GpuCommandBuffer],
) -> UInt64 {
  let ids : Array[UInt32] = []
  for cb in command_buffers {
    ids.push(cb.handle)
  }
  self.submit_serial = self.submit_serial + 1UL
  self.executor.queue_submit(ids, self.submit_serial)
  self.submit_serial
}

///|
/// Write `data` into this buffer at `offset`.
pub fn GpuBuffer::write(
  self : GpuBuffer,
  data : BytesView,
  offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  self.device.write_buffer(self, data, offset~)
}

///|
/// Blocking readback from this buffer.
pub fn GpuBuffer::read(
  self : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Bytes raise GpuError {
  self.device.read_buffer(self, offset~, size?)
}

///|
/// Begin a non-blocking asynchronous readback from this buffer.
pub fn GpuBuffer::read_async(
  self : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> GpuPendingRead raise GpuError {
  self.device.map_read_begin(self, offset~, size?)
}

///|
/// Asynchronously read back bytes from this buffer (works identically on
/// native and browser WebGPU, including unaligned ranges).
pub async fn GpuBuffer::read_async_bytes(
  self : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Bytes raise GpuError {
  let pending = self.read_async(offset~, size?)
  pending.wait()
}

///|
/// Return the allocated byte size of this buffer.
pub fn GpuBuffer::size(self : GpuBuffer) -> UInt64 {
  self.size
}

///|
/// Return the resolved `GPUBufferUsage` bitmask of this buffer.
pub fn GpuBuffer::usage(self : GpuBuffer) -> UInt32 {
  self.usage
}

///|
/// Destroy this buffer on the device.
pub fn GpuBuffer::destroy(self : GpuBuffer) -> Unit {
  self.device.executor.destroy_buffer(self.handle)
}

///|
/// Build a `BindingResource::Buffer` for this buffer.
pub fn GpuBuffer::as_binding(
  self : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> BindingResource {
  BindingResource::Buffer(buffer=self.handle, offset~, size~)
}

///|
/// Create a texture view for this texture.
pub fn GpuTexture::create_view(
  self : GpuTexture,
  desc? : TextureViewDescriptor,
) -> GpuTextureView raise GpuError {
  let handle = self.device.alloc_handle()
  self.device.executor.create_texture_view(handle, self.handle, desc)
  { device: self.device, handle, }
}

///|
/// Read back tightly packed RGBA8 pixels from this texture.
pub fn GpuTexture::read_rgba8(self : GpuTexture) -> Bytes raise GpuError {
  self.device.read_texture_rgba8(self)
}

///|
/// Begin an asynchronous readback of tightly packed RGBA8 pixels from this
/// texture at `mip_level` / `array_layer`.
pub fn GpuTexture::read_rgba8_begin(
  self : GpuTexture,
  mip_level~ : UInt32 = 0U,
  array_layer~ : UInt32 = 0U,
  width? : UInt32,
  height? : UInt32,
) -> GpuPendingRead raise GpuError {
  let w = width.unwrap_or(self.width)
  let h = height.unwrap_or(self.height)
  let id = self.device.alloc_handle()
  self.device.executor.read_texture_rgba8_begin(
    id,
    self.handle,
    mip_level,
    array_layer,
    w,
    h,
  )
  { device: self.device, id, }
}

///|
/// Asynchronously read back tightly packed RGBA8 pixels from this texture
/// (works identically on native and browser WebGPU).
pub async fn GpuTexture::read_rgba8_async(
  self : GpuTexture,
  mip_level~ : UInt32 = 0U,
  array_layer~ : UInt32 = 0U,
  width? : UInt32,
  height? : UInt32,
) -> Bytes raise GpuError {
  let pending = self.read_rgba8_begin(mip_level~, array_layer~, width?, height?)
  pending.wait()
}

///|
/// Return the texture width in texels.
pub fn GpuTexture::width(self : GpuTexture) -> UInt32 {
  self.width
}

///|
/// Return the texture height in texels.
pub fn GpuTexture::height(self : GpuTexture) -> UInt32 {
  self.height
}

///|
/// Return the depth (for 3D) or array layer count of this texture.
pub fn GpuTexture::depth_or_array_layers(self : GpuTexture) -> UInt32 {
  self.depth_or_array_layers
}

///|
/// Return the texture dimension (`D1`, `D2`, or `D3`).
pub fn GpuTexture::dimension(self : GpuTexture) -> TextureDimension {
  self.dimension
}

///|
/// Return the mip level count of this texture.
pub fn GpuTexture::mip_level_count(self : GpuTexture) -> UInt32 {
  self.mip_level_count
}

///|
/// Return the multisample count of this texture.
pub fn GpuTexture::sample_count(self : GpuTexture) -> UInt32 {
  self.sample_count
}

///|
/// Return the pixel format of this texture.
pub fn GpuTexture::format(self : GpuTexture) -> TextureFormat {
  self.format
}

///|
/// Return the `GPUTextureUsage` bitmask of this texture.
pub fn GpuTexture::usage(self : GpuTexture) -> UInt32 {
  self.usage
}

///|
/// Destroy this texture on the device.
pub fn GpuTexture::destroy(self : GpuTexture) -> Unit {
  self.device.executor.destroy_texture(self.handle)
}

///|
/// Release this texture view.
pub fn GpuTextureView::release(self : GpuTextureView) -> Unit {
  self.device.executor.release_view(self.handle)
}

///|
/// Build a `BindingResource::TextureView` for this view.
pub fn GpuTextureView::as_binding(self : GpuTextureView) -> BindingResource {
  BindingResource::TextureView(self.handle)
}

///|
/// Build a `BindingResource::StorageTextureView` for this view.
pub fn GpuTextureView::as_storage_binding(
  self : GpuTextureView,
) -> BindingResource {
  BindingResource::StorageTextureView(self.handle)
}

///|
/// Build a `BindingResource::Sampler` for this sampler.
pub fn GpuSampler::as_binding(self : GpuSampler) -> BindingResource {
  BindingResource::Sampler(self.handle)
}

///|
/// Release this sampler on the device.
pub fn GpuSampler::release(self : GpuSampler) -> Unit {
  self.device.executor.release_sampler(self.handle)
}

///|
/// Release this shader module on the device.
pub fn GpuShaderModule::release(self : GpuShaderModule) -> Unit {
  self.device.executor.release_shader(self.handle)
}

///|
/// Release this bind group layout on the device.
pub fn GpuBindGroupLayout::release(self : GpuBindGroupLayout) -> Unit {
  self.device.executor.release_bind_group_layout(self.handle)
}

///|
/// Release this pipeline layout on the device.
pub fn GpuPipelineLayout::release(self : GpuPipelineLayout) -> Unit {
  self.device.executor.release_pipeline_layout(self.handle)
}

///|
/// Release this bind group on the device.
pub fn GpuBindGroup::release(self : GpuBindGroup) -> Unit {
  self.device.executor.release_bind_group(self.handle)
}

///|
/// Query WGSL compilation diagnostics for this shader module.
pub fn GpuShaderModule::compilation_info(
  self : GpuShaderModule,
) -> Array[CompilationMessage] {
  self.device.executor.shader_compilation_info(self.handle)
}

///|
/// Query WGSL compilation diagnostics asynchronously on both native and browser WebGPU.
pub async fn GpuShaderModule::compilation_info_async(
  self : GpuShaderModule,
) -> Array[CompilationMessage] noraise {
  let id = self.device.alloc_handle()
  self.device.executor.shader_compilation_info_begin(id, self.handle)
  for _i = 0; _i < 100000; _i = _i + 1 {
    match self.device.executor.shader_compilation_info_poll(id) {
      Some(msgs) => return msgs
      None => yield_gpu_executor(self.device.executor)
    }
  }
  []
}

///|
/// Begin a render pass on this command encoder.
pub fn GpuCommandEncoder::begin_render_pass(
  self : GpuCommandEncoder,
  color_attachments : ArrayView[ColorAttachment?],
  depth_stencil_attachment? : DepthStencilAttachment,
  timestamp_writes? : TimestampWrites,
  occlusion_query_set? : GpuQuerySet,
  label? : String,
) -> GpuRenderPass raise GpuError {
  // Fast path: the common 1-attachment pass builds its array directly
  // instead of going through the generic `ArrayView::to_owned` copy.
  let color_attachments : Array[ColorAttachment?] = match color_attachments {
    [one] => [one]
    [] => []
    many => many.to_owned()
  }
  self.device.executor.begin_render_pass(self.handle, {
    label,
    color_attachments,
    depth_stencil_attachment,
    timestamp_writes,
    occlusion_query_set: occlusion_query_set.map(fn(q) { q.handle }),
  })
  { device: self.device, encoder: self.handle, }
}

///|
/// Begin a compute pass on this command encoder.
pub fn GpuCommandEncoder::begin_compute_pass(
  self : GpuCommandEncoder,
  timestamp_writes? : TimestampWrites,
  label? : String,
) -> GpuComputePass raise GpuError {
  self.device.executor.begin_compute_pass(self.handle, {
    label,
    timestamp_writes,
  })
  { device: self.device, encoder: self.handle, }
}

///|
/// Encode a buffer-to-buffer copy command.
pub fn GpuCommandEncoder::copy_buffer_to_buffer(
  self : GpuCommandEncoder,
  source : GpuBuffer,
  source_offset~ : UInt64 = 0UL,
  destination : GpuBuffer,
  destination_offset~ : UInt64 = 0UL,
  size~ : UInt64,
) -> Unit raise GpuError {
  self.device.executor.encode_copy(
    self.handle,
    BufferToBuffer(
      source=source.handle,
      source_offset~,
      destination=destination.handle,
      destination_offset~,
      size~,
    ),
  )
}

///|
/// Encode a buffer-to-texture copy command.
pub fn GpuCommandEncoder::copy_buffer_to_texture(
  self : GpuCommandEncoder,
  source : GpuBuffer,
  buffer_offset~ : UInt64 = 0UL,
  bytes_per_row? : UInt32,
  rows_per_image? : UInt32,
  destination : GpuTexture,
  mip_level~ : UInt32 = 0U,
  origin~ : (UInt32, UInt32) = (0U, 0U),
  origin_z~ : UInt32 = 0U,
  width? : UInt32,
  height? : UInt32,
  depth_or_array_layers~ : UInt32 = 1U,
  aspect~ : TextureAspect = All,
) -> Unit raise GpuError {
  self.device.executor.encode_copy(
    self.handle,
    BufferToTexture(
      buffer=source.handle,
      buffer_offset~,
      bytes_per_row~,
      rows_per_image~,
      texture=destination.handle,
      mip_level~,
      origin~,
      origin_z~,
      width=width.unwrap_or(destination.width),
      height=height.unwrap_or(destination.height),
      depth_or_array_layers~,
      aspect~,
    ),
  )
}

///|
/// Encode a texture-to-buffer copy command.
pub fn GpuCommandEncoder::copy_texture_to_buffer(
  self : GpuCommandEncoder,
  source : GpuTexture,
  mip_level~ : UInt32 = 0U,
  origin~ : (UInt32, UInt32) = (0U, 0U),
  origin_z~ : UInt32 = 0U,
  destination : GpuBuffer,
  buffer_offset~ : UInt64 = 0UL,
  bytes_per_row? : UInt32,
  rows_per_image? : UInt32,
  width? : UInt32,
  height? : UInt32,
  depth_or_array_layers~ : UInt32 = 1U,
  aspect~ : TextureAspect = All,
) -> Unit raise GpuError {
  self.device.executor.encode_copy(
    self.handle,
    TextureToBuffer(
      texture=source.handle,
      mip_level~,
      origin~,
      origin_z~,
      width=width.unwrap_or(source.width),
      height=height.unwrap_or(source.height),
      depth_or_array_layers~,
      aspect~,
      buffer=destination.handle,
      buffer_offset~,
      bytes_per_row~,
      rows_per_image~,
    ),
  )
}

///|
/// Encode a texture-to-texture copy command.
pub fn GpuCommandEncoder::copy_texture_to_texture(
  self : GpuCommandEncoder,
  source : GpuTexture,
  source_mip_level~ : UInt32 = 0U,
  source_origin~ : (UInt32, UInt32) = (0U, 0U),
  source_origin_z~ : UInt32 = 0U,
  destination : GpuTexture,
  destination_mip_level~ : UInt32 = 0U,
  destination_origin~ : (UInt32, UInt32) = (0U, 0U),
  destination_origin_z~ : UInt32 = 0U,
  width? : UInt32,
  height? : UInt32,
  depth_or_array_layers~ : UInt32 = 1U,
  aspect~ : TextureAspect = All,
) -> Unit raise GpuError {
  self.device.executor.encode_copy(
    self.handle,
    TextureToTexture(
      source=source.handle,
      source_mip_level~,
      source_origin~,
      source_origin_z~,
      destination=destination.handle,
      destination_mip_level~,
      destination_origin~,
      destination_origin_z~,
      width=width.unwrap_or(source.width),
      height=height.unwrap_or(source.height),
      depth_or_array_layers~,
      aspect~,
    ),
  )
}

///|
/// Encode a clear-buffer command.
pub fn GpuCommandEncoder::clear_buffer(
  self : GpuCommandEncoder,
  buffer : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Unit raise GpuError {
  self.device.executor.encode_copy(
    self.handle,
    ClearBuffer(buffer=buffer.handle, offset~, size~),
  )
}

///|
/// Resolve query results from `query_set` into `destination`.
pub fn GpuCommandEncoder::resolve_query_set(
  self : GpuCommandEncoder,
  query_set : GpuQuerySet,
  first_query~ : UInt32 = 0U,
  query_count~ : UInt32,
  destination : GpuBuffer,
  destination_offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  self.device.executor.resolve_query_set(
    self.handle,
    query_set.handle,
    first_query,
    query_count,
    destination.handle,
    destination_offset,
  )
}

///|
/// Push a labeled debug group on this command encoder.
pub fn GpuCommandEncoder::push_debug_group(
  self : GpuCommandEncoder,
  label : String,
) -> Unit raise GpuError {
  self.device.executor.encoder_debug_marker(self.handle, PushDebugGroup(label))
}

///|
/// Pop the current debug group on this command encoder.
pub fn GpuCommandEncoder::pop_debug_group(
  self : GpuCommandEncoder,
) -> Unit raise GpuError {
  self.device.executor.encoder_debug_marker(self.handle, PopDebugGroup)
}

///|
/// Insert a single debug marker on this command encoder.
pub fn GpuCommandEncoder::insert_debug_marker(
  self : GpuCommandEncoder,
  label : String,
) -> Unit raise GpuError {
  self.device.executor.encoder_debug_marker(
    self.handle,
    InsertDebugMarker(label),
  )
}

///|
/// Finish recording commands and produce a `GpuCommandBuffer`.
pub fn GpuCommandEncoder::finish(
  self : GpuCommandEncoder,
) -> GpuCommandBuffer raise GpuError {
  let cb = self.device.alloc_handle()
  self.device.executor.finish_encoder(self.handle, cb)
  { handle: cb, }
}

///|
/// Bind a render pipeline for subsequent draw commands.
pub fn GpuRenderPass::set_pipeline(
  self : GpuRenderPass,
  pipeline : GpuRenderPipeline,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    SetPipeline(pipeline.handle),
  )
}

///|
let empty_u32_offsets : Array[UInt32] = []

///|
/// Bind a bind group at slot `index`.
pub fn GpuRenderPass::set_bind_group(
  self : GpuRenderPass,
  index : UInt32,
  group : GpuBindGroup,
  dynamic_offsets~ : ArrayView[UInt32] = [],
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    SetBindGroup(
      index~,
      group=group.handle,
      dynamic_offsets=if dynamic_offsets.length() == 0 {
        empty_u32_offsets
      } else {
        dynamic_offsets.to_owned()
      },
    ),
  )
}

///|
/// Bind a vertex buffer at `slot`.
pub fn GpuRenderPass::set_vertex_buffer(
  self : GpuRenderPass,
  slot : UInt32,
  buffer : GpuBuffer,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    SetVertexBuffer(slot~, buffer=buffer.handle, offset~, size~),
  )
}

///|
/// Bind an index buffer.
pub fn GpuRenderPass::set_index_buffer(
  self : GpuRenderPass,
  buffer : GpuBuffer,
  format : IndexFormat,
  offset~ : UInt64 = 0UL,
  size? : UInt64,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    SetIndexBuffer(buffer=buffer.handle, format~, offset~, size~),
  )
}

///|
/// Set the render pass viewport.
pub fn GpuRenderPass::set_viewport(
  self : GpuRenderPass,
  x : Float,
  y : Float,
  width : Float,
  height : Float,
  min_depth~ : Float = 0.0,
  max_depth~ : Float = 1.0,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    SetViewport(x~, y~, width~, height~, min_depth~, max_depth~),
  )
}

///|
/// Set the render pass scissor rectangle.
pub fn GpuRenderPass::set_scissor_rect(
  self : GpuRenderPass,
  x : UInt32,
  y : UInt32,
  width : UInt32,
  height : UInt32,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    SetScissorRect(x~, y~, width~, height~),
  )
}

///|
/// Set the blend constant color.
pub fn GpuRenderPass::set_blend_constant(
  self : GpuRenderPass,
  color : Color,
) -> Unit raise GpuError {
  self.device.executor.render_command(self.encoder, SetBlendConstant(color))
}

///|
/// Set the stencil reference value.
pub fn GpuRenderPass::set_stencil_reference(
  self : GpuRenderPass,
  reference : UInt32,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    SetStencilReference(reference),
  )
}

///|
/// Record a non-indexed draw call.
pub fn GpuRenderPass::draw(
  self : GpuRenderPass,
  vertex_count : UInt32,
  instance_count~ : UInt32 = 1U,
  first_vertex~ : UInt32 = 0U,
  first_instance~ : UInt32 = 0U,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    Draw(vertex_count~, instance_count~, first_vertex~, first_instance~),
  )
}

///|
/// Record an indexed draw call.
pub fn GpuRenderPass::draw_indexed(
  self : GpuRenderPass,
  index_count : UInt32,
  instance_count~ : UInt32 = 1U,
  first_index~ : UInt32 = 0U,
  base_vertex~ : Int32 = 0,
  first_instance~ : UInt32 = 0U,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    DrawIndexed(
      index_count~,
      instance_count~,
      first_index~,
      base_vertex~,
      first_instance~,
    ),
  )
}

///|
/// Record an indirect non-indexed draw call from `indirect_buffer`.
pub fn GpuRenderPass::draw_indirect(
  self : GpuRenderPass,
  indirect_buffer : GpuBuffer,
  indirect_offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    DrawIndirect(
      buffer=indirect_buffer.handle,
      offset=indirect_offset,
      indexed=false,
    ),
  )
}

///|
/// Record an indirect indexed draw call from `indirect_buffer`.
pub fn GpuRenderPass::draw_indexed_indirect(
  self : GpuRenderPass,
  indirect_buffer : GpuBuffer,
  indirect_offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    DrawIndirect(
      buffer=indirect_buffer.handle,
      offset=indirect_offset,
      indexed=true,
    ),
  )
}

///|
/// Begin an occlusion query at `query_index` inside this render pass.
pub fn GpuRenderPass::begin_occlusion_query(
  self : GpuRenderPass,
  query_index : UInt32,
) -> Unit raise GpuError {
  self.device.executor.render_command(
    self.encoder,
    BeginOcclusionQuery(query_index),
  )
}

///|
/// End the active occlusion query in this render pass.
pub fn GpuRenderPass::end_occlusion_query(
  self : GpuRenderPass,
) -> Unit raise GpuError {
  self.device.executor.render_command(self.encoder, EndOcclusionQuery)
}

///|
/// Push a labeled debug group inside this render pass.
pub fn GpuRenderPass::push_debug_group(
  self : GpuRenderPass,
  label : String,
) -> Unit raise GpuError {
  self.device.executor.render_command(self.encoder, PushDebugGroup(label))
}

///|
/// Pop the active debug group inside this render pass.
pub fn GpuRenderPass::pop_debug_group(
  self : GpuRenderPass,
) -> Unit raise GpuError {
  self.device.executor.render_command(self.encoder, PopDebugGroup)
}

///|
/// Insert a debug marker inside this render pass.
pub fn GpuRenderPass::insert_debug_marker(
  self : GpuRenderPass,
  label : String,
) -> Unit raise GpuError {
  self.device.executor.render_command(self.encoder, InsertDebugMarker(label))
}

///|
/// Replay one or more pre-recorded `GpuRenderBundle`s inside this render pass.
pub fn GpuRenderPass::execute_bundles(
  self : GpuRenderPass,
  bundles : ArrayView[GpuRenderBundle],
) -> Unit raise GpuError {
  for bundle in bundles {
    for cmd in bundle.commands {
      self.device.executor.render_command(self.encoder, cmd)
    }
  }
}

///|
/// End this render pass.
pub fn GpuRenderPass::end(self : GpuRenderPass) -> Unit raise GpuError {
  self.device.executor.end_render_pass(self.encoder)
}

///|
/// Bind a compute pipeline for subsequent dispatches.
pub fn GpuComputePass::set_pipeline(
  self : GpuComputePass,
  pipeline : GpuComputePipeline,
) -> Unit raise GpuError {
  self.device.executor.compute_command(
    self.encoder,
    SetPipeline(pipeline.handle),
  )
}

///|
/// Bind a bind group at slot `index`.
pub fn GpuComputePass::set_bind_group(
  self : GpuComputePass,
  index : UInt32,
  group : GpuBindGroup,
  dynamic_offsets~ : ArrayView[UInt32] = [],
) -> Unit raise GpuError {
  self.device.executor.compute_command(
    self.encoder,
    SetBindGroup(
      index~,
      group=group.handle,
      dynamic_offsets=if dynamic_offsets.length() == 0 {
        empty_u32_offsets
      } else {
        dynamic_offsets.to_owned()
      },
    ),
  )
}

///|
/// Dispatch compute workgroups.
pub fn GpuComputePass::dispatch_workgroups(
  self : GpuComputePass,
  x : UInt32,
  y~ : UInt32 = 1U,
  z~ : UInt32 = 1U,
) -> Unit raise GpuError {
  self.device.executor.compute_command(
    self.encoder,
    DispatchWorkgroups(x~, y~, z~),
  )
}

///|
/// Dispatch compute workgroups indirectly from `indirect_buffer`.
pub fn GpuComputePass::dispatch_workgroups_indirect(
  self : GpuComputePass,
  indirect_buffer : GpuBuffer,
  indirect_offset~ : UInt64 = 0UL,
) -> Unit raise GpuError {
  self.device.executor.compute_command(
    self.encoder,
    DispatchWorkgroupsIndirect(
      buffer=indirect_buffer.handle,
      offset=indirect_offset,
    ),
  )
}

///|
/// Push a labeled debug group inside this compute pass.
pub fn GpuComputePass::push_debug_group(
  self : GpuComputePass,
  label : String,
) -> Unit raise GpuError {
  self.device.executor.compute_command(self.encoder, PushDebugGroup(label))
}

///|
/// Pop the active debug group inside this compute pass.
pub fn GpuComputePass::pop_debug_group(
  self : GpuComputePass,
) -> Unit raise GpuError {
  self.device.executor.compute_command(self.encoder, PopDebugGroup)
}

///|
/// Insert a debug marker inside this compute pass.
pub fn GpuComputePass::insert_debug_marker(
  self : GpuComputePass,
  label : String,
) -> Unit raise GpuError {
  self.device.executor.compute_command(self.encoder, InsertDebugMarker(label))
}

///|
/// End this compute pass.
pub fn GpuComputePass::end(self : GpuComputePass) -> Unit raise GpuError {
  self.device.executor.end_compute_pass(self.encoder)
}

///|
/// W3C-aligned canvas surface context bound to a UI node id and executor
/// region handle.
pub struct GpuCanvasContext {
  device : GpuDevice
  node_id : Int32
  region : UInt32
  mut width : UInt32
  mut height : UInt32
  mut format : TextureFormat
  mut usage : UInt32
  mut view_formats : Array[TextureFormat]
  mut generation : UInt32
  mut configured : Bool
  mut alpha_opaque : Bool
  mut preserve_drawing_buffer : Bool
  priv mut present_mode : PresentMode
}

///|
/// Allocate and configure a `GpuCanvasContext` bound to UI node `node_id`.
pub fn GpuDevice::get_canvas_context(
  self : GpuDevice,
  node_id : Int32,
  width~ : UInt32,
  height~ : UInt32,
  format? : TextureFormat,
  usage? : UInt32,
  view_formats? : ArrayView[TextureFormat],
) -> GpuCanvasContext raise GpuError {
  let resolved_format = match format {
    Some(f) => f
    None => self.preferred_surface_format(node_id)
  }
  let default_usage = TEXTURE_USAGE_RENDER_ATTACHMENT |
    TEXTURE_USAGE_COPY_SRC |
    TEXTURE_USAGE_COPY_DST |
    TEXTURE_USAGE_TEXTURE_BINDING
  let resolved_usage = usage.unwrap_or(default_usage)
  let resolved_view_formats = match view_formats {
    Some(vfs) => vfs.to_owned()
    None => []
  }
  let region = self.alloc_region()
  let ctx : GpuCanvasContext = {
    device: self,
    node_id,
    region,
    width,
    height,
    format: resolved_format,
    usage: resolved_usage,
    view_formats: resolved_view_formats,
    generation: 0U,
    configured: false,
    alpha_opaque: true,
    preserve_drawing_buffer: true,
    present_mode: AutoVsync,
  }
  ctx.configure(
    width~,
    height~,
    format=resolved_format,
    usage=resolved_usage,
    view_formats=resolved_view_formats,
  )
  ctx
}

///|
/// Reconfigure or resize the surface region backing this canvas context.
pub fn GpuCanvasContext::configure(
  self : GpuCanvasContext,
  width~ : UInt32,
  height~ : UInt32,
  format? : TextureFormat,
  usage? : UInt32,
  view_formats? : ArrayView[TextureFormat],
) -> Unit raise GpuError {
  ensure(
    width > 0U && height > 0U,
    "GpuCanvasContext dimensions must be nonzero",
  )
  let next_format = format.unwrap_or(self.format)
  let next_usage = usage.unwrap_or(self.usage)
  let next_view_formats = match view_formats {
    Some(vfs) => vfs.to_owned()
    None => self.view_formats
  }
  let next_gen = self.generation + 1U
  errdefer {
    self.configured = false
  }
  self.device.executor.region_allocate(self.region, {
    target: Surface(node_id=self.node_id),
    width,
    height,
    format: next_format,
    usage: next_usage,
    view_formats: next_view_formats,
    alpha_opaque: self.alpha_opaque,
    generation: next_gen,
  })
  self.device.executor.region_set_preserve_drawing_buffer(
    self.region,
    self.preserve_drawing_buffer,
  )
  self.device.executor.region_set_present_mode(self.region, self.present_mode)
  self.width = width
  self.height = height
  self.format = next_format
  self.usage = next_usage
  self.view_formats = next_view_formats
  self.generation = next_gen
  self.configured = true
}

///|
/// Acquire a `GpuTextureView` for the current frame's drawable texture
/// (equivalent to W3C `ctx.getCurrentTexture().createView(desc)`).
///
/// The view is valid for the current frame only: executors drop it at the
/// next `GpuContext::present_frame()`, so calling `.release()` on it is
/// optional (and idempotent after present).
pub fn GpuCanvasContext::get_current_texture_view(
  self : GpuCanvasContext,
  desc? : TextureViewDescriptor,
) -> GpuTextureView raise GpuError {
  ensure(self.configured, "GpuCanvasContext is unconfigured")
  let handle = self.device.alloc_handle()
  self.device.executor.acquire_surface_texture_view(handle, self.region, desc)
  { device: self.device, handle, }
}

///|
/// Unconfigure and release the surface region backing this canvas context.
pub fn GpuCanvasContext::unconfigure(self : GpuCanvasContext) -> Unit {
  if self.configured {
    self.configured = false
    self.device.executor.region_release(self.region)
  }
}

///|
/// Return the UI node id bound to this canvas context.
pub fn GpuCanvasContext::node_id(self : GpuCanvasContext) -> Int32 {
  self.node_id
}

///|
/// Return the executor region handle backing this canvas context.
pub fn GpuCanvasContext::region_handle(self : GpuCanvasContext) -> UInt32 {
  self.region
}

///|
/// Return the configured width in device pixels.
pub fn GpuCanvasContext::width(self : GpuCanvasContext) -> UInt32 {
  self.width
}

///|
/// Return the configured height in device pixels.
pub fn GpuCanvasContext::height(self : GpuCanvasContext) -> UInt32 {
  self.height
}

///|
/// Begin an asynchronous readback of tightly packed RGBA8 pixels from this
/// configured canvas surface region.
pub fn GpuCanvasContext::read_rgba8_begin(
  self : GpuCanvasContext,
) -> GpuPendingRead raise GpuError {
  ensure(self.configured, "GpuCanvasContext is unconfigured")
  let id = self.device.alloc_handle()
  self.device.executor.read_region_rgba8_begin(
    id,
    self.region,
    self.width,
    self.height,
  )
  { device: self.device, id, }
}

///|
/// Asynchronously read back tightly packed RGBA8 pixels from this configured
/// canvas surface region (works on both native surfaces and browser canvases).
pub async fn GpuCanvasContext::read_rgba8_async(
  self : GpuCanvasContext,
) -> Bytes raise GpuError {
  let pending = self.read_rgba8_begin()
  pending.wait()
}

///|
/// Return the configured texture format.
pub fn GpuCanvasContext::format(self : GpuCanvasContext) -> TextureFormat {
  self.format
}

///|
/// Return whether presented drawables are copied to a readback snapshot.
pub fn GpuCanvasContext::preserve_drawing_buffer(
  self : GpuCanvasContext,
) -> Bool {
  self.preserve_drawing_buffer
}

///|
/// Toggle whether presented frames are preserved in a readback snapshot.
/// Setting this to `false` avoids per-frame full-screen snapshot blits and
/// shadow VRAM textures during real-time 60/120fps rendering.
pub fn GpuCanvasContext::set_preserve_drawing_buffer(
  self : GpuCanvasContext,
  preserve : Bool,
) -> Unit {
  self.preserve_drawing_buffer = preserve
  if self.configured {
    self.device.executor.region_set_preserve_drawing_buffer(
      self.region,
      preserve,
    )
  }
}

///|
/// Return the configured presentation synchronization mode for this canvas.
pub fn GpuCanvasContext::present_mode(self : GpuCanvasContext) -> PresentMode {
  self.present_mode
}

///|
/// Set the presentation synchronization mode (`Fifo`, `FifoRelaxed`, `Mailbox`,
/// `Immediate`, or `AutoVsync`). Backends negotiate the closest supported mode
/// from hardware surface capabilities.
pub fn GpuCanvasContext::set_present_mode(
  self : GpuCanvasContext,
  mode : PresentMode,
) -> Unit {
  self.present_mode = mode
  if self.configured {
    self.device.executor.region_set_present_mode(self.region, mode)
  }
}

///|
/// Return whether this canvas surface composites with opaque alpha (`true`)
/// or premultiplied transparency (`false`).
pub fn GpuCanvasContext::alpha_opaque(self : GpuCanvasContext) -> Bool {
  self.alpha_opaque
}

///|
/// Set opaque vs premultiplied alpha compositing on this canvas surface,
/// reconfiguring immediately if already configured.
pub fn GpuCanvasContext::set_alpha_opaque(
  self : GpuCanvasContext,
  alpha_opaque : Bool,
) -> Unit raise GpuError {
  self.alpha_opaque = alpha_opaque
  if self.configured {
    self.configure(width=self.width, height=self.height)
  }
}

///|
/// Encode a slice of 32-bit IEEE floats into little-endian bytes in a single
/// allocation (suitable for vertex/uniform/storage buffer uploads).
pub fn f32_array_to_bytes(values : ArrayView[Float]) -> Bytes {
  let n = values.length()
  if n == 0 {
    return b""
  }
  let out = FixedArray::make(n * 4, b'\x00')
  for i = 0; i < n; i = i + 1 {
    let bits = values[i].reinterpret_as_uint()
    let base = i * 4
    out[base] = (bits & 0xFFU).to_byte()
    out[base + 1] = ((bits >> 8) & 0xFFU).to_byte()
    out[base + 2] = ((bits >> 16) & 0xFFU).to_byte()
    out[base + 3] = ((bits >> 24) & 0xFFU).to_byte()
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
/// Encode a slice of unsigned 32-bit integers into little-endian bytes.
pub fn u32_array_to_bytes(values : ArrayView[UInt32]) -> Bytes {
  let n = values.length()
  if n == 0 {
    return b""
  }
  let out = FixedArray::make(n * 4, b'\x00')
  for i = 0; i < n; i = i + 1 {
    let v = values[i]
    let base = i * 4
    out[base] = (v & 0xFFU).to_byte()
    out[base + 1] = ((v >> 8) & 0xFFU).to_byte()
    out[base + 2] = ((v >> 16) & 0xFFU).to_byte()
    out[base + 3] = ((v >> 24) & 0xFFU).to_byte()
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
/// Encode a slice of signed 32-bit integers into little-endian bytes.
pub fn i32_array_to_bytes(values : ArrayView[Int32]) -> Bytes {
  let n = values.length()
  if n == 0 {
    return b""
  }
  let out = FixedArray::make(n * 4, b'\x00')
  for i = 0; i < n; i = i + 1 {
    let v = values[i].reinterpret_as_uint()
    let base = i * 4
    out[base] = (v & 0xFFU).to_byte()
    out[base + 1] = ((v >> 8) & 0xFFU).to_byte()
    out[base + 2] = ((v >> 16) & 0xFFU).to_byte()
    out[base + 3] = ((v >> 24) & 0xFFU).to_byte()
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
/// Encode a slice of unsigned 16-bit integers into little-endian bytes
/// (suitable for `IndexFormat::Uint16` index buffers).
pub fn u16_array_to_bytes(values : ArrayView[UInt16]) -> Bytes {
  let n = values.length()
  if n == 0 {
    return b""
  }
  let out = FixedArray::make(n * 2, b'\x00')
  for i = 0; i < n; i = i + 1 {
    let v = values[i].to_uint()
    let base = i * 2
    out[base] = (v & 0xFFU).to_byte()
    out[base + 1] = ((v >> 8) & 0xFFU).to_byte()
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
/// Decode tightly packed little-endian 32-bit IEEE floats from `bytes`.
pub fn bytes_to_f32_array(bytes : BytesView) -> Array[Float] {
  let count = bytes.length() / 4
  Array::makei(count, fn(i) {
    let base = i * 4
    let bits = bytes[base].to_uint() |
      (bytes[base + 1].to_uint() << 8) |
      (bytes[base + 2].to_uint() << 16) |
      (bytes[base + 3].to_uint() << 24)
    Float::reinterpret_from_uint(bits)
  })
}

///|
/// Decode tightly packed little-endian unsigned 32-bit integers from `bytes`.
pub fn bytes_to_u32_array(bytes : BytesView) -> Array[UInt32] {
  let count = bytes.length() / 4
  Array::makei(count, fn(i) {
    let base = i * 4
    bytes[base].to_uint() |
    (bytes[base + 1].to_uint() << 8) |
    (bytes[base + 2].to_uint() << 16) |
    (bytes[base + 3].to_uint() << 24)
  })
}

///|
/// Decode tightly packed little-endian signed 32-bit integers from `bytes`.
pub fn bytes_to_i32_array(bytes : BytesView) -> Array[Int32] {
  let count = bytes.length() / 4
  Array::makei(count, fn(i) {
    let base = i * 4
    let bits = bytes[base].to_uint() |
      (bytes[base + 1].to_uint() << 8) |
      (bytes[base + 2].to_uint() << 16) |
      (bytes[base + 3].to_uint() << 24)
    bits.reinterpret_as_int()
  })
}
