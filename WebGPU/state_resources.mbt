///|
/// - **Overlay**: raii-async
/// Buffer, texture, view, and sampler lifecycle state helpers.
// ---- textures --------------------------------------------------------------

///|
/// A texture a guest can name: its own, or a region's.
fn GpuState::texture_info(
  self : GpuState,
  handle : UInt32,
) -> (UInt32, UInt32, UInt32, TextureFormat) raise GpuError {
  if self.textures.items.get(handle) is Some(texture) {
    return (texture.width, texture.height, texture.usage, texture.format)
  }
  match self.regions.get(handle) {
    Some(region) =>
      (region.pixel.0, region.pixel.1, region.usage, region.format)
    None => fail("unknown GPU texture handle \{handle}")
  }
}

///|
fn texture_usage_name(usage : UInt32) -> String {
  match usage {
    TEXTURE_COPY_SRC => "COPY_SRC"
    TEXTURE_COPY_DST => "COPY_DST"
    TEXTURE_BINDING => "TEXTURE_BINDING"
    TEXTURE_STORAGE_BINDING => "STORAGE_BINDING"
    _ => "RENDER_ATTACHMENT"
  }
}

///|
fn GpuState::check_texture_copy(
  self : GpuState,
  handle : UInt32,
  usage : UInt32,
  what : String,
  origin : (UInt32, UInt32),
  width : UInt32,
  height : UInt32,
) -> Unit raise GpuError {
  let (w, h, texture_usage, _) = self.texture_info(handle)
  if !((texture_usage & usage) == usage) {
    raise GpuError(
      "\{what}: GPU texture \{handle} was not created with \{texture_usage_name(usage)}",
    )
  }
  if !(width > 0 && height > 0) {
    raise GpuError("\{what}: copy size must be nonzero")
  }
  if !(origin.0.to_uint64() + width.to_uint64() <= w.to_uint64() &&
    origin.1.to_uint64() + height.to_uint64() <= h.to_uint64()) {
    raise GpuError(
      "\{what}: \{width}x\{height} at (\{origin.0}, \{origin.1}) exceeds texture \{handle} (\{w}, \{h})",
    )
  }
}

///|
/// A multi-row copy needs a row pitch that is a multiple of 256.
fn check_rows_layout(
  bytes_per_row : UInt32?,
  height : UInt32,
  what : String,
) -> Unit raise GpuError {
  match bytes_per_row {
    None =>
      if !(height == 1) {
        raise GpuError("\{what}: a \{height}-row copy needs bytesPerRow")
      }
    Some(bytes) =>
      if !(bytes % 256 == 0) {
        raise GpuError(
          "\{what}: bytesPerRow \{bytes} must be a multiple of 256",
        )
      }
  }
}

///|
fn[E : GpuExecutor] GpuState::create_texture(
  self : GpuState,
  executor : E,
  request : CreateTextureRequest,
) -> UInt32 raise GpuError {
  let depth = if request.depth_or_array_layers == 0 {
    1U
  } else {
    request.depth_or_array_layers
  }
  ensure(
    request.width > 0 && request.height > 0,
    "GPU texture size must be nonzero",
  )
  let limits = self.limits(executor)
  let at_least_one = fn(n : UInt32) { if n == 0 { 1U } else { n } }
  let max_edge = at_least_one(
    match request.dimension {
      D1 => limits.max_texture_dimension_1d
      D2 => limits.max_texture_dimension_2d
      D3 => limits.max_texture_dimension_3d
    },
  )
  let max_depth = match request.dimension {
    D2 => at_least_one(limits.max_texture_array_layers)
    _ => max_edge
  }
  if !(request.width <= max_edge &&
    request.height <= max_edge &&
    depth <= max_depth) {
    raise GpuError(
      "GPU texture \{request.width}x\{request.height}x\{depth} exceeds the device limit (\{max_edge})",
    )
  }
  let usage = request.usage & TEXTURE_KNOWN_BITS
  ensure(usage != 0, "GPU texture needs at least one usage flag")
  let desc = {
    ..request,
    depth_or_array_layers: depth,
    mip_level_count: at_least_one(request.mip_level_count),
    sample_count: at_least_one(request.sample_count),
    usage,
  }
  let handle = self.textures.insert({
    width: request.width,
    height: request.height,
    format: request.format,
    usage,
    view_formats: request.view_formats,
    view_handle: None,
  })
  errdefer self.textures.discard(handle)
  executor.create_texture(handle, desc)
  handle
}

///|
fn[E : GpuExecutor] GpuState::texture_view(
  self : GpuState,
  executor : E,
  texture : UInt32,
  descriptor : TextureViewDescriptor?,
) -> UInt32 raise GpuError {
  let entry = self.textures.get(texture)
  if descriptor is None && entry.view_handle is Some(existing) {
    return existing
  }
  if descriptor is Some({ format: Some(format), .. }) {
    if !(format == entry.format || entry.view_formats.contains(format)) {
      raise GpuError(
        "texture view format \{format.name()} was not listed in the texture's viewFormats",
      )
    }
  }
  let view = self.views.insert({ texture_format: entry.format, })
  errdefer self.views.discard(view)
  executor.create_texture_view(view, texture, descriptor)
  if descriptor is None {
    entry.view_handle = Some(view)
  }
  view
}

///|
fn[E : GpuExecutor] GpuState::destroy_texture(
  self : GpuState,
  executor : E,
  texture : UInt32,
) -> Unit raise GpuError {
  self.submit_pending(executor)
  let entry = self.textures.remove(texture)
  if entry.view_handle is Some(view) && self.views.contains(view) {
    self.views.remove(view) |> ignore
    executor.release_view(view)
  }
  executor.destroy_texture(texture)
}

///|
fn[E : GpuExecutor] GpuState::write_texture(
  self : GpuState,
  executor : E,
  request : WriteTextureRequest,
  data : BytesView,
) -> Unit raise GpuError {
  let texture = request.texture
  let entry = self.textures.get(texture)
  if !((entry.usage & TEXTURE_COPY_DST) != 0) {
    raise GpuError("GPU texture \{texture} was not created with COPY_DST")
  }
  if !(request.x.to_uint64() + request.width.to_uint64() <=
    entry.width.to_uint64() &&
    request.y.to_uint64() + request.height.to_uint64() <=
    entry.height.to_uint64()) {
    raise GpuError(
      "writeTexture \{request.width}x\{request.height} at (\{request.x}, \{request.y}) exceeds texture \{texture} (\{entry.width}, \{entry.height})",
    )
  }
  let layers = if request.depth_or_array_layers == 0U {
    1UL
  } else {
    request.depth_or_array_layers.to_uint64()
  }
  let needed = request.bytes_per_row.to_uint64() *
    request.height.to_uint64() *
    layers
  if !(data.length().to_uint64() >= needed) {
    raise GpuError(
      "writeTexture needs \{needed} bytes for \{request.bytes_per_row} bytes/row, got \{data.length()}",
    )
  }
  executor.write_texture(request, data)
}

// ---- buffers ---------------------------------------------------------------

///|
fn[E : GpuExecutor] GpuState::create_buffer(
  self : GpuState,
  executor : E,
  request : CreateBufferRequest,
) -> UInt32 raise GpuError {
  let size = request.size
  ensure(size > 0, "GPU buffer size must be nonzero")
  let max = self.limits(executor).max_buffer_size
  if !(size <= max) {
    raise GpuError(
      "GPU buffer of \{size} bytes exceeds the device limit (\{max})",
    )
  }
  let mut usage = request.usage & BUFFER_KNOWN_BITS
  ensure(usage != 0, "GPU buffer needs at least one usage flag")
  ensure(
    (usage & BUFFER_MAP_READ) == 0 ||
    (usage & (BUFFER_MAP_READ | BUFFER_COPY_DST).lnot()) == 0,
    "GPUBufferUsage.MAP_READ may only be combined with COPY_DST",
  )
  ensure(
    (usage & BUFFER_MAP_WRITE) == 0 ||
    (usage & (BUFFER_MAP_WRITE | BUFFER_COPY_SRC).lnot()) == 0,
    "GPUBufferUsage.MAP_WRITE may only be combined with COPY_SRC",
  )
  if (usage & BUFFER_MAP_READ) != 0 {
    usage = (usage & BUFFER_MAP_READ.lnot()) | BUFFER_COPY_SRC
  }
  if (usage & BUFFER_MAP_WRITE) != 0 {
    usage = (usage & BUFFER_MAP_WRITE.lnot()) | BUFFER_COPY_DST
  }
  let handle = self.buffers.insert({ size, usage, })
  errdefer self.buffers.discard(handle)
  executor.create_buffer(handle, { label: request.label, size, usage, })
  handle
}

///|
/// The error text (`{prefix}GPU buffer {handle} {suffix}`) is only built on
/// failure, so the success path (every vertex/index/indirect bind, copy and
/// write) allocates nothing.
fn GpuState::buffer_with(
  self : GpuState,
  handle : UInt32,
  usage : UInt32,
  prefix : String,
  suffix : String,
) -> BufferRecord raise GpuError {
  let buffer = self.buffers.get(handle)
  if (buffer.usage & usage) == 0 {
    raise GpuError("\{prefix}GPU buffer \{handle} \{suffix}")
  }
  buffer
}

///|
fn[E : GpuExecutor] GpuState::write_buffer(
  self : GpuState,
  executor : E,
  handle : UInt32,
  offset : UInt64,
  data : BytesView,
) -> Unit raise GpuError {
  let buffer = self.buffer_with(
    handle,
    BUFFER_COPY_DST,
    "",
    "was not created with COPY_DST",
  )
  let length = data.length().to_uint64()
  if !(offset + length <= buffer.size) {
    raise GpuError(
      "writeBuffer of \{length} bytes at \{offset} exceeds buffer \{handle} (\{buffer.size} bytes)",
    )
  }
  executor.write_buffer(handle, offset, data)
}

///|
/// `writeBuffers`: an f64 count, four f64 per write (buffer handle, offset,
/// size, byte offset of its payload), then the payloads back to back.
fn[E : GpuExecutor] GpuState::write_buffers(
  self : GpuState,
  executor : E,
  bytes : BytesView,
) -> UInt64 raise GpuError {
  let word = fn(at : UInt64) -> Double raise GpuError {
    if !(at + 8 <= bytes.length().to_uint64()) {
      raise GpuError("writeBuffers is truncated at byte \{at}")
    }
    read_f64_le(bytes, at.to_int())
  }
  let whole_word = fn(value : Double, what : String) -> UInt64 raise GpuError {
    if !(value >= 0.0 && value == value.floor()) {
      raise GpuError("writeBuffers \{what} must be a non-negative whole number")
    }
    value.to_uint64()
  }
  let count = whole_word(word(0), "count")
  let payload = 8UL + count * 32UL
  if !(count <= 0x7ffffff && bytes.length().to_uint64() >= payload) {
    raise GpuError(
      "writeBuffers header needs \{payload} bytes, got \{bytes.length()}",
    )
  }
  let mut written = 0UL
  for index in 0UL..<count {
    let at = 8UL + index * 32UL
    let handle = whole_word(word(at), "handle").to_uint()
    let offset = whole_word(word(at + 8), "offset")
    let size = whole_word(word(at + 16), "size")
    let from = whole_word(word(at + 24), "byte offset")
    let end = from + size
    if !(end <= bytes.length().to_uint64()) {
      raise GpuError("writeBuffers entry \{index} reads past the payload")
    }
    self.write_buffer(
      executor,
      handle,
      offset,
      bytes[from.to_int():end.to_int()],
    )
    written = written + size
  }
  written
}

///|
fn aligned_range(offset : UInt64, size : UInt64) -> (UInt64, UInt64, UInt64) {
  let aligned_offset = offset - offset % 4
  let lead = offset - aligned_offset
  let padded = (lead + size + 3) / 4 * 4
  (aligned_offset, lead, padded)
}

///|
/// A blocking read. Not a frame path: WebGPU only reads through `mapAsync`.
fn[E : GpuExecutor] GpuState::read_buffer(
  self : GpuState,
  executor : E,
  handle : UInt32,
  offset : UInt64,
  size : UInt64,
) -> Bytes raise GpuError {
  ensure(size > 0, "readBuffer size must be nonzero")
  let (aligned_offset, lead, padded) = aligned_range(offset, size)
  let buffer = self.buffer_with(
    handle,
    BUFFER_COPY_SRC,
    "",
    "was not created with COPY_SRC",
  )
  if !(offset + size <= buffer.size) {
    raise GpuError(
      "readBuffer range \{offset}+\{size} exceeds buffer \{handle} (\{buffer.size} bytes)",
    )
  }
  let staged = executor.read_buffer(handle, aligned_offset, padded)
  slice_staged(staged, lead, size)
}

///|
fn slice_staged(
  staged : Bytes,
  lead : UInt64,
  size : UInt64,
) -> Bytes raise GpuError {
  let end = lead + size
  if !(end <= staged.length().to_uint64()) {
    raise GpuError(
      "the backend returned \{staged.length()} bytes for a \{end}-byte range",
    )
  }
  if lead == 0UL && end == staged.length().to_uint64() {
    return staged
  }
  staged[lead.to_int():end.to_int()].to_owned()
}

///|
/// Start a non-blocking `mapAsync(READ)`. Queued guest work is submitted
/// first: the mapping must see it.
fn[E : GpuExecutor] GpuState::map_read_begin(
  self : GpuState,
  executor : E,
  handle : UInt32,
  offset : UInt64,
  size : UInt64,
) -> UInt32 raise GpuError {
  ensure(size > 0, "mapAsync size must be nonzero")
  self.submit_pending(executor)
  let (aligned_offset, lead, padded) = aligned_range(offset, size)
  let buffer = self.buffer_with(
    handle,
    BUFFER_COPY_SRC,
    "",
    "cannot be mapped for reading",
  )
  if !(aligned_offset + padded <= buffer.size) {
    raise GpuError(
      "mapAsync range \{offset}+\{size} exceeds buffer \{handle} (\{buffer.size} bytes)",
    )
  }
  let id = self.pending_maps.insert({ lead, size, })
  errdefer self.pending_maps.discard(id)
  executor.map_read_begin(id, handle, aligned_offset, padded)
  executor.poll()
  id
}

///|
/// The bytes of a finished `mapReadBegin`, or `None` while it is pending.
fn[E : GpuExecutor] GpuState::map_read_poll(
  self : GpuState,
  executor : E,
  id : UInt32,
) -> Bytes? raise GpuError {
  executor.poll()
  let pending = self.pending_maps.get(id)
  match executor.map_read_poll(id) {
    Pending => None
    Ready(staged) => {
      self.pending_maps.remove(id) |> ignore
      executor.map_read_cancel(id)
      Some(slice_staged(staged, pending.lead, pending.size))
    }
    Failed => {
      self.pending_maps.remove(id) |> ignore
      executor.map_read_cancel(id)
      fail("mapAsync failed")
    }
  }
}

///|
fn[E : GpuExecutor] GpuState::destroy_buffer(
  self : GpuState,
  executor : E,
  handle : UInt32,
) -> Unit raise GpuError {
  self.submit_pending(executor)
  self.buffers.remove(handle) |> ignore
  executor.destroy_buffer(handle)
}

// ---- pipelines and bindings ------------------------------------------------

///|
fn shader_stages_check(visibility : UInt32) -> Unit raise GpuError {
  ensure(
    (visibility & (STAGE_VERTEX | STAGE_FRAGMENT | STAGE_COMPUTE)) != 0,
    "a binding needs a shader stage",
  )
}

///|
fn[E : GpuExecutor] GpuState::create_bind_group_layout(
  self : GpuState,
  executor : E,
  desc : BindGroupLayoutDescriptor,
) -> UInt32 raise GpuError {
  for entry in desc.entries {
    shader_stages_check(entry.visibility)
  }
  let handle = self.bind_group_layouts.insert(())
  errdefer self.bind_group_layouts.discard(handle)
  executor.create_bind_group_layout(handle, desc)
  handle
}

///|
fn[E : GpuExecutor] GpuState::create_pipeline_layout(
  self : GpuState,
  executor : E,
  desc : PipelineLayoutDescriptor,
) -> UInt32 raise GpuError {
  for layout in desc.bind_group_layouts {
    self.bind_group_layouts.get(layout) |> ignore
  }
  let handle = self.layouts.insert(desc.bind_group_layouts)
  errdefer self.layouts.discard(handle)
  executor.create_pipeline_layout(handle, desc)
  handle
}

///|
fn[E : GpuExecutor] GpuState::create_bind_group(
  self : GpuState,
  executor : E,
  desc : BindGroupDescriptor,
) -> UInt32 raise GpuError {
  self.bind_group_layouts.get(desc.layout) |> ignore
  for entry in desc.entries {
    match entry.resource {
      Buffer(buffer~, offset~, ..) => {
        self.buffers.get(buffer) |> ignore
        if !(offset % 4 == 0) {
          raise GpuError(
            "bind group buffer offset \{offset} must be a multiple of 4",
          )
        }
      }
      TextureView(view) | StorageTextureView(view) =>
        self.views.get(view) |> ignore
      Sampler(sampler) => self.samplers.get(sampler) |> ignore
    }
  }
  let handle = self.bind_groups.insert(())
  errdefer self.bind_groups.discard(handle)
  executor.create_bind_group(handle, desc)
  handle
}

///|
fn[E : GpuExecutor] GpuState::create_render_pipeline(
  self : GpuState,
  executor : E,
  request : CreateRenderPipelineRequest,
) -> UInt32 raise GpuError {
  self.layouts.get(request.layout) |> ignore
  let vertex_entry_point = self.shaders
    .get(request.vertex_module)
    .select(request.vertex_module, Vertex, request.vertex_entry)
  let fragment = match request.fragment_module {
    Some(shader) =>
      Some({
        shader,
        entry_point: self.shaders
        .get(shader)
        .select(shader, Fragment, request.fragment_entry),
        targets: request.targets,
      })
    None => None
  }
  let handle = self.pipelines.insert({ layout: request.layout, })
  errdefer self.pipelines.discard(handle)
  executor.create_render_pipeline(handle, {
    label: request.label,
    layout: request.layout,
    vertex_module: request.vertex_module,
    vertex_entry_point,
    vertex_buffers: request.vertex_buffers,
    fragment,
    primitive: request.primitive,
    depth_stencil: request.depth_stencil,
    multisample: request.multisample,
  })
  handle
}

///|
fn[E : GpuExecutor] GpuState::create_compute_pipeline(
  self : GpuState,
  executor : E,
  request : CreateComputePipelineRequest,
) -> UInt32 raise GpuError {
  self.layouts.get(request.layout) |> ignore
  let entry_point = self.shaders
    .get(request.shader)
    .select(request.shader, Compute, request.entry_point)
  let handle = self.compute_pipelines.insert({ layout: request.layout, })
  errdefer self.compute_pipelines.discard(handle)
  executor.create_compute_pipeline(handle, {
    label: request.label,
    layout: request.layout,
    shader: request.shader,
    entry_point,
  })
  handle
}

///|
/// `getBindGroupLayout(index)`: the layout handle the pipeline was built from.
fn GpuState::pipeline_bind_group_layout(
  self : GpuState,
  compute : Bool,
  pipeline : UInt32,
  index : UInt32,
) -> UInt32 raise GpuError {
  let layout = if compute {
    self.compute_pipelines.get(pipeline).layout
  } else {
    self.pipelines.get(pipeline).layout
  }
  match self.layouts.get(layout).get(index.reinterpret_as_int()) {
    Some(handle) if index.reinterpret_as_int() >= 0 => handle
    _ => fail("pipeline layout \{layout} has no bind group at index \{index}")
  }
}

///|
fn[E : GpuExecutor] GpuState::create_query_set(
  self : GpuState,
  executor : E,
  desc : QuerySetDescriptor,
) -> UInt32 raise GpuError {
  ensure(desc.count > 0, "a query set needs at least one query")
  if desc.type_ == Timestamp {
    ensure(
      self.device_facts(executor).features.contains("timestamp-query"),
      "timestamp queries need the timestamp-query device feature, which this adapter does not advertise",
    )
  }
  let handle = self.query_sets.insert({ type_: desc.type_, count: desc.count, })
  errdefer self.query_sets.discard(handle)
  executor.create_query_set(handle, desc)
  handle
}
