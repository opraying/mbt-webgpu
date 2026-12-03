///|
/// - **Overlay**: higher-order
/// `GPUSupportedLimits`, the members webgpu.rs reported (`webgpu_limits_json`),
/// as `WGPULimits` fields. `maxBindGroupsPlusVertexBuffers` and
/// `maxInterStageShaderComponents` are derived when encoded.
#derive(Eq, Debug)
pub(all) struct GpuLimits {
  max_texture_dimension_1d : UInt32
  max_texture_dimension_2d : UInt32
  max_texture_dimension_3d : UInt32
  max_texture_array_layers : UInt32
  max_bind_groups : UInt32
  max_bindings_per_bind_group : UInt32
  max_dynamic_uniform_buffers_per_pipeline_layout : UInt32
  max_dynamic_storage_buffers_per_pipeline_layout : UInt32
  max_sampled_textures_per_shader_stage : UInt32
  max_samplers_per_shader_stage : UInt32
  max_storage_buffers_per_shader_stage : UInt32
  max_storage_textures_per_shader_stage : UInt32
  max_uniform_buffers_per_shader_stage : UInt32
  max_uniform_buffer_binding_size : UInt64
  max_storage_buffer_binding_size : UInt64
  min_uniform_buffer_offset_alignment : UInt32
  min_storage_buffer_offset_alignment : UInt32
  max_vertex_buffers : UInt32
  max_buffer_size : UInt64
  max_vertex_attributes : UInt32
  max_vertex_buffer_array_stride : UInt32
  max_inter_stage_shader_variables : UInt32
  max_color_attachments : UInt32
  max_color_attachment_bytes_per_sample : UInt32
  max_compute_workgroup_storage_size : UInt32
  max_compute_invocations_per_workgroup : UInt32
  max_compute_workgroup_size_x : UInt32
  max_compute_workgroup_size_y : UInt32
  max_compute_workgroup_size_z : UInt32
  max_compute_workgroups_per_dimension : UInt32
}

///|
/// The WebGPU spec defaults (webgpu.ts `DEFAULT_LIMITS`).
pub fn GpuLimits::default() -> GpuLimits {
  {
    max_texture_dimension_1d: 8192,
    max_texture_dimension_2d: 8192,
    max_texture_dimension_3d: 2048,
    max_texture_array_layers: 256,
    max_bind_groups: 4,
    max_bindings_per_bind_group: 1000,
    max_dynamic_uniform_buffers_per_pipeline_layout: 8,
    max_dynamic_storage_buffers_per_pipeline_layout: 4,
    max_sampled_textures_per_shader_stage: 16,
    max_samplers_per_shader_stage: 16,
    max_storage_buffers_per_shader_stage: 8,
    max_storage_textures_per_shader_stage: 4,
    max_uniform_buffers_per_shader_stage: 12,
    max_uniform_buffer_binding_size: 65536,
    max_storage_buffer_binding_size: 134217728,
    min_uniform_buffer_offset_alignment: 256,
    min_storage_buffer_offset_alignment: 256,
    max_vertex_buffers: 8,
    max_buffer_size: 268435456,
    max_vertex_attributes: 16,
    max_vertex_buffer_array_stride: 2048,
    max_inter_stage_shader_variables: 16,
    max_color_attachments: 8,
    max_color_attachment_bytes_per_sample: 32,
    max_compute_workgroup_storage_size: 16384,
    max_compute_invocations_per_workgroup: 256,
    max_compute_workgroup_size_x: 256,
    max_compute_workgroup_size_y: 256,
    max_compute_workgroup_size_z: 64,
    max_compute_workgroups_per_dimension: 65535,
  }
}

///|
/// `GPUAdapterInfo`. `vendor` / `device` are the PCI ids as decimal strings.
#derive(Eq, Debug)
pub(all) struct AdapterInfo {
  vendor : String
  architecture : String
  device : String
  description : String
  subgroup_min_size : UInt32
  subgroup_max_size : UInt32
}

///|
/// What `probe` with `facts` reports: the shared device's features and
/// limits, and the adapter's for diagnostics.
#derive(Eq, Debug)
pub(all) struct DeviceFacts {
  /// `metal`, `vulkan`, `dx12`, `gl`, `webgpu` or `unknown`.
  backend : String
  /// WebGPU feature names (`timestamp-query`, ...).
  features : Array[String]
  limits : GpuLimits
  adapter_features : Array[String]
  adapter_limits : GpuLimits
  adapter_info : AdapterInfo
  wgsl_language_features : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) enum CompilationMessageType {
  Error
  Warning
  Info
}

///|
#derive(Eq, Debug)
pub(all) struct CompilationMessage {
  message : String
  type_ : CompilationMessageType
  line_num : UInt64?
  line_pos : UInt64?
  offset : UInt64?
  length : UInt64?
}

///|
/// A `mapReadBegin` in flight. `Ready` carries the staged range exactly as
/// the executor copied it (aligned offset, padded size).
#derive(Eq, Debug)
pub(all) enum MapReadStatus {
  Pending
  Ready(Bytes)
  Failed
}

///|
/// Where a region's pixels go (§5): the platform surface of a `gpuSurface`
/// node, or an offscreen texture (tests, readback).
#derive(Eq, Debug)
pub(all) enum RegionTarget {
  Surface(node_id~ : Int32)
  Offscreen
}

///|
/// The texture a region needs, in device pixels. `view_formats` already
/// carries the sRGB format's unorm twin, which the sample copy reads as
/// storage.
#derive(Eq, Debug)
pub(all) struct RegionAllocation {
  target : RegionTarget
  width : UInt32
  height : UInt32
  format : TextureFormat
  /// `GPUTextureUsage` bits, always with RENDER_ATTACHMENT, COPY_SRC,
  /// COPY_DST and TEXTURE_BINDING.
  usage : UInt32
  view_formats : Array[TextureFormat]
  /// `alphaMode: "opaque"`: the compositor samples alpha as 1.
  alpha_opaque : Bool
  /// Bumped whenever a texture is replaced.
  generation : UInt32
}

///|
/// `createBuffer` after validation. MAP_READ became COPY_SRC and MAP_WRITE
/// became COPY_DST: the guest stages mappings in JS, the native buffer is
/// never mapped itself.
#derive(Eq, Debug)
pub(all) struct BufferDescriptor {
  label : String?
  size : UInt64
  usage : UInt32
}

///|
#derive(Eq, Debug)
pub(all) struct FragmentStage {
  shader : UInt32
  entry_point : String
  targets : Array[ColorTargetState?]
}

///|
/// `createRenderPipeline` with entry points resolved from the modules.
#derive(Eq, Debug)
pub(all) struct RenderPipelineDescriptor {
  label : String?
  layout : UInt32
  vertex_module : UInt32
  vertex_entry_point : String
  vertex_buffers : Array[VertexBufferLayout]
  fragment : FragmentStage?
  primitive : PrimitiveState
  depth_stencil : DepthStencilState?
  multisample : MultisampleState
}

///|
#derive(Eq, Debug)
pub(all) struct ComputePipelineDescriptor {
  label : String?
  layout : UInt32
  shader : UInt32
  entry_point : String
}

///|
/// A recorded render pass at replay. Depth/stencil ops for an aspect the
/// view's texture format lacks are already dropped.
#derive(Eq, Debug)
pub(all) struct RenderPassDescriptor {
  label : String?
  color_attachments : Array[ColorAttachment?]
  depth_stencil_attachment : DepthStencilAttachment?
  timestamp_writes : TimestampWrites?
  occlusion_query_set : UInt32?
}

///|
#derive(Eq, Debug)
pub(all) struct ComputePassDescriptor {
  label : String?
  timestamp_writes : TimestampWrites?
}

///|
/// The backend calls the dispatcher needs; a webgpu.h implementation maps
/// each to one or a few `wgpu*` calls. Every object is named by the handle
/// the dispatcher allocated, so the executor keeps `handle -> native object`
/// maps and never allocates guest ids. Texture handles in copies and
/// `read_texture_rgba8` may name a region (>= REGION_HANDLE_BASE).
///
/// Encoding is deferred: a guest pass is recorded by the dispatcher and
/// replayed into the executor at `encoderFinish`, in recorded order, between
/// `begin_encoder` and `finish_encoder`. `queue_submit` runs only at the
/// frame boundary (or before a destroy that would free in-flight work).
pub(open) trait GpuExecutor {
  fn device_facts(Self) -> DeviceFacts
  /// Push validation, out-of-memory and internal error scopes around one op.
  fn begin_error_scope(Self) -> Unit
  /// Pop them; the errors the op raised, innermost scope first.
  fn end_error_scope(Self) -> Array[GpuErrorReport]
  /// Begin popping the most recent error scope asynchronously; `id` names the pending result.
  fn pop_error_scope_begin(Self, id : UInt32) -> Unit
  /// Poll a pending asynchronous error scope pop; `None` while pending, `Some(errors)` when resolved.
  fn pop_error_scope_poll(Self, id : UInt32) -> Array[GpuErrorReport]?
  /// Non-blocking device poll: runs completion and error callbacks.
  fn poll(Self) -> Unit
  /// Schedule `on_done` once GPU/host microtasks have progressed one step.
  fn wait_async(Self, on_done : () -> Unit) -> Unit
  /// Errors no scope caught since the last call, oldest first.
  fn take_uncaptured_errors(Self) -> Array[GpuErrorReport]

  // Regions.
  fn region_allocate(Self, region : UInt32, desc : RegionAllocation) -> Unit raise GpuError
  fn region_release(Self, region : UInt32) -> Unit
  fn create_region_view(
    Self,
    view : UInt32,
    region : UInt32,
    desc : TextureViewDescriptor?,
  ) -> Unit raise GpuError
  /// Tightly packed RGBA8 rows, converted from the canvas format the way the
  /// compositor samples it.
  fn read_region_rgba8(Self, region : UInt32, width : UInt32, height : UInt32) -> Bytes raise GpuError
  /// Begin an asynchronous readback of tightly packed RGBA8 rows from `region`;
  /// poll completion via `map_read_poll(id)` / `map_read_cancel(id)`.
  fn read_region_rgba8_begin(
    Self,
    id : UInt32,
    region : UInt32,
    width : UInt32,
    height : UInt32,
  ) -> Unit raise GpuError
  /// One texel in the texture's own byte order.
  fn read_region_pixel(Self, region : UInt32, x : UInt32, y : UInt32) -> Bytes raise GpuError

  // Resources.
  fn create_shader(Self, handle : UInt32, label : String?, code : String) -> Unit raise GpuError
  fn shader_compilation_info(Self, handle : UInt32) -> Array[CompilationMessage]
  /// Begin querying WGSL compilation diagnostics asynchronously; `id` names the pending result.
  fn shader_compilation_info_begin(Self, id : UInt32, handle : UInt32) -> Unit
  /// Poll pending shader compilation diagnostics; `None` while pending.
  fn shader_compilation_info_poll(Self, id : UInt32) -> Array[
    CompilationMessage,
  ]?
  fn create_bind_group_layout(
    Self,
    handle : UInt32,
    desc : BindGroupLayoutDescriptor,
  ) -> Unit raise GpuError
  fn create_pipeline_layout(
    Self,
    handle : UInt32,
    desc : PipelineLayoutDescriptor,
  ) -> Unit raise GpuError
  fn create_bind_group(Self, handle : UInt32, desc : BindGroupDescriptor) -> Unit raise GpuError
  fn create_render_pipeline(
    Self,
    handle : UInt32,
    desc : RenderPipelineDescriptor,
  ) -> Unit raise GpuError
  /// Reflect the bind group layout at `index` from a render pipeline into `layout_handle`.
  fn render_pipeline_bind_group_layout(
    Self,
    pipeline : UInt32,
    index : UInt32,
    layout_handle : UInt32,
  ) -> Unit raise GpuError
  fn create_compute_pipeline(
    Self,
    handle : UInt32,
    desc : ComputePipelineDescriptor,
  ) -> Unit raise GpuError
  /// Reflect the bind group layout at `index` from a compute pipeline into `layout_handle`.
  fn compute_pipeline_bind_group_layout(
    Self,
    pipeline : UInt32,
    index : UInt32,
    layout_handle : UInt32,
  ) -> Unit raise GpuError
  fn create_buffer(Self, handle : UInt32, desc : BufferDescriptor) -> Unit raise GpuError
  fn write_buffer(Self, handle : UInt32, offset : UInt64, data : BytesView) -> Unit raise GpuError
  /// Blocking read of an aligned range (offset and size multiples of 4).
  fn read_buffer(Self, handle : UInt32, offset : UInt64, size : UInt64) -> Bytes raise GpuError
  /// Start a non-blocking copy-and-map of an aligned range; `id` names it.
  fn map_read_begin(
    Self,
    id : UInt32,
    buffer : UInt32,
    offset : UInt64,
    size : UInt64,
  ) -> Unit raise GpuError
  fn map_read_poll(Self, id : UInt32) -> MapReadStatus
  /// Drop the staging copy of `id`, finished or not.
  fn map_read_cancel(Self, id : UInt32) -> Unit
  fn destroy_buffer(Self, handle : UInt32) -> Unit
  fn create_texture(Self, handle : UInt32, desc : CreateTextureRequest) -> Unit raise GpuError
  fn create_texture_view(
    Self,
    view : UInt32,
    texture : UInt32,
    desc : TextureViewDescriptor?,
  ) -> Unit raise GpuError
  fn release_view(Self, view : UInt32) -> Unit
  fn destroy_texture(Self, handle : UInt32) -> Unit
  /// `queue.writeTexture` with the guest's (possibly unaligned) row pitch.
  fn write_texture(Self, desc : WriteTextureRequest, data : BytesView) -> Unit raise GpuError
  fn read_texture_rgba8(Self, texture : UInt32, width : UInt32, height : UInt32) -> Bytes raise GpuError
  /// Begin an asynchronous readback of tightly packed RGBA8 rows from `texture` at `mip_level` / `array_layer`;
  /// poll completion via `map_read_poll(id)` / `map_read_cancel(id)`.
  fn read_texture_rgba8_begin(
    Self,
    id : UInt32,
    texture : UInt32,
    mip_level : UInt32,
    array_layer : UInt32,
    width : UInt32,
    height : UInt32,
  ) -> Unit raise GpuError
  fn create_sampler(Self, handle : UInt32, desc : SamplerDescriptor) -> Unit raise GpuError
  fn create_query_set(Self, handle : UInt32, desc : QuerySetDescriptor) -> Unit raise GpuError
  /// Destroy a query set previously created by `create_query_set`.
  fn destroy_query_set(Self, handle : UInt32) -> Unit

  // Encoding (replay of one recorded encoder).
  fn begin_encoder(Self, encoder : UInt32, label : String?) -> Unit raise GpuError
  fn encode_copy(Self, encoder : UInt32, copy : CopyCommand) -> Unit raise GpuError
  fn begin_render_pass(Self, encoder : UInt32, desc : RenderPassDescriptor) -> Unit raise GpuError
  /// Never `End` or `ExecuteBundles`: bundles are expanded in place.
  fn render_command(Self, encoder : UInt32, command : PassCommand) -> Unit raise GpuError
  fn end_render_pass(Self, encoder : UInt32) -> Unit raise GpuError
  fn begin_compute_pass(Self, encoder : UInt32, desc : ComputePassDescriptor) -> Unit raise GpuError
  fn compute_command(Self, encoder : UInt32, command : PassCommand) -> Unit raise GpuError
  fn end_compute_pass(Self, encoder : UInt32) -> Unit raise GpuError
  fn resolve_query_set(
    Self,
    encoder : UInt32,
    query_set : UInt32,
    first_query : UInt32,
    query_count : UInt32,
    destination : UInt32,
    destination_offset : UInt64,
  ) -> Unit raise GpuError
  /// `PushDebugGroup` / `PopDebugGroup` / `InsertDebugMarker` on the encoder.
  fn encoder_debug_marker(Self, encoder : UInt32, marker : PassCommand) -> Unit raise GpuError
  fn finish_encoder(Self, encoder : UInt32, command_buffer : UInt32) -> Unit raise GpuError

  // Queue.
  /// One real submission of the frame's deferred command buffers. `serial`
  /// is the last guest submit they cover; `completed_serial` reaches it when
  /// the GPU finishes.
  fn queue_submit(Self, command_buffers : Array[UInt32], serial : UInt64) -> Unit
  fn completed_serial(Self) -> UInt64
  /// Present all configured surface regions at the frame boundary.
  fn present_frame(Self) -> Unit

  // Optional lifecycle & surface controls (default no-op for external executors).
  /// Release a shader module previously created by `create_shader`.
  fn release_shader(Self, handle : UInt32) -> Unit = _
  /// Release a sampler previously created by `create_sampler`.
  fn release_sampler(Self, handle : UInt32) -> Unit = _
  /// Release a bind group layout previously created by `create_bind_group_layout` or pipeline reflection.
  fn release_bind_group_layout(Self, handle : UInt32) -> Unit = _
  /// Release a pipeline layout previously created by `create_pipeline_layout`.
  fn release_pipeline_layout(Self, handle : UInt32) -> Unit = _
  /// Release a bind group previously created by `create_bind_group`.
  fn release_bind_group(Self, handle : UInt32) -> Unit = _
  /// Release a render pipeline previously created by `create_render_pipeline`.
  fn release_render_pipeline(Self, handle : UInt32) -> Unit = _
  /// Release a compute pipeline previously created by `create_compute_pipeline`.
  fn release_compute_pipeline(Self, handle : UInt32) -> Unit = _
  /// Toggle whether a surface region preserves presented frames in a readback snapshot.
  fn region_set_preserve_drawing_buffer(Self, region : UInt32, preserve : Bool) -> Unit = _
  /// Query hardware swapchain capabilities for a platform surface node.
  fn surface_capabilities(Self, node_id : Int32) -> SurfaceCapabilities = _
  /// Configure the presentation synchronization mode for a surface region.
  fn region_set_present_mode(Self, region : UInt32, mode : PresentMode) -> Unit = _
  /// Acquire the current frame's swapchain view of `region` into `view`
  /// (`GpuCanvasContext::get_current_texture_view`). Executors that track
  /// per-frame views purge them in `present_frame`; the default forwards to
  /// `create_region_view`.
  fn acquire_surface_texture_view(
    Self,
    view : UInt32,
    region : UInt32,
    desc : TextureViewDescriptor?,
  ) -> Unit raise GpuError = _
}

///|
impl GpuExecutor with fn release_shader(_self, _handle) {
  ()
}

///|
impl GpuExecutor with fn release_sampler(_self, _handle) {
  ()
}

///|
impl GpuExecutor with fn release_bind_group_layout(_self, _handle) {
  ()
}

///|
impl GpuExecutor with fn release_pipeline_layout(_self, _handle) {
  ()
}

///|
impl GpuExecutor with fn release_bind_group(_self, _handle) {
  ()
}

///|
impl GpuExecutor with fn release_render_pipeline(_self, _handle) {
  ()
}

///|
impl GpuExecutor with fn release_compute_pipeline(_self, _handle) {
  ()
}

///|
impl GpuExecutor with fn region_set_preserve_drawing_buffer(
  _self,
  _region,
  _preserve,
) {
  ()
}

///|
impl GpuExecutor with fn surface_capabilities(_self, _node_id) {
  {
    formats: [BGRA8Unorm, RGBA8Unorm],
    present_modes: [AutoVsync, Fifo],
    alpha_opaque_supported: true,
    alpha_premultiplied_supported: true,
    usages: TEXTURE_USAGE_RENDER_ATTACHMENT | TEXTURE_USAGE_COPY_SRC,
  }
}

///|
impl GpuExecutor with fn region_set_present_mode(_self, _region, _mode) {
  ()
}

///|
impl GpuExecutor with fn acquire_surface_texture_view(self, view, region, desc) {
  self.create_region_view(view, region, desc)
}
