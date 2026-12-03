///|
/// - **Overlay**: raii-async
/// A guest view. A view of a surface region names the region, not a texture:
/// the surface hands out a new texture every frame, so the native view is
/// made when the frame first uses it.
priv enum ViewSlot {
  Native(@webgpu.TextureView)
  SurfaceFrame(region~ : UInt32, desc~ : @gpu.TextureViewDescriptor?)
}

///|
/// The platform surface a region presents to.
priv struct RegionSurface {
  surface : @webgpu.Surface
  node_id : Int32
  /// The guest draws straight into the acquired texture. Otherwise the
  /// region renders offscreen and `end_frame` copies it in (a format the
  /// surface lacks, or a texture size other than the view's).
  mut direct : Bool
  /// `GPUTextureUsage` bits the surface's textures can have.
  mut usages : UInt64
  mut config : @webgpu.SurfaceConfiguration?
  /// The texture acquired this frame.
  mut current : @webgpu.Texture?
  /// Drawn into instead while the surface hands out no texture (an occluded
  /// window); the frame is not presented.
  mut stand_in : @webgpu.Texture?
  /// Last successful copy of a presented drawable, in the surface format.
  /// `readRegion*` serves this after present, when `current` is gone.
  mut snapshot : @webgpu.Texture?
  /// Cached snapshot dimensions & format to avoid 3 FFI calls per frame.
  mut snapshot_width : UInt32
  mut snapshot_height : UInt32
  mut snapshot_format : @webgpu.TextureFormat
  /// This frame draws into `stand_in`.
  mut skipping : Bool
  /// The last acquire handed out `stand_in`.
  mut occluded : Bool
  /// Suboptimal acquire requests a reconfigure on the next frame.
  mut needs_reconfigure : Bool
}

///|
priv struct RegionSlot {
  target : @gpu.RegionTarget
  mut width : UInt32
  mut height : UInt32
  mut format : @gpu.TextureFormat
  mut usage : UInt32
  mut view_formats : Array[@gpu.TextureFormat]
  mut alpha_opaque : Bool
  /// When `false`, `present_surface` skips full-screen snapshot copies.
  mut preserve_drawing_buffer : Bool
  /// Requested swapchain synchronization mode.
  mut present_mode : @gpu.PresentMode
  /// The offscreen texture; `None` for a direct surface region.
  mut texture : @webgpu.Texture?
  /// Cached view & bind group for `present_staged` blits of `texture`.
  mut blit_view : @webgpu.TextureView?
  mut blit_group : (@webgpu.BindGroup, UInt32, Bool)?
  mut surface : RegionSurface?
  /// The node's host takes pixels (`GpuSurfaceSource::Readback`).
  mut readback : Bool
  /// Drawn or copied into since the last `end_frame`.
  mut dirty : Bool
}

///|
priv struct MapSlot {
  mut staging : (@webgpu.Buffer, UInt64)?
  size : UInt64
  lead : UInt64
  len : UInt64
  /// 0 pending, 1 mapped, 2 failed.
  mut state : Int32
  mut bytes : Bytes?
  /// Callback tokens `[from, until)` of the pending `map_async`; unregistered
  /// by `map_read_cancel` so a cancelled read leaves no closure behind.
  mut cb_tokens : (UInt64, UInt64)
}

///|
/// The encoder being replayed between `begin_encoder` and `finish_encoder`.
priv struct Recording {
  encoder : @webgpu.CommandEncoder
  mut render : @webgpu.RenderPassEncoder?
  mut compute : @webgpu.ComputePassEncoder?
}

///|
/// A bind group that binds a surface region's view. The surface texture is
/// new every frame, so the group is rebuilt the first time a frame uses it.
priv struct SurfaceGroup {
  desc : @gpu.BindGroupDescriptor
  mut frame : UInt64
}

///|
/// gpu's [@gpu.GpuExecutor] over webgpu.h (wgpu-native). One instance,
/// adapter, device and queue; a native object per guest handle. Regions with
/// a node render into that node's platform surface (see `regions.mbt`).
struct WgpuExecutor {
  instance : @webgpu.Instance
  adapter : @webgpu.Adapter
  device : @webgpu.Device
  queue : @webgpu.Queue
  host : &@gpu.GpuSurfaceHost?
  facts : @gpu.DeviceFacts
  buffers : Map[UInt32, @webgpu.Buffer]
  textures : Map[UInt32, (@webgpu.Texture, @gpu.TextureFormat)]
  views : Map[UInt32, ViewSlot]
  /// The texture format of each view (decides depth/stencil read-only).
  view_formats : Map[UInt32, @gpu.TextureFormat]
  /// Views of a region texture: drawing through one marks the region dirty.
  view_regions : Map[UInt32, UInt32]
  /// Native views of surface textures, made this frame.
  frame_views : Map[UInt32, @webgpu.TextureView]
  /// Guest view handles acquired via `acquire_surface_texture_view` this
  /// frame; purged from `views` / `view_regions` / `view_formats` in
  /// `present_frame`.
  frame_view_handles : Array[UInt32]
  samplers : Map[UInt32, @webgpu.Sampler]
  shaders : Map[UInt32, @webgpu.ShaderModule]
  bind_group_layouts : Map[UInt32, @webgpu.BindGroupLayout]
  pipeline_layouts : Map[UInt32, @webgpu.PipelineLayout]
  bind_groups : Map[UInt32, @webgpu.BindGroup]
  surface_groups : Map[UInt32, SurfaceGroup]
  storage_group_regions : Map[UInt32, Array[UInt32]]
  render_pipelines : Map[UInt32, @webgpu.RenderPipeline]
  compute_pipelines : Map[UInt32, @webgpu.ComputePipeline]
  query_sets : Map[UInt32, @webgpu.QuerySet]
  command_buffers : Map[UInt32, @webgpu.CommandBuffer]
  regions : Map[UInt32, RegionSlot]
  maps : Map[UInt32, MapSlot]
  /// Bounded pool of idle `MAP_READ | COPY_DST` staging buffers `(buffer, capacity)`.
  staging_pool : Array[(@webgpu.Buffer, UInt64)]
  scope_reads : Map[UInt32, Array[@gpu.GpuErrorReport]]
  comp_reads : Map[UInt32, Array[@gpu.CompilationMessage]]
  /// Copy pipelines into a surface, by `"<format>/<opaque>"`.
  blits : Map[String, (@webgpu.RenderPipeline, @webgpu.BindGroupLayout)]
  recordings : Map[UInt32, Recording]
  /// Counts `end_frame`s; stamps surface bind groups.
  mut frame : UInt64
  /// Filled by the device's uncaptured-error callback.
  uncaptured : Array[@gpu.GpuErrorReport]
  /// Device-lost / uncaptured-error callback tokens of `device`.
  device_tokens : @webgpu.DeviceCallbackTokens
  submitted : Ref[UInt64]
  completed : Ref[UInt64]
  pending_work_done : Ref[Bool]
  mut released : Bool
}

///|
let pump_limit : Int32 = 1000000

///|
fn[T] gpu_fail(message : String) -> T raise @gpu.GpuError {
  raise @gpu.GpuError(message)
}

///|
fn parse_instance_backend(name : String) -> @webgpu.InstanceBackend? {
  match name.to_lower() {
    "dx12" | "d3d12" => Some(@webgpu.InstanceBackend::dx12())
    "vulkan" | "vk" => Some(@webgpu.InstanceBackend::vulkan())
    "metal" | "mtl" => Some(@webgpu.InstanceBackend::metal())
    "gl" | "gles" | "opengl" => Some(@webgpu.InstanceBackend::gl())
    "primary" => Some(@webgpu.InstanceBackend::primary())
    "all" => Some(@webgpu.InstanceBackend::all())
    _ => None
  }
}

///|
/// Instance, adapter, device and queue, created synchronously. The device
/// requests the adapter's spec features and limits; `host` resolves the
/// surface of a region created with a node id. Optional `backend` pins a
/// specific native backend (`"metal"`, `"vulkan"`, `"dx12"`, `"gl"`).
pub fn WgpuExecutor::new(
  host? : &@gpu.GpuSurfaceHost,
  backend? : String,
) -> WgpuExecutor raise @gpu.GpuError {
  let instance_opt = match backend.bind(parse_instance_backend) {
    Some(backends) =>
      @webgpu.create_instance(
        descriptor=@webgpu.InstanceDescriptor::new(next_in_chain=[
          InstanceExtras(@webgpu.InstanceExtras::new(backends~)),
        ]),
      )
    None => @webgpu.create_instance()
  }
  guard instance_opt is Some(instance) else { gpu_fail("wgpu: no instance") }
  let probe_surface : @webgpu.Surface? = match host {
    Some(h) => {
      let src = match h.gpu_surface_source(1) {
        Some(s) => Some(s)
        None => h.gpu_surface_source(0)
      }
      match src {
        Some(s) => create_surface_on_instance(instance, s)
        None => None
      }
    }
    None => None
  }
  let high_perf_opts = @webgpu.RequestAdapterOptions::new(
    power_preference=HighPerformance,
    compatible_surface=probe_surface,
  )
  let adapter = match instance.request_adapter_sync(options=high_perf_opts) {
    Ok(adapter) => adapter
    Err(_) => {
      let fallback_opts = @webgpu.RequestAdapterOptions::new(
        power_preference=HighPerformance,
      )
      match instance.request_adapter_sync(options=fallback_opts) {
        Ok(adapter) => adapter
        Err(_) =>
          match instance.request_adapter_sync() {
            Ok(adapter) => adapter
            Err(message) => {
              if probe_surface is Some(s) {
                s.release()
              }
              instance.release()
              gpu_fail("wgpu: no adapter: \{message}")
            }
          }
      }
    }
  }
  if probe_surface is Some(s) {
    s.release()
  }
  let adapter_features = adapter.get_features().features
  let adapter_limits = adapter.get_limits()
  let uncaptured : Array[@gpu.GpuErrorReport] = []
  let on_error = fn(_device : @webgpu.Device?, kind, message) {
    if error_kind(kind) is Some(kind) {
      uncaptured.push({ kind, message, })
    }
  }
  // `request_device_sync_tokens` unregisters every callback of a failed or
  // timed-out request, and returns exactly this device's tokens on success.
  let (device, device_tokens) = match
    adapter.request_device_sync_tokens(
      instance,
      descriptor=@webgpu.DeviceDescriptor::new(
        label="webgpu guest",
        required_features=spec_features(adapter_features),
        required_limits=adapter_limits,
        uncaptured_error_callback_info=Some(on_error),
      ),
    ) {
    Ok(pair) => pair
    Err(_) =>
      match
        adapter.request_device_sync_tokens(
          instance,
          descriptor=@webgpu.DeviceDescriptor::new(
            label="webgpu guest",
            uncaptured_error_callback_info=Some(on_error),
          ),
        ) {
        Ok(pair) => pair
        Err(message) => {
          adapter.release()
          instance.release()
          gpu_fail("wgpu: no device: \{message}")
        }
      }
  }
  guard device.get_queue() is Some(queue) else {
    device_tokens.unregister()
    device.release()
    adapter.release()
    instance.release()
    gpu_fail("wgpu: no queue")
  }
  let defaults = @gpu.GpuLimits::default()
  let limits = device.get_limits().map(gpu_limits).unwrap_or(defaults)
  let info = adapter.get_info()
  let facts : @gpu.DeviceFacts = {
    backend: info
    .map(fn(i) { backend_name(i.backend_type) })
    .unwrap_or("unknown"),
    features: feature_names(device.get_features().features),
    limits,
    adapter_features: feature_names(adapter_features),
    adapter_limits: adapter_limits.map(gpu_limits).unwrap_or(defaults),
    adapter_info: match info {
      Some(i) =>
        {
          vendor: i.vendor_id.to_string(),
          architecture: i.architecture,
          device: i.device_id.to_string(),
          description: i.description,
          subgroup_min_size: i.subgroup_min_size,
          subgroup_max_size: i.subgroup_max_size,
        }
      None =>
        {
          vendor: "0",
          architecture: "",
          device: "0",
          description: "",
          subgroup_min_size: 0,
          subgroup_max_size: 0,
        }
    },
    wgsl_language_features: wgsl_language_feature_names(
      instance.get_wgsl_language_features().features,
    ),
  }
  {
    instance,
    adapter,
    device,
    queue,
    host,
    facts,
    buffers: {},
    textures: {},
    views: {},
    view_formats: {},
    view_regions: {},
    frame_views: {},
    frame_view_handles: [],
    samplers: {},
    shaders: {},
    bind_group_layouts: {},
    pipeline_layouts: {},
    bind_groups: {},
    surface_groups: {},
    storage_group_regions: {},
    render_pipelines: {},
    compute_pipelines: {},
    query_sets: {},
    command_buffers: {},
    regions: {},
    maps: {},
    staging_pool: [],
    scope_reads: {},
    comp_reads: {},
    blits: {},
    recordings: {},
    frame: 0,
    uncaptured,
    device_tokens,
    submitted: { val: 0, },
    completed: { val: 0, },
    pending_work_done: { val: false, },
    released: false,
  }
}

///|
/// Pop one error scope, pumping the instance until its callback fires.
fn WgpuExecutor::pop_scope(self : WgpuExecutor) -> @gpu.GpuErrorReport? {
  let cell : Ref[(@webgpu.ErrorType, String)?] = { val: None, }
  let mark = @webgpu.cb_token_mark()
  let _ = self.device.pop_error_scope(fn(_, kind, message) {
    cell.val = Some((kind, message))
  })
  let until = @webgpu.cb_token_mark()
  // A timed-out pop must not leave its closure in the callback registry.
  defer (if cell.val is None { @webgpu.cb_unregister_tokens(mark, until) })
  for i = 0; cell.val is None && i < pump_limit; i = i + 1 {
    self.instance.process_events()
  }
  match cell.val {
    Some((kind, message)) =>
      match error_kind(kind) {
        Some(kind) => Some({ kind, message, })
        None => None
      }
    None => None
  }
}

///|
fn[T] lookup(
  map : Map[UInt32, T],
  handle : UInt32,
  what : String,
) -> T raise @gpu.GpuError {
  match map.get(handle) {
    Some(value) => value
    None => gpu_fail("wgpu: no \{what} \{handle}")
  }
}

///|
fn[T] created(value : T?, what : String) -> T raise @gpu.GpuError {
  match value {
    Some(value) => value
    None => gpu_fail("wgpu: \{what} returned no object")
  }
}

///|
/// Submit one command encoder now (readbacks and surface copies).
fn WgpuExecutor::submit_encoder(
  self : WgpuExecutor,
  encoder : @webgpu.CommandEncoder,
) -> Unit raise @gpu.GpuError {
  defer encoder.release()
  let buffer = created(encoder.finish_unlabeled(), "CommandEncoder::finish")
  defer buffer.release()
  self.queue.submit_one(buffer)
}

///|
const STAGING_POOL_MAX_ENTRIES : Int32 = 8

///|
const STAGING_POOL_MAX_BYTES : UInt64 = 16777216UL

///|
fn staging_bucket_size(size : UInt64) -> UInt64 {
  if size <= 256UL {
    return 256UL
  }
  if size > STAGING_POOL_MAX_BYTES {
    return size
  }
  let mut cap = 256UL
  while cap < size {
    cap = cap << 1
  }
  cap
}

///|
fn WgpuExecutor::staging_buffer(
  self : WgpuExecutor,
  size : UInt64,
  label : String,
) -> @webgpu.Buffer raise @gpu.GpuError {
  created(
    self.device.create_buffer(
      @webgpu.BufferDescriptor::new(
        label~,
        usage=@webgpu.BufferUsage::map_read() | @webgpu.BufferUsage::copy_dst(),
        size~,
      ),
    ),
    "create_buffer",
  )
}

///|
/// Acquire an idle `MAP_READ | COPY_DST` staging buffer of at least `size`
/// bytes from the bounded pool, or allocate a fresh bucketed buffer.
fn WgpuExecutor::acquire_staging_buffer(
  self : WgpuExecutor,
  size : UInt64,
  label : String,
) -> (@webgpu.Buffer, UInt64) raise @gpu.GpuError {
  let bucket = staging_bucket_size(size)
  let max_fit = bucket << 1
  let mut best_idx = -1
  let mut best_cap = 0xFFFF_FFFF_FFFF_FFFFUL
  for i = 0; i < self.staging_pool.length(); i = i + 1 {
    let (_, cap) = self.staging_pool[i]
    if cap >= size && cap <= max_fit && cap < best_cap {
      best_idx = i
      best_cap = cap
    }
  }
  if best_idx >= 0 {
    return self.staging_pool.remove(best_idx)
  }
  let alloc_size = if size <= STAGING_POOL_MAX_BYTES { bucket } else { size }
  (self.staging_buffer(alloc_size, label), alloc_size)
}

///|
/// Return an unmapped staging buffer to the bounded pool, or destroy it when
/// over budget or when the executor is shutting down.
fn WgpuExecutor::recycle_staging_buffer(
  self : WgpuExecutor,
  buf : @webgpu.Buffer,
  cap : UInt64,
) -> Unit {
  if !self.released &&
    cap <= STAGING_POOL_MAX_BYTES &&
    self.staging_pool.length() < STAGING_POOL_MAX_ENTRIES {
    self.staging_pool.push((buf, cap))
  } else {
    buf.destroy()
    buf.release()
  }
}

///|
/// Blocking copy of `height` rows of `texture` from row `y` at `mip_level`/`z`,
/// tightly packed.
fn WgpuExecutor::read_rows_at(
  self : WgpuExecutor,
  texture : @webgpu.Texture,
  mip_level : UInt32,
  z : UInt32,
  y : UInt32,
  width : UInt32,
  height : UInt32,
  bpp : UInt32,
) -> Bytes raise @gpu.GpuError {
  let row = width * bpp
  let padded = (row + 255) / 256 * 256
  let size = padded.to_uint64() * height.to_uint64()
  let (staging, cap) = self.acquire_staging_buffer(size, "webgpu readback")
  let mut recyclable = false
  defer (if recyclable {
    self.recycle_staging_buffer(staging, cap)
  } else {
    staging.destroy()
    staging.release()
  })
  let encoder = created(
    self.device.create_command_encoder_unlabeled(),
    "create_command_encoder",
  )
  encoder.copy_texture_to_buffer(
    @webgpu.TexelCopyTextureInfo::new(
      texture~,
      mip_level~,
      origin=@webgpu.Origin3D::new(y~, z~),
      aspect=All,
    ),
    @webgpu.TexelCopyBufferInfo::new(
      buffer=staging,
      layout=@webgpu.TexelCopyBufferLayout::new(
        bytes_per_row=padded,
        rows_per_image=height,
      ),
    ),
    @webgpu.Extent3D::new(width~, height~),
  )
  self.submit_encoder(encoder)
  match
    staging.map_read_rows_sync(
      self.device,
      map_size=size,
      src_pitch=padded,
      dst_row_len=row,
      rows=height,
    ) {
    Ok(bytes) => {
      recyclable = true
      bytes
    }
    Err(message) => gpu_fail("texture readback: \{message}")
  }
}

///|
/// Blocking copy of `height` rows of `texture` from row `y`, tightly packed.
fn WgpuExecutor::read_rows(
  self : WgpuExecutor,
  texture : @webgpu.Texture,
  y : UInt32,
  width : UInt32,
  height : UInt32,
  bpp : UInt32,
) -> Bytes raise @gpu.GpuError {
  self.read_rows_at(texture, 0U, 0U, y, width, height, bpp)
}

///|
/// The texture a copy names: a guest texture, or a region's (>= REGION_HANDLE_BASE).
fn WgpuExecutor::copy_texture(
  self : WgpuExecutor,
  handle : UInt32,
  destination : Bool,
) -> @webgpu.Texture raise @gpu.GpuError {
  if handle < @gpu.REGION_HANDLE_BASE {
    return lookup(self.textures, handle, "texture").0
  }
  let slot = lookup(self.regions, handle, "region")
  if destination {
    slot.dirty = true
  }
  self.frame_texture(slot)
}

///|
/// The native view a guest view handle names this frame.
fn WgpuExecutor::resolve_view(
  self : WgpuExecutor,
  view : UInt32,
  drawn : Bool,
) -> @webgpu.TextureView raise @gpu.GpuError {
  if drawn && self.view_regions.get(view) is Some(region) {
    if self.regions.get(region) is Some(slot) {
      slot.dirty = true
    }
  }
  match lookup(self.views, view, "texture view") {
    Native(native) => native
    SurfaceFrame(region~, desc~) => {
      if self.frame_views.get(view) is Some(native) {
        return native
      }
      let slot = lookup(self.regions, region, "region")
      let texture = self.frame_texture(slot)
      let native = created(
        texture.create_view(descriptor?=view_descriptor(desc)),
        "Texture::create_view",
      )
      self.frame_views[view] = native
      native
    }
  }
}

///|
/// A message with no source location (line 0) reports null location fields.
fn compilation_message(
  m : @webgpu.CompilationMessage,
) -> @gpu.CompilationMessage {
  let at = fn(v : UInt64) -> UInt64? {
    if m.line_num == 0 {
      None
    } else {
      Some(v)
    }
  }
  {
    message: m.message,
    type_: match m.type_ {
      Warning => Warning
      Info => Info
      _ => Error
    },
    line_num: at(m.line_num),
    line_pos: at(m.line_pos),
    offset: at(m.offset),
    length: at(m.length),
  }
}

///|
fn WgpuExecutor::build_bind_group(
  self : WgpuExecutor,
  desc : @gpu.BindGroupDescriptor,
) -> @webgpu.BindGroup raise @gpu.GpuError {
  let entries = []
  for entry in desc.entries {
    let native = match entry.resource {
      Buffer(buffer~, offset~, size~) =>
        @webgpu.BindGroupEntry::new(
          binding=entry.binding,
          buffer=Some(lookup(self.buffers, buffer, "buffer")),
          offset~,
          size=size.unwrap_or(@webgpu.whole_size),
        )
      TextureView(view) =>
        @webgpu.BindGroupEntry::new(
          binding=entry.binding,
          texture_view=Some(self.resolve_view(view, false)),
        )
      StorageTextureView(view) =>
        @webgpu.BindGroupEntry::new(
          binding=entry.binding,
          texture_view=Some(self.resolve_view(view, true)),
        )
      Sampler(sampler) =>
        @webgpu.BindGroupEntry::new(
          binding=entry.binding,
          sampler=Some(lookup(self.samplers, sampler, "sampler")),
        )
    }
    entries.push(native)
  }
  created(
    self.device.create_bind_group(
      @webgpu.BindGroupDescriptor::new(
        label=label_of(desc.label),
        layout=lookup(self.bind_group_layouts, desc.layout, "bind group layout"),
        entries~,
      ),
    ),
    "create_bind_group",
  )
}

///|
/// The native group for a pass; a surface group made in an earlier frame is
/// rebuilt over this frame's texture.
fn WgpuExecutor::bind_group(
  self : WgpuExecutor,
  handle : UInt32,
) -> @webgpu.BindGroup raise @gpu.GpuError {
  if self.storage_group_regions.get(handle) is Some(regions) {
    for region in regions {
      if self.regions.get(region) is Some(slot) {
        slot.dirty = true
      }
    }
  }
  let native = lookup(self.bind_groups, handle, "bind group")
  match self.surface_groups.get(handle) {
    Some(group) if group.frame != self.frame => {
      let rebuilt = self.build_bind_group(group.desc)
      native.release()
      self.bind_groups[handle] = rebuilt
      group.frame = self.frame
      rebuilt
    }
    _ => native
  }
}
