///|
/// - **Overlay**: higher-order
/// `@gpu.GpuExecutor` native Metal/Vulkan/DX12 implementation for `WgpuExecutor`.
pub impl @gpu.GpuExecutor for WgpuExecutor with fn device_facts(self) {
  self.facts
}

///|
/// Internal, out-of-memory, then validation: same push order as the Rust
/// guest runtime. Pop innermost first so a caught error is `__gpuError`
/// on the op, including `type: "internal"`.
pub impl @gpu.GpuExecutor for WgpuExecutor with fn begin_error_scope(self) {
  self.device.push_error_scope(Internal)
  self.device.push_error_scope(OutOfMemory)
  self.device.push_error_scope(Validation)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn end_error_scope(self) {
  let caught = []
  for _ in 0..<3 {
    if self.pop_scope() is Some(report) {
      caught.push(report)
    }
  }
  caught
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn pop_error_scope_begin(
  self,
  id,
) {
  self.scope_reads[id] = @gpu.GpuExecutor::end_error_scope(self)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn pop_error_scope_poll(
  self,
  id,
) {
  match self.scope_reads.get(id) {
    Some(errs) => {
      self.scope_reads.remove(id)
      Some(errs)
    }
    None => Some([])
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn poll(self) {
  let _ = self.device.poll_fast(false)
  self.instance.process_events()
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn wait_async(self, on_done) {
  let _ = self.device.poll_fast(true)
  self.instance.process_events()
  on_done()
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn take_uncaptured_errors(self) {
  let errors = self.uncaptured.copy()
  self.uncaptured.clear()
  errors
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn region_allocate(
  self,
  region,
  desc,
) {
  self.allocate_region(region, desc)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn region_release(self, region) {
  self.release_region(region)
}

///|
/// A view of a direct surface region resolves per frame; the texture is
/// acquired now, on the frame's first view.
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_region_view(
  self,
  view,
  region,
  desc,
) {
  let slot = lookup(self.regions, region, "region")
  @gpu.GpuExecutor::release_view(self, view)
  match (slot.texture, slot.surface) {
    (Some(texture), _) => {
      let native = created(
        texture.create_view(descriptor?=view_descriptor(desc)),
        "Texture::create_view",
      )
      self.views[view] = Native(native)
    }
    (None, Some(surface)) => {
      self.acquire(surface) |> ignore
      self.views[view] = SurfaceFrame(region~, desc~)
    }
    (None, None) => gpu_fail("region \{region} has no texture")
  }
  self.view_regions[view] = region
  self.view_formats[view] = match desc {
    Some({ format: Some(format), .. }) => format
    _ => slot.format
  }
}

///|
/// `GpuCanvasContext::get_current_texture_view`: a per-frame view, dropped
/// automatically by `present_frame` (a later explicit `release` is a no-op).
pub impl @gpu.GpuExecutor for WgpuExecutor with fn acquire_surface_texture_view(
  self,
  view,
  region,
  desc,
) {
  @gpu.GpuExecutor::create_region_view(self, view, region, desc)
  self.frame_view_handles.push(view)
}

///|
/// The texture whose pixels `readRegion*` copies: the offscreen region, the
/// acquired drawable this frame, the last presented snapshot, or the
/// occluded stand-in.
fn region_pixels(
  slot : RegionSlot,
  region : UInt32,
) -> @webgpu.Texture raise @gpu.GpuError {
  match (slot.texture, slot.surface) {
    (Some(texture), _) => texture
    (None, Some(surface)) =>
      match
        (surface.current, surface.occluded, surface.stand_in, surface.snapshot) {
        (Some(texture), _, _, _) => texture
        (None, true, Some(texture), _) => texture
        (None, _, _, Some(texture)) => texture
        (None, _, Some(texture), None) => texture
        _ =>
          gpu_fail(
            "region \{region} presents to a surface; its pixels are gone after present",
          )
      }
    (None, None) => gpu_fail("region \{region} has no texture")
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn read_region_rgba8(
  self,
  region,
  width,
  height,
) {
  let slot = lookup(self.regions, region, "region")
  let texture = region_pixels(slot, region)
  let texels = self.read_rows(
    texture,
    0,
    width,
    height,
    bytes_per_texel(slot.format),
  )
  to_rgba8(slot.format, texels, width, height, slot.alpha_opaque)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn read_region_rgba8_begin(
  self,
  id,
  region,
  width,
  height,
) {
  @gpu.GpuExecutor::map_read_cancel(self, id)
  let bytes = @gpu.GpuExecutor::read_region_rgba8(self, region, width, height)
  self.maps[id] = {
    staging: None,
    size: bytes.length().to_uint64(),
    lead: 0UL,
    len: bytes.length().to_uint64(),
    state: 1,
    bytes: Some(bytes),
    cb_tokens: (0UL, 0UL),
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn read_region_pixel(
  self,
  region,
  x,
  y,
) {
  let slot = lookup(self.regions, region, "region")
  if x >= slot.width || y >= slot.height {
    gpu_fail(
      "read_region_pixel: (\{x}, \{y}) out of bounds for \{slot.width}x\{slot.height}",
    )
  }
  let texture = region_pixels(slot, region)
  let bpp = bytes_per_texel(slot.format)
  let row = self.read_rows(texture, y, slot.width, 1, bpp)
  let at = (x * bpp).reinterpret_as_int()
  row[at:at + bpp.reinterpret_as_int()].to_owned()
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_shader(
  self,
  handle,
  label,
  code,
) {
  let module_ = created(
    self.device.create_shader_module_wgsl(code, label=label_of(label)),
    "create_shader_module",
  )
  @gpu.GpuExecutor::release_shader(self, handle)
  self.shaders[handle] = module_
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn shader_compilation_info(
  self,
  handle,
) {
  guard self.shaders.get(handle) is Some(module_) else { return [] }
  let cell : Ref[@webgpu.CompilationInfo?] = { val: None, }
  let mark = @webgpu.cb_token_mark()
  let _ = module_.get_compilation_info(fn(_, info) {
    cell.val = Some(info.unwrap_or({ messages: [], }))
  })
  let until = @webgpu.cb_token_mark()
  defer (if cell.val is None { @webgpu.cb_unregister_tokens(mark, until) })
  for i = 0; cell.val is None && i < pump_limit; i = i + 1 {
    self.instance.process_events()
  }
  match cell.val {
    Some(info) => info.messages.map(compilation_message)
    None => []
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn shader_compilation_info_begin(
  self,
  id,
  handle,
) {
  self.comp_reads[id] = @gpu.GpuExecutor::shader_compilation_info(self, handle)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn shader_compilation_info_poll(
  self,
  id,
) {
  match self.comp_reads.get(id) {
    Some(msgs) => {
      self.comp_reads.remove(id)
      Some(msgs)
    }
    None => Some([])
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_bind_group_layout(
  self,
  handle,
  desc,
) {
  let layout = created(
    self.device.create_bind_group_layout(
      @webgpu.BindGroupLayoutDescriptor::new(
        label=label_of(desc.label),
        entries=desc.entries.map(binding_layout_entry),
      ),
    ),
    "create_bind_group_layout",
  )
  @gpu.GpuExecutor::release_bind_group_layout(self, handle)
  self.bind_group_layouts[handle] = layout
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_pipeline_layout(
  self,
  handle,
  desc,
) {
  let layouts = []
  for layout in desc.bind_group_layouts {
    layouts.push(lookup(self.bind_group_layouts, layout, "bind group layout"))
  }
  let native = created(
    self.device.create_pipeline_layout(
      @webgpu.PipelineLayoutDescriptor::new(
        label=label_of(desc.label),
        bind_group_layouts=layouts,
      ),
    ),
    "create_pipeline_layout",
  )
  @gpu.GpuExecutor::release_pipeline_layout(self, handle)
  self.pipeline_layouts[handle] = native
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_bind_group(
  self,
  handle,
  desc,
) {
  let storage_regions : Array[UInt32] = []
  for entry in desc.entries {
    let (view, usage) = match entry.resource {
      TextureView(view) => (view, 0x04UL)
      StorageTextureView(view) => {
        if self.view_regions.get(view) is Some(region) &&
          !storage_regions.contains(region) {
          storage_regions.push(region)
        }
        (view, 0x08UL)
      }
      _ => continue
    }
    if self.views.get(view) is Some(SurfaceFrame(region~, ..)) &&
      self.regions.get(region) is Some({ surface: Some(surface), .. }) &&
      (surface.usages & usage) == 0 {
      self.demote_region(region)
    }
  }
  let group = self.build_bind_group(desc)
  @gpu.GpuExecutor::release_bind_group(self, handle)
  self.bind_groups[handle] = group
  if !storage_regions.is_empty() {
    self.storage_group_regions[handle] = storage_regions
  }
  let on_surface = desc.entries.any(fn(entry) {
    match entry.resource {
      TextureView(view) | StorageTextureView(view) =>
        self.views.get(view) is Some(SurfaceFrame(..))
      _ => false
    }
  })
  if on_surface {
    self.surface_groups[handle] = { desc, frame: self.frame, }
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_render_pipeline(
  self,
  handle,
  desc,
) {
  let fragment = match desc.fragment {
    None => None
    Some(stage) =>
      Some(
        @webgpu.FragmentState::new(
          module_=lookup(self.shaders, stage.shader, "shader module"),
          entry_point=Some(stage.entry_point),
          targets=stage.targets.map(color_target),
        ),
      )
  }
  let layout = if desc.layout == 0 {
    None
  } else {
    Some(lookup(self.pipeline_layouts, desc.layout, "pipeline layout"))
  }
  let pipeline = created(
    self.device.create_render_pipeline(
      @webgpu.RenderPipelineDescriptor::new(
        label=label_of(desc.label),
        layout~,
        vertex=@webgpu.VertexState::new(
          module_=lookup(self.shaders, desc.vertex_module, "shader module"),
          entry_point=Some(desc.vertex_entry_point),
          buffers=desc.vertex_buffers.map(vertex_buffer_layout),
        ),
        primitive=primitive_state(desc.primitive),
        depth_stencil=desc.depth_stencil.map(depth_stencil_state),
        multisample=@webgpu.MultisampleState::new(
          count=desc.multisample.count,
          mask=desc.multisample.mask,
          alpha_to_coverage_enabled=desc.multisample.alpha_to_coverage_enabled,
        ),
        fragment~,
      ),
    ),
    "create_render_pipeline",
  )
  @gpu.GpuExecutor::release_render_pipeline(self, handle)
  self.render_pipelines[handle] = pipeline
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn render_pipeline_bind_group_layout(
  self,
  pipeline,
  index,
  layout_handle,
) {
  let native = lookup(self.render_pipelines, pipeline, "render pipeline")
  let layout = created(
    native.get_bind_group_layout(index),
    "RenderPipeline::get_bind_group_layout",
  )
  @gpu.GpuExecutor::release_bind_group_layout(self, layout_handle)
  self.bind_group_layouts[layout_handle] = layout
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_compute_pipeline(
  self,
  handle,
  desc,
) {
  let layout = if desc.layout == 0 {
    None
  } else {
    Some(lookup(self.pipeline_layouts, desc.layout, "pipeline layout"))
  }
  let pipeline = created(
    self.device.create_compute_pipeline(
      @webgpu.ComputePipelineDescriptor::new(
        label=label_of(desc.label),
        layout~,
        compute=@webgpu.ComputeState::new(
          module_=lookup(self.shaders, desc.shader, "shader module"),
          entry_point=Some(desc.entry_point),
        ),
      ),
    ),
    "create_compute_pipeline",
  )
  @gpu.GpuExecutor::release_compute_pipeline(self, handle)
  self.compute_pipelines[handle] = pipeline
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn compute_pipeline_bind_group_layout(
  self,
  pipeline,
  index,
  layout_handle,
) {
  let native = lookup(self.compute_pipelines, pipeline, "compute pipeline")
  let layout = created(
    native.get_bind_group_layout(index),
    "ComputePipeline::get_bind_group_layout",
  )
  @gpu.GpuExecutor::release_bind_group_layout(self, layout_handle)
  self.bind_group_layouts[layout_handle] = layout
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_buffer(
  self,
  handle,
  desc,
) {
  let buf = created(
    self.device.create_buffer(
      @webgpu.BufferDescriptor::new(
        label=label_of(desc.label),
        usage=buffer_usage(desc.usage),
        size=desc.size,
      ),
    ),
    "create_buffer",
  )
  @gpu.GpuExecutor::destroy_buffer(self, handle)
  self.buffers[handle] = buf
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn write_buffer(
  self,
  handle,
  offset,
  data,
) {
  self.queue.write_buffer_view(
    lookup(self.buffers, handle, "buffer"),
    offset,
    data,
  )
}

///|
fn align_copy_range(offset : UInt64, size : UInt64) -> (UInt64, UInt64, UInt64) {
  let aligned_offset = offset & 0xFFFF_FFFF_FFFF_FFFCUL
  let lead = offset - aligned_offset
  let aligned_size = (lead + size + 3UL) & 0xFFFF_FFFF_FFFF_FFFCUL
  (aligned_offset, lead, aligned_size)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn read_buffer(
  self,
  handle,
  offset,
  size,
) {
  if size == 0UL {
    return b""
  }
  let source = lookup(self.buffers, handle, "buffer")
  let (aligned_offset, lead, aligned_size) = align_copy_range(offset, size)
  let (staging, cap) = self.acquire_staging_buffer(
    aligned_size, "webgpu readBuffer",
  )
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
  encoder.copy_buffer_to_buffer(
    source, aligned_offset, staging, 0, aligned_size,
  )
  self.submit_encoder(encoder)
  match
    staging.map_read_slice_sync(
      self.device,
      map_offset=0UL,
      map_size=aligned_size,
      slice_offset=lead,
      slice_len=size,
    ) {
    Ok(bytes) => {
      recyclable = true
      bytes
    }
    Err(message) => gpu_fail("readBuffer: \{message}")
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn map_read_begin(
  self,
  id,
  buffer,
  offset,
  size,
) {
  @gpu.GpuExecutor::map_read_cancel(self, id)
  if size == 0UL {
    self.maps[id] = {
      staging: None,
      size: 0UL,
      lead: 0UL,
      len: 0UL,
      state: 1,
      bytes: Some(b""),
      cb_tokens: (0UL, 0UL),
    }
    return
  }
  let source = lookup(self.buffers, buffer, "buffer")
  let (aligned_offset, lead, aligned_size) = align_copy_range(offset, size)
  let (staging, cap) = self.acquire_staging_buffer(
    aligned_size, "webgpu mapAsync",
  )
  let mut registered = false
  defer (if !registered {
    staging.destroy()
    staging.release()
  })
  let encoder = created(
    self.device.create_command_encoder_unlabeled(),
    "create_command_encoder",
  )
  encoder.copy_buffer_to_buffer(
    source, aligned_offset, staging, 0, aligned_size,
  )
  self.submit_encoder(encoder)
  let slot : MapSlot = {
    staging: Some((staging, cap)),
    size: aligned_size,
    lead,
    len: size,
    state: 0,
    bytes: None,
    cb_tokens: (0UL, 0UL),
  }
  self.maps[id] = slot
  registered = true
  let mark = @webgpu.cb_token_mark()
  let _ = staging.map_async(@webgpu.MapMode::read(), 0, aligned_size, fn(
    status,
    _,
  ) {
    slot.state = if status is Success { 1 } else { 2 }
  })
  slot.cb_tokens = (mark, @webgpu.cb_token_mark())
  let _ = self.device.poll_fast(false)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn map_read_poll(self, id) {
  guard self.maps.get(id) is Some(slot) else { return Failed }
  if slot.state == 0 {
    let _ = self.device.poll_fast(false)
  }
  match slot.state {
    0 => Pending
    1 => {
      if slot.bytes is None {
        match slot.staging {
          Some((staging, cap)) => {
            let bytes = staging.copy_mapped_slice(
              map_offset=0UL,
              map_size=slot.size,
              slice_offset=slot.lead,
              slice_len=slot.len,
            )
            staging.unmap()
            slot.staging = None
            self.recycle_staging_buffer(staging, cap)
            match bytes {
              Some(sliced) => slot.bytes = Some(sliced)
              None => {
                slot.state = 2
                return Failed
              }
            }
          }
          None => {
            slot.state = 2
            return Failed
          }
        }
      }
      Ready(slot.bytes.unwrap())
    }
    _ => Failed
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn map_read_cancel(self, id) {
  guard self.maps.get(id) is Some(slot) else { return }
  self.maps.remove(id)
  let (from, until) = slot.cb_tokens
  if from < until {
    // Drop the pending `map_async` closure: its callback may never fire
    // once the staging buffer is destroyed.
    @webgpu.cb_unregister_tokens(from, until)
    slot.cb_tokens = (0UL, 0UL)
  }
  if slot.staging is Some((staging, _)) {
    slot.staging = None
    staging.destroy()
    staging.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn destroy_buffer(self, handle) {
  guard self.buffers.get(handle) is Some(buffer) else { return }
  self.buffers.remove(handle)
  buffer.destroy()
  buffer.release()
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_texture(
  self,
  handle,
  desc,
) {
  let texture = created(
    self.device.create_texture(
      @webgpu.TextureDescriptor::new(
        label=label_of(desc.label),
        usage=texture_usage(desc.usage),
        dimension=match desc.dimension {
          D1 => N1D
          D2 => N2D
          D3 => N3D
        },
        size=@webgpu.Extent3D::new(
          width=desc.width,
          height=desc.height,
          depth_or_array_layers=desc.depth_or_array_layers,
        ),
        format=texture_format(desc.format),
        mip_level_count=desc.mip_level_count,
        sample_count=desc.sample_count,
        view_formats=texture_formats(desc.view_formats),
      ),
    ),
    "create_texture",
  )
  @gpu.GpuExecutor::destroy_texture(self, handle)
  self.textures[handle] = (texture, desc.format)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_texture_view(
  self,
  view,
  texture,
  desc,
) {
  let (native, format) = lookup(self.textures, texture, "texture")
  let next_view = created(
    native.create_view(descriptor?=view_descriptor(desc)),
    "Texture::create_view",
  )
  @gpu.GpuExecutor::release_view(self, view)
  self.views[view] = Native(next_view)
  self.view_formats[view] = match desc {
    Some({ format: Some(format), .. }) => format
    _ => format
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_view(self, view) {
  if self.views.get(view) is Some(Native(native)) {
    native.release()
  }
  self.views.remove(view)
  if self.frame_views.get(view) is Some(native) {
    native.release()
    self.frame_views.remove(view)
  }
  self.view_formats.remove(view)
  self.view_regions.remove(view)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn destroy_texture(self, handle) {
  guard self.textures.get(handle) is Some((texture, _)) else { return }
  self.textures.remove(handle)
  texture.destroy()
  texture.release()
}

///|
/// Zero-copy `queue.writeTexture` directly from any `BytesView` slice
/// (including non-zero offsets and tight non-256-aligned `bytes_per_row`).
pub impl @gpu.GpuExecutor for WgpuExecutor with fn write_texture(
  self,
  desc,
  data,
) {
  let texture = self.copy_texture(desc.texture, true)
  let layers = if desc.depth_or_array_layers == 0U {
    1U
  } else {
    desc.depth_or_array_layers
  }
  self.queue.write_texture_view(
    texture,
    desc.mip_level,
    desc.x,
    desc.y,
    desc.z,
    All,
    data,
    desc.bytes_per_row,
    desc.height,
    desc.width,
    desc.height,
    layers,
  )
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn read_texture_rgba8(
  self,
  texture,
  width,
  height,
) {
  let (native, format) = lookup(self.textures, texture, "texture")
  let texels = self.read_rows(native, 0, width, height, bytes_per_texel(format))
  to_rgba8(format, texels, width, height, false)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn read_texture_rgba8_begin(
  self,
  id,
  texture,
  mip_level,
  array_layer,
  width,
  height,
) {
  @gpu.GpuExecutor::map_read_cancel(self, id)
  let (native, format) = lookup(self.textures, texture, "texture")
  let texels = self.read_rows_at(
    native,
    mip_level,
    array_layer,
    0U,
    width,
    height,
    bytes_per_texel(format),
  )
  let bytes = to_rgba8(format, texels, width, height, false)
  self.maps[id] = {
    staging: None,
    size: bytes.length().to_uint64(),
    lead: 0UL,
    len: bytes.length().to_uint64(),
    state: 1,
    bytes: Some(bytes),
    cb_tokens: (0UL, 0UL),
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_sampler(
  self,
  handle,
  desc,
) {
  let sampler = created(
    self.device.create_sampler(descriptor=sampler_descriptor(desc)),
    "create_sampler",
  )
  @gpu.GpuExecutor::release_sampler(self, handle)
  self.samplers[handle] = sampler
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn create_query_set(
  self,
  handle,
  desc,
) {
  let set = created(
    self.device.create_query_set(
      @webgpu.QuerySetDescriptor::new(
        label=label_of(desc.label),
        type_=match desc.type_ {
          Occlusion => Occlusion
          Timestamp => Timestamp
        },
        count=desc.count,
      ),
    ),
    "create_query_set",
  )
  @gpu.GpuExecutor::destroy_query_set(self, handle)
  self.query_sets[handle] = set
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn destroy_query_set(
  self,
  handle,
) {
  guard self.query_sets.get(handle) is Some(set) else { return }
  self.query_sets.remove(handle)
  // wgpu-native's `wgpuQuerySetDestroy` drops the QuerySetId directly from
  // wgpu-core storage, so calling both `destroy()` and `release()` panics on
  // double-removal. `release()` drops the handle cleanly.
  set.release()
}

///|
/// Drop a single open encoder recording (ending any unclosed passes).
fn WgpuExecutor::abandon_recording(
  self : WgpuExecutor,
  encoder : UInt32,
) -> Unit {
  guard self.recordings.get(encoder) is Some(recording) else { return }
  self.recordings.remove(encoder)
  if recording.render is Some(pass) {
    pass.end()
    pass.release()
  }
  if recording.compute is Some(pass) {
    pass.end()
    pass.release()
  }
  recording.encoder.release()
}

///|
/// Drop all open encoder recordings during teardown.
fn WgpuExecutor::abandon_all_recordings(self : WgpuExecutor) -> Unit {
  for encoder in self.recordings.keys().collect() {
    self.abandon_recording(encoder)
  }
}

///|
fn WgpuExecutor::recording(
  self : WgpuExecutor,
  encoder : UInt32,
) -> Recording raise @gpu.GpuError {
  match self.recordings.get(encoder) {
    Some(recording) => recording
    None => gpu_fail("encoder \{encoder} is not being replayed")
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn begin_encoder(
  self,
  encoder,
  label,
) {
  self.abandon_recording(encoder)
  let native_opt = match label {
    None => self.device.create_command_encoder_unlabeled()
    Some(_) =>
      self.device.create_command_encoder(
        descriptor=@webgpu.CommandEncoderDescriptor::new(label=label_of(label)),
      )
  }
  let native = created(native_opt, "create_command_encoder")
  self.recordings[encoder] = { encoder: native, render: None, compute: None, }
}

///|
fn stride(value : UInt32?) -> UInt32 {
  value.unwrap_or(@webgpu.copy_stride_undefined)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn encode_copy(
  self,
  encoder,
  copy,
) {
  let native = self.recording(encoder).encoder
  match copy {
    BufferToBuffer(
      source~,
      source_offset~,
      destination~,
      destination_offset~,
      size~,
    ) =>
      native.copy_buffer_to_buffer(
        lookup(self.buffers, source, "buffer"),
        source_offset,
        lookup(self.buffers, destination, "buffer"),
        destination_offset,
        size,
      )
    BufferToTexture(
      buffer~,
      buffer_offset~,
      bytes_per_row~,
      rows_per_image~,
      texture~,
      mip_level~,
      origin~,
      origin_z~,
      width~,
      height~,
      depth_or_array_layers~,
      aspect~,
    ) =>
      native.copy_buffer_to_texture(
        @webgpu.TexelCopyBufferInfo::new(
          buffer=lookup(self.buffers, buffer, "buffer"),
          layout=@webgpu.TexelCopyBufferLayout::new(
            offset=buffer_offset,
            bytes_per_row=stride(bytes_per_row),
            rows_per_image=stride(rows_per_image),
          ),
        ),
        @webgpu.TexelCopyTextureInfo::new(
          texture=self.copy_texture(texture, true),
          mip_level~,
          origin=@webgpu.Origin3D::new(x=origin.0, y=origin.1, z=origin_z),
          aspect=texture_aspect(aspect),
        ),
        @webgpu.Extent3D::new(width~, height~, depth_or_array_layers~),
      )
    TextureToBuffer(
      texture~,
      mip_level~,
      origin~,
      origin_z~,
      width~,
      height~,
      depth_or_array_layers~,
      aspect~,
      buffer~,
      buffer_offset~,
      bytes_per_row~,
      rows_per_image~,
    ) =>
      native.copy_texture_to_buffer(
        @webgpu.TexelCopyTextureInfo::new(
          texture=self.copy_texture(texture, false),
          mip_level~,
          origin=@webgpu.Origin3D::new(x=origin.0, y=origin.1, z=origin_z),
          aspect=texture_aspect(aspect),
        ),
        @webgpu.TexelCopyBufferInfo::new(
          buffer=lookup(self.buffers, buffer, "buffer"),
          layout=@webgpu.TexelCopyBufferLayout::new(
            offset=buffer_offset,
            bytes_per_row=stride(bytes_per_row),
            rows_per_image=stride(rows_per_image),
          ),
        ),
        @webgpu.Extent3D::new(width~, height~, depth_or_array_layers~),
      )
    TextureToTexture(
      source~,
      source_mip_level~,
      source_origin~,
      source_origin_z~,
      destination~,
      destination_mip_level~,
      destination_origin~,
      destination_origin_z~,
      width~,
      height~,
      depth_or_array_layers~,
      aspect~,
    ) =>
      native.copy_texture_to_texture(
        @webgpu.TexelCopyTextureInfo::new(
          texture=self.copy_texture(source, false),
          mip_level=source_mip_level,
          origin=@webgpu.Origin3D::new(
            x=source_origin.0,
            y=source_origin.1,
            z=source_origin_z,
          ),
          aspect=texture_aspect(aspect),
        ),
        @webgpu.TexelCopyTextureInfo::new(
          texture=self.copy_texture(destination, true),
          mip_level=destination_mip_level,
          origin=@webgpu.Origin3D::new(
            x=destination_origin.0,
            y=destination_origin.1,
            z=destination_origin_z,
          ),
          aspect=texture_aspect(aspect),
        ),
        @webgpu.Extent3D::new(width~, height~, depth_or_array_layers~),
      )
    ClearBuffer(buffer~, offset~, size~) =>
      native.clear_buffer(
        lookup(self.buffers, buffer, "buffer"),
        offset,
        size.unwrap_or(@webgpu.whole_size),
      )
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn begin_render_pass(
  self,
  encoder,
  desc,
) {
  let recording = self.recording(encoder)
  if desc.label is None &&
    desc.color_attachments.length() == 1 &&
    desc.color_attachments[0] is Some(attachment) &&
    desc.depth_stencil_attachment is None &&
    desc.timestamp_writes is None &&
    desc.occlusion_query_set is None {
    let view = self.resolve_view(attachment.view, true)
    let resolve_target = match attachment.resolve_target {
      Some(rv) => Some(self.resolve_view(rv, true))
      None => None
    }
    recording.render = Some(
      created(
        recording.encoder.begin_render_pass_1color(
          view,
          resolve_target,
          load_op(attachment.load),
          store_op(attachment.store),
          attachment.clear.r,
          attachment.clear.g,
          attachment.clear.b,
          attachment.clear.a,
        ),
        "begin_render_pass",
      ),
    )
    return
  }
  let colors = []
  for attachment in desc.color_attachments {
    match attachment {
      None => colors.push(@webgpu.RenderPassColorAttachment::new())
      Some(attachment) =>
        colors.push(
          @webgpu.RenderPassColorAttachment::new(
            view=Some(self.resolve_view(attachment.view, true)),
            resolve_target=match attachment.resolve_target {
              Some(view) => Some(self.resolve_view(view, true))
              None => None
            },
            load_op=load_op(attachment.load),
            store_op=store_op(attachment.store),
            clear_value=@webgpu.Color::new(
              r=attachment.clear.r,
              g=attachment.clear.g,
              b=attachment.clear.b,
              a=attachment.clear.a,
            ),
          ),
        )
    }
  }
  let depth_stencil_attachment = match desc.depth_stencil_attachment {
    None => None
    Some(attachment) => {
      let format = self.view_formats
        .get(attachment.view)
        .unwrap_or(@gpu.Depth24PlusStencil8)
      let view = self.resolve_view(attachment.view, true)
      Some(
        match (attachment.depth, attachment.stencil) {
          (depth, stencil) =>
            @webgpu.RenderPassDepthStencilAttachment::new(
              view~,
              depth_load_op=match depth {
                Some(ops) => load_op(ops.load)
                None => Undefined
              },
              depth_store_op=match depth {
                Some(ops) => store_op(ops.store)
                None => Undefined
              },
              depth_clear_value=match depth {
                Some(ops) => ops.clear_value
                None => 0.0
              },
              depth_read_only=depth is None && format.has_depth_aspect(),
              stencil_load_op=match stencil {
                Some(ops) => load_op(ops.load)
                None => Undefined
              },
              stencil_store_op=match stencil {
                Some(ops) => store_op(ops.store)
                None => Undefined
              },
              stencil_clear_value=match stencil {
                Some(ops) => ops.clear_value
                None => 0
              },
              stencil_read_only=stencil is None && format.has_stencil_aspect(),
            )
        },
      )
    }
  }
  let timestamp_writes = match desc.timestamp_writes {
    None => None
    Some(writes) =>
      Some(
        @webgpu.PassTimestampWrites::new(
          query_set=lookup(self.query_sets, writes.query_set, "query set"),
          beginning_of_pass_write_index=writes.beginning_of_pass_write_index.unwrap_or(
            @webgpu.query_set_index_undefined,
          ),
          end_of_pass_write_index=writes.end_of_pass_write_index.unwrap_or(
            @webgpu.query_set_index_undefined,
          ),
        ),
      )
  }
  let occlusion_query_set = match desc.occlusion_query_set {
    None => None
    Some(set) => Some(lookup(self.query_sets, set, "query set"))
  }
  recording.render = Some(
    created(
      recording.encoder.begin_render_pass(
        @webgpu.RenderPassDescriptor::new(
          label=label_of(desc.label),
          color_attachments=colors,
          depth_stencil_attachment~,
          occlusion_query_set~,
          timestamp_writes~,
        ),
      ),
      "begin_render_pass",
    ),
  )
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn render_command(
  self,
  encoder,
  command,
) {
  guard self.recording(encoder).render is Some(pass) else {
    gpu_fail("no render pass is open on encoder \{encoder}")
  }
  match command {
    SetPipeline(pipeline) =>
      pass.set_pipeline(
        lookup(self.render_pipelines, pipeline, "render pipeline"),
      )
    SetBindGroup(index~, group~, dynamic_offsets~) =>
      pass.set_bind_group_slice(
        index,
        Some(self.bind_group(group)),
        dynamic_offsets[:],
      )
    SetVertexBuffer(slot~, buffer~, offset~, size~) =>
      pass.set_vertex_buffer(
        slot,
        Some(lookup(self.buffers, buffer, "buffer")),
        offset,
        size.unwrap_or(@webgpu.whole_size),
      )
    SetIndexBuffer(buffer~, format~, offset~, size~) =>
      pass.set_index_buffer(
        lookup(self.buffers, buffer, "buffer"),
        index_format(format),
        offset,
        size.unwrap_or(@webgpu.whole_size),
      )
    Draw(vertex_count~, instance_count~, first_vertex~, first_instance~) =>
      pass.draw(vertex_count, instance_count, first_vertex, first_instance)
    DrawIndexed(
      index_count~,
      instance_count~,
      first_index~,
      base_vertex~,
      first_instance~,
    ) =>
      pass.draw_indexed(
        index_count, instance_count, first_index, base_vertex, first_instance,
      )
    DrawIndirect(buffer~, offset~, indexed~) => {
      let buffer = lookup(self.buffers, buffer, "buffer")
      if indexed {
        pass.draw_indexed_indirect(buffer, offset)
      } else {
        pass.draw_indirect(buffer, offset)
      }
    }
    SetViewport(x~, y~, width~, height~, min_depth~, max_depth~) =>
      pass.set_viewport(x, y, width, height, min_depth, max_depth)
    SetScissorRect(x~, y~, width~, height~) =>
      pass.set_scissor_rect(x, y, width, height)
    SetBlendConstant(color) =>
      pass.set_blend_constant_fast(color.r, color.g, color.b, color.a)
    SetStencilReference(reference) => pass.set_stencil_reference(reference)
    PushDebugGroup(label) => pass.push_debug_group(label)
    PopDebugGroup => pass.pop_debug_group()
    InsertDebugMarker(label) => pass.insert_debug_marker(label)
    BeginOcclusionQuery(index) => pass.begin_occlusion_query(index)
    EndOcclusionQuery => pass.end_occlusion_query()
    other =>
      gpu_fail("\{@gpu.command_label(other)} is not a render pass command")
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn end_render_pass(
  self,
  encoder,
) {
  let recording = self.recording(encoder)
  guard recording.render is Some(pass) else {
    gpu_fail("no render pass is open on encoder \{encoder}")
  }
  recording.render = None
  pass.end()
  pass.release()
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn begin_compute_pass(
  self,
  encoder,
  desc,
) {
  let recording = self.recording(encoder)
  if desc.label is None && desc.timestamp_writes is None {
    recording.compute = Some(
      created(
        recording.encoder.begin_compute_pass_unlabeled(),
        "begin_compute_pass",
      ),
    )
    return
  }
  let timestamp_writes = match desc.timestamp_writes {
    None => None
    Some(writes) =>
      Some(
        @webgpu.PassTimestampWrites::new(
          query_set=lookup(self.query_sets, writes.query_set, "query set"),
          beginning_of_pass_write_index=writes.beginning_of_pass_write_index.unwrap_or(
            @webgpu.query_set_index_undefined,
          ),
          end_of_pass_write_index=writes.end_of_pass_write_index.unwrap_or(
            @webgpu.query_set_index_undefined,
          ),
        ),
      )
  }
  recording.compute = Some(
    created(
      recording.encoder.begin_compute_pass(
        descriptor=@webgpu.ComputePassDescriptor::new(
          label=label_of(desc.label),
          timestamp_writes~,
        ),
      ),
      "begin_compute_pass",
    ),
  )
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn compute_command(
  self,
  encoder,
  command,
) {
  guard self.recording(encoder).compute is Some(pass) else {
    gpu_fail("no compute pass is open on encoder \{encoder}")
  }
  match command {
    SetPipeline(pipeline) =>
      pass.set_pipeline(
        lookup(self.compute_pipelines, pipeline, "compute pipeline"),
      )
    SetBindGroup(index~, group~, dynamic_offsets~) =>
      pass.set_bind_group_slice(
        index,
        Some(self.bind_group(group)),
        dynamic_offsets[:],
      )
    DispatchWorkgroups(x~, y~, z~) => pass.dispatch_workgroups(x, y, z)
    DispatchWorkgroupsIndirect(buffer~, offset~) =>
      pass.dispatch_workgroups_indirect(
        lookup(self.buffers, buffer, "buffer"),
        offset,
      )
    PushDebugGroup(label) => pass.push_debug_group(label)
    PopDebugGroup => pass.pop_debug_group()
    InsertDebugMarker(label) => pass.insert_debug_marker(label)
    other =>
      gpu_fail("\{@gpu.command_label(other)} is not a compute pass command")
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn end_compute_pass(
  self,
  encoder,
) {
  let recording = self.recording(encoder)
  guard recording.compute is Some(pass) else {
    gpu_fail("no compute pass is open on encoder \{encoder}")
  }
  recording.compute = None
  pass.end()
  pass.release()
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn resolve_query_set(
  self,
  encoder,
  query_set,
  first_query,
  query_count,
  destination,
  destination_offset,
) {
  self.recording(encoder).encoder.resolve_query_set(
    lookup(self.query_sets, query_set, "query set"),
    first_query,
    query_count,
    lookup(self.buffers, destination, "buffer"),
    destination_offset,
  )
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn encoder_debug_marker(
  self,
  encoder,
  marker,
) {
  let native = self.recording(encoder).encoder
  match marker {
    PushDebugGroup(label) => native.push_debug_group(label)
    PopDebugGroup => native.pop_debug_group()
    InsertDebugMarker(label) => native.insert_debug_marker(label)
    other => gpu_fail("\{@gpu.command_label(other)} is not a debug marker")
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn finish_encoder(
  self,
  encoder,
  command_buffer,
) {
  let recording = self.recording(encoder)
  self.recordings.remove(encoder)
  defer recording.encoder.release()
  if recording.render is Some(pass) {
    recording.render = None
    pass.end()
    pass.release()
  }
  if recording.compute is Some(pass) {
    recording.compute = None
    pass.end()
    pass.release()
  }
  let native = created(
    recording.encoder.finish_unlabeled(),
    "CommandEncoder::finish",
  )
  if self.command_buffers.get(command_buffer) is Some(old) {
    old.release()
  }
  self.command_buffers[command_buffer] = native
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn queue_submit(
  self,
  command_buffers,
  serial,
) {
  if command_buffers.length() == 1 {
    let handle = command_buffers[0]
    if self.command_buffers.get(handle) is Some(native) {
      self.command_buffers.remove(handle)
      self.queue.submit_one(native)
      native.release()
    }
  } else {
    let natives = []
    for handle in command_buffers {
      if self.command_buffers.get(handle) is Some(native) {
        self.command_buffers.remove(handle)
        natives.push(native)
      }
    }
    self.queue.submit_slice(natives[:])
    for native in natives {
      native.release()
    }
  }
  if serial > self.submitted.val {
    self.submitted.val = serial
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn completed_serial(self) {
  if self.completed.val >= self.submitted.val {
    return self.completed.val
  }
  if !self.pending_work_done.val {
    self.pending_work_done.val = true
    let target = self.submitted.val
    let completed = self.completed
    let pending = self.pending_work_done
    let _ = self.queue.on_submitted_work_done(fn(_, _) {
      if target > completed.val {
        completed.val = target
      }
      pending.val = false
    })
  }
  let _ = self.device.poll_fast(false)
  self.completed.val
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn present_frame(self) {
  WgpuExecutor::present_frame(self)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_shader(self, handle) {
  if self.shaders.get(handle) is Some(module_) {
    self.shaders.remove(handle)
    module_.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_sampler(self, handle) {
  if self.samplers.get(handle) is Some(sampler) {
    self.samplers.remove(handle)
    sampler.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_bind_group_layout(
  self,
  handle,
) {
  if self.bind_group_layouts.get(handle) is Some(layout) {
    self.bind_group_layouts.remove(handle)
    layout.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_pipeline_layout(
  self,
  handle,
) {
  if self.pipeline_layouts.get(handle) is Some(layout) {
    self.pipeline_layouts.remove(handle)
    layout.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_bind_group(
  self,
  handle,
) {
  if self.bind_groups.get(handle) is Some(group) {
    self.bind_groups.remove(handle)
    self.surface_groups.remove(handle)
    self.storage_group_regions.remove(handle)
    group.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_render_pipeline(
  self,
  handle,
) {
  if self.render_pipelines.get(handle) is Some(pipeline) {
    self.render_pipelines.remove(handle)
    pipeline.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn release_compute_pipeline(
  self,
  handle,
) {
  if self.compute_pipelines.get(handle) is Some(pipeline) {
    self.compute_pipelines.remove(handle)
    pipeline.release()
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn region_set_preserve_drawing_buffer(
  self,
  region,
  preserve,
) {
  if self.regions.get(region) is Some(slot) {
    slot.preserve_drawing_buffer = preserve
    if !preserve && slot.surface is Some(surface) {
      release_snapshot(surface)
    }
  }
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn surface_capabilities(
  self,
  node_id,
) {
  self.query_surface_capabilities(node_id)
}

///|
pub impl @gpu.GpuExecutor for WgpuExecutor with fn region_set_present_mode(
  self,
  region,
  mode,
) {
  if self.regions.get(region) is Some(slot) {
    if slot.present_mode != mode {
      slot.present_mode = mode
      if slot.surface is Some(surface) &&
        surface.direct &&
        surface.config is Some(config) {
        self.present_surface(region, surface)
        self.configure_surface(
          surface,
          config.format,
          config.view_formats,
          slot.usage,
          config.width,
          config.height,
          slot.alpha_opaque,
          slot.preserve_drawing_buffer,
          mode,
        )
      }
    }
  }
}
