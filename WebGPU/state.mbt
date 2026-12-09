///|
/// - **Overlay**: raii-async
/// Core guest WebGPU resource state tables and validation tracking.
struct BufferRecord {
  size : UInt64
  /// After the MAP_* translation; what the native buffer was created with.
  usage : UInt32
}

///|
struct TextureRecord {
  width : UInt32
  height : UInt32
  format : TextureFormat
  usage : UInt32
  view_formats : Array[TextureFormat]
  /// The cached default view (a guest asks for it every frame).
  mut view_handle : UInt32?
}

///|
struct ViewRecord {
  /// The format of the texture the view is of, which decides the
  /// depth/stencil aspects an attachment has.
  texture_format : TextureFormat
}

///|
struct PipelineRecord {
  layout : UInt32
}

///|
struct QuerySetRecord {
  type_ : QueryType
  count : UInt32
}

///|
struct BundleRecord {
  commands : Array[PassCommand]
}

///|
priv struct RenderPassRecord {
  label : String?
  color_attachments : Array[ColorAttachment?]
  depth_stencil_attachment : DepthStencilAttachment?
  timestamp_writes : TimestampWrites?
  occlusion_query_set : UInt32?
  mut finished : Bool
  commands : Array[PassCommand]
}

///|
priv struct ComputePassRecord {
  label : String?
  timestamp_writes : TimestampWrites?
  mut finished : Bool
  commands : Array[PassCommand]
}

///|
/// One numbered operation of an encoder. The index in `EncoderRecord::ops`
/// is the pass handle a guest holds, and the kind is checked on use.
priv enum EncodedOp {
  CopyOp(CopyCommand)
  RenderOp(RenderPassRecord)
  ComputeOp(ComputePassRecord)
  ResolveOp(ResolveQuerySetRequest)
  /// A debug marker on the encoder itself.
  MarkerOp(PassCommand)
}

///|
struct EncoderRecord {
  label : String?
  ops : Array[EncodedOp]
}

///|
struct PendingMap {
  lead : UInt64
  size : UInt64
}

///|
/// A region: a canvas the guest draws into and the compositor samples.
pub struct RegionRecord {
  target : RegionTarget
  /// Layout units the texture stands for.
  mut logical : (UInt32, UInt32)
  /// Texture size in device pixels.
  mut pixel : (UInt32, UInt32)
  mut format : TextureFormat
  mut usage : UInt32
  /// The guest's `viewFormats` (without the sRGB twin).
  mut view_formats : Array[TextureFormat]
  mut alpha_opaque : Bool
  mut generation : UInt32
  mut view_handle : UInt32?
}

///|
pub fn RegionRecord::target(self : RegionRecord) -> RegionTarget {
  self.target
}

///|
pub fn RegionRecord::logical_size(self : RegionRecord) -> (UInt32, UInt32) {
  self.logical
}

///|
pub fn RegionRecord::pixel_size(self : RegionRecord) -> (UInt32, UInt32) {
  self.pixel
}

///|
pub fn RegionRecord::format(self : RegionRecord) -> TextureFormat {
  self.format
}

///|
pub fn RegionRecord::usage(self : RegionRecord) -> UInt32 {
  self.usage
}

///|
pub fn RegionRecord::generation(self : RegionRecord) -> UInt32 {
  self.generation
}

///|
pub fn RegionRecord::alpha_opaque(self : RegionRecord) -> Bool {
  self.alpha_opaque
}

///|
/// One guest's WebGPU objects. Handle tables are sized like webgpu.rs: they
/// are handle maps, not device limits, and an ordinary app keeps thousands of
/// pipelines.
pub struct GpuState {
  mut facts : DeviceFacts?
  /// Device pixels per logical unit.
  mut density : UInt32
  regions : Map[UInt32, RegionRecord]
  mut next_region : UInt32
  mut region_generation : UInt32
  shaders : HandleTable[ShaderEntryPoints]
  /// A pipeline layout's bind group layout handles (`getBindGroupLayout`).
  layouts : HandleTable[Array[UInt32]]
  bind_group_layouts : HandleTable[Unit]
  bind_groups : HandleTable[Unit]
  textures : HandleTable[TextureRecord]
  samplers : HandleTable[Unit]
  pipelines : HandleTable[PipelineRecord]
  compute_pipelines : HandleTable[PipelineRecord]
  bundles : HandleTable[BundleRecord]
  query_sets : HandleTable[QuerySetRecord]
  views : HandleTable[ViewRecord]
  encoders : HandleTable[EncoderRecord]
  encoder_summaries : Array[String]
  buffers : HandleTable[BufferRecord]
  command_buffers : HandleTable[Unit]
  /// `queue.submit` only appends here; the frame boundary submits.
  deferred : Array[UInt32]
  /// Uncaptured errors, oldest first, at most GUEST_ERROR_LIMIT.
  guest_errors : Array[GpuErrorReport]
  mut submit_serial : UInt64
  mut flushed_serial : UInt64
  mut completed_serial : UInt64
  pending_maps : HandleTable[PendingMap]
  /// The format new regions start in and `getPreferredCanvasFormat()` reports.
  mut canvas_format : TextureFormat
}

///|
pub fn GpuState::new(density~ : UInt32 = 1) -> GpuState {
  {
    facts: None,
    density: if density == 0 {
      1
    } else {
      density
    },
    regions: {},
    next_region: REGION_HANDLE_BASE,
    region_generation: 0,
    shaders: HandleTable::new("shader module", 8192),
    layouts: HandleTable::new("pipeline layout", 8192),
    bind_group_layouts: HandleTable::new("bind group layout", 4096),
    bind_groups: HandleTable::new("bind group", 65536),
    textures: HandleTable::new("GPU texture", 4096),
    samplers: HandleTable::new("sampler", 4096),
    pipelines: HandleTable::new("render pipeline", 8192),
    compute_pipelines: HandleTable::new("compute pipeline", 4096),
    bundles: HandleTable::new("render bundle", 8192),
    query_sets: HandleTable::new("query set", 1024),
    views: HandleTable::new("texture view", 65536),
    encoders: HandleTable::new("command encoder", 4096),
    encoder_summaries: [],
    buffers: HandleTable::new("GPU buffer", 65536),
    command_buffers: HandleTable::new("command buffer", 4096),
    deferred: [],
    guest_errors: [],
    submit_serial: 0,
    flushed_serial: 0,
    completed_serial: 0,
    pending_maps: HandleTable::new("pending map", 256),
    canvas_format: region_format,
  }
}

///|
/// The preferred canvas format: a backend whose surfaces take another format
/// than [region_format] (Metal: bgra8unorm) reports that one.
pub fn GpuState::set_canvas_format(
  self : GpuState,
  format : TextureFormat,
) -> Unit raise GpuError {
  if !format.is_canvas_format() {
    raise GpuError("\{format.name()} is not a canvas format")
  }
  self.canvas_format = format
}

///|
/// Device pixels per layout point. Node-bound regions are resized to
/// `logical × density` now, so a Retina backing scale that arrives after
/// `createRegion` still matches the view's drawable. Offscreen regions keep
/// their covering texture until the next layout resize (bucketed).
pub fn[E : GpuExecutor] GpuState::set_density(
  self : GpuState,
  executor : E,
  density : UInt32,
) -> Unit {
  let next : UInt32 = if density == 0 { 1 } else { density }
  if next == self.density {
    return
  }
  self.density = next
  for handle in self.region_handles() {
    guard self.regions.get(handle) is Some(region) else { continue }
    guard region.target is Surface(_) else { continue }
    let (width, height) = region.logical
    self.resize_region(executor, handle, width, height) catch {
      _ => ()
    }
  }
}

///|
/// Command buffers waiting for the frame boundary.
pub fn GpuState::deferred_count(self : GpuState) -> Int32 {
  self.deferred.length()
}

///|
pub fn GpuState::region(self : GpuState, handle : UInt32) -> RegionRecord? {
  self.regions.get(handle)
}

///|
/// Live region handles, ascending.
pub fn GpuState::region_handles(self : GpuState) -> Array[UInt32] {
  let handles = self.regions.keys().collect()
  handles.sort()
  handles
}

///|
fn[E : GpuExecutor] GpuState::device_facts(
  self : GpuState,
  executor : E,
) -> DeviceFacts {
  match self.facts {
    Some(facts) => facts
    None => {
      let facts = executor.device_facts()
      self.facts = Some(facts)
      facts
    }
  }
}

///|
fn[E : GpuExecutor] GpuState::limits(
  self : GpuState,
  executor : E,
) -> GpuLimits {
  self.device_facts(executor).limits
}

///|
/// Submit the command buffers recorded since the last flush. Called at the
/// frame boundary, and before a destroy or region resize: the native object
/// may still be named by a deferred buffer.
pub fn[E : GpuExecutor] GpuState::submit_pending(
  self : GpuState,
  executor : E,
) -> Unit {
  if self.deferred.is_empty() {
    return
  }
  let buffers = self.deferred.copy()
  self.deferred.clear()
  executor.queue_submit(buffers, self.submit_serial)
  self.flushed_serial = self.submit_serial
}

///|
/// The frame boundary's GPU half: submit the deferred work and collect the
/// errors it raised so `takeErrors` reports them.
pub fn[E : GpuExecutor] GpuState::flush_deferred(
  self : GpuState,
  executor : E,
) -> Unit {
  self.submit_pending(executor)
  executor.poll()
  self.collect_uncaptured(executor)
}

///|
fn[E : GpuExecutor] GpuState::collect_uncaptured(
  self : GpuState,
  executor : E,
) -> Unit {
  for report in executor.take_uncaptured_errors() {
    self.push_guest_error(report)
  }
}

///|
pub fn GpuState::push_guest_error(
  self : GpuState,
  report : GpuErrorReport,
) -> Unit {
  if self.guest_errors.length() >= GUEST_ERROR_LIMIT {
    self.guest_errors.remove(0) |> ignore
  }
  self.guest_errors.push(report)
}

// ---- regions ---------------------------------------------------------------

///|
/// Device-pixel size to allocate for a region that has to grow: small
/// textures stay exact; a window-sized one rounds up to the next 64, and adds
/// 64 when already aligned, so a drag fits for that many pixels.
pub fn bucket_region_px(px : UInt32) -> UInt32 {
  if px <= 128 {
    return px
  }
  let grid = 64U
  let rounded = (px + grid - 1) / grid * grid
  if rounded == px {
    if px > 0xffffffff - grid {
      0xffffffff
    } else {
      px + grid
    }
  } else {
    rounded
  }
}

///|
/// Usage the region texture is created with: always drawable, readable and
/// sampleable; STORAGE_BINDING etc. from the configuration.
fn region_usage(requested : UInt32) -> UInt32 {
  let extra = requested &
    (
      TEXTURE_STORAGE_BINDING |
      TEXTURE_BINDING |
      TEXTURE_COPY_DST |
      TEXTURE_RENDER_ATTACHMENT
    )
  TEXTURE_RENDER_ATTACHMENT |
  TEXTURE_COPY_SRC |
  TEXTURE_COPY_DST |
  TEXTURE_BINDING |
  extra
}

///|
/// The guest's view formats plus the unorm twin of an sRGB canvas format.
fn region_view_formats(
  format : TextureFormat,
  guest : Array[TextureFormat],
) -> Array[TextureFormat] {
  let formats = guest.copy()
  let twin : TextureFormat? = match format {
    RGBA8UnormSrgb => Some(RGBA8Unorm)
    BGRA8UnormSrgb => Some(BGRA8Unorm)
    _ => None
  }
  if twin is Some(twin) && !formats.contains(twin) {
    formats.push(twin)
  }
  formats
}

///|
fn[E : GpuExecutor] GpuState::region_pixels(
  self : GpuState,
  executor : E,
  logical : (UInt32, UInt32),
) -> (UInt32, UInt32) {
  let max = self.limits(executor).max_texture_dimension_2d.to_uint64()
  let max = if max == 0 { 1UL } else { max }
  let density = self.density.to_uint64()
  let scale = fn(n : UInt32) {
    let px = n.to_uint64() * density
    (if px < max { px } else { max }).to_uint()
  }
  (scale(logical.0), scale(logical.1))
}

///|
fn[E : GpuExecutor] GpuState::allocate_region(
  self : GpuState,
  executor : E,
  handle : UInt32,
  region : RegionRecord,
) -> Unit raise GpuError {
  ensure(
    region.logical.0 > 0 && region.logical.1 > 0,
    "GPU region dimensions must be nonzero",
  )
  region.pixel = self.region_pixels(executor, region.logical)
  self.region_generation = self.region_generation + 1
  region.generation = self.region_generation
  region.view_handle = None
  executor.region_allocate(handle, {
    target: region.target,
    width: region.pixel.0,
    height: region.pixel.1,
    format: region.format,
    usage: region.usage,
    view_formats: region_view_formats(region.format, region.view_formats),
    alpha_opaque: region.alpha_opaque,
    generation: region.generation,
  })
}

///|
fn GpuState::region_record(
  self : GpuState,
  handle : UInt32,
) -> RegionRecord raise GpuError {
  match self.regions.get(handle) {
    Some(region) => region
    None => fail("unknown GPU region handle \{handle}")
  }
}

///|
pub fn[E : GpuExecutor] GpuState::create_region(
  self : GpuState,
  executor : E,
  width : UInt32,
  height : UInt32,
  node_id~ : Int32? = None,
) -> UInt32 raise GpuError {
  if !(self.regions.length() < REGION_SLOT_LIMIT) {
    raise GpuError("GPU region limit (\{REGION_SLOT_LIMIT}) reached")
  }
  let handle = self.next_region
  ensure(handle != 0xffffffff, "GPU region handle space exhausted")
  self.next_region = handle + 1
  let region = {
    target: match node_id {
      Some(node_id) => Surface(node_id~)
      None => Offscreen
    },
    logical: (width, height),
    pixel: (0, 0),
    format: self.canvas_format,
    usage: region_usage(TEXTURE_RENDER_ATTACHMENT),
    view_formats: [],
    alpha_opaque: false,
    generation: 0,
    view_handle: None,
  }
  self.allocate_region(executor, handle, region)
  self.regions[handle] = region
  handle
}

///|
/// Replace the region's texture. The previous frame's draw may still be
/// deferred, so it is submitted first; a view of the old texture is retired.
fn[E : GpuExecutor] GpuState::replace_region(
  self : GpuState,
  executor : E,
  handle : UInt32,
  region : RegionRecord,
) -> Unit raise GpuError {
  self.submit_pending(executor)
  if region.view_handle is Some(view) {
    if self.views.contains(view) {
      self.views.remove(view) |> ignore
      executor.release_view(view)
    }
  }
  region.view_handle = None
  self.allocate_region(executor, handle, region)
}

///|
/// A surface region takes the box exactly: the platform surface is the
/// view's drawable, and a texture of another size is copied in each frame.
/// An offscreen region keeps a texture that already covers the box unless
/// more than half of it would be waste; a growing one is bucketed.
pub fn[E : GpuExecutor] GpuState::resize_region(
  self : GpuState,
  executor : E,
  handle : UInt32,
  width : UInt32,
  height : UInt32,
) -> Unit raise GpuError {
  let region = self.region_record(handle)
  let requested = self.region_pixels(executor, (width, height))
  let current = region.pixel
  if region.target is Surface(_) {
    if requested != current || region.logical != (width, height) {
      region.logical = (width, height)
      self.replace_region(executor, handle, region)
    }
    return
  }
  let covers = requested.0 <= current.0 && requested.1 <= current.1
  let waste = current.0.to_uint64() > requested.0.to_uint64() * 2 ||
    current.1.to_uint64() > requested.1.to_uint64() * 2
  if covers && !waste {
    return
  }
  let density = self.density.to_uint64()
  let max = self.limits(executor).max_texture_dimension_2d.to_uint64()
  let max = if max == 0 { 1UL } else { max }
  let logical = fn(px : UInt32) {
    let units = (bucket_region_px(px).to_uint64() + density - 1) / density
    let units = if units < max { units } else { max }
    if units == 0 {
      1U
    } else {
      units.to_uint()
    }
  }
  region.logical = (logical(requested.0), logical(requested.1))
  self.replace_region(executor, handle, region)
}

///|
/// Rebuild the region for a canvas `configure`; the size stays the layout's.
pub fn[E : GpuExecutor] GpuState::configure_region(
  self : GpuState,
  executor : E,
  request : ConfigureRegionRequest,
) -> Unit raise GpuError {
  let region = self.region_record(request.handle)
  region.format = request.format
  region.usage = region_usage(request.usage)
  region.view_formats = request.view_formats
  region.alpha_opaque = request.alpha_opaque
  self.replace_region(executor, request.handle, region)
}

///|
pub fn[E : GpuExecutor] GpuState::destroy_region(
  self : GpuState,
  executor : E,
  handle : UInt32,
) -> Unit raise GpuError {
  self.submit_pending(executor)
  let region = self.region_record(handle)
  self.regions.remove(handle)
  if region.view_handle is Some(view) && self.views.contains(view) {
    self.views.remove(view) |> ignore
    executor.release_view(view)
  }
  executor.region_release(handle)
}

///|
/// A view a guest can attach. The default view is cached until the texture
/// is replaced; a descriptor makes a distinct, uncached view.
fn[E : GpuExecutor] GpuState::region_view(
  self : GpuState,
  executor : E,
  handle : UInt32,
  descriptor : TextureViewDescriptor?,
) -> UInt32 raise GpuError {
  let region = self.region_record(handle)
  if descriptor is None && region.view_handle is Some(existing) {
    return existing
  }
  if descriptor is Some({ format: Some(format), .. }) {
    if !(format == region.format || region.view_formats.contains(format)) {
      raise GpuError(
        "region view format \{format.name()} is not the canvas format and not in viewFormats",
      )
    }
  }
  let view = self.views.insert({ texture_format: region.format, })
  errdefer self.views.discard(view)
  executor.create_region_view(view, handle, descriptor)
  if descriptor is None {
    region.view_handle = Some(view)
  }
  view
}
