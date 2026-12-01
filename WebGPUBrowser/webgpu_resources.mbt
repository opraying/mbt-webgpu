///|
/// Shader, bind group, pipeline, buffer, texture, sampler, and query resource
/// management for `WebGpuExecutor` (`supported_targets = "js"`).

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_shader(
  self,
  handle,
  label,
  code,
) {
  let sm = self.device.create_shader_module(label?, code~) catch {
    e => raise js_err(e)
  }
  self.shaders.set(handle, sm)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn shader_compilation_info(
  _self,
  _handle,
) {
  []
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_bind_group_layout(
  self,
  handle,
  desc,
) {
  let entries : Array[@WebGPU.GPUBindGroupLayoutEntry] = []
  for e in desc.entries {
    let binding = e.binding.reinterpret_as_int()
    let visibility = e.visibility.reinterpret_as_int()
    let entry = match e.layout {
      Buffer(btype) => {
        let type_ = match btype {
          Uniform => "uniform"
          Storage => "storage"
          ReadOnlyStorage => "read-only-storage"
        }
        @WebGPU.GPUBindGroupLayoutEntry::buffer(
          binding~,
          visibility~,
          type_~,
          has_dynamic_offset=e.has_dynamic_offset,
          min_binding_size?=e.min_binding_size.map(fn(s) { s.to_int() }),
        )
      }
      Sampler(stype) => {
        let type_ = match stype {
          Filtering => "filtering"
          NonFiltering => "non-filtering"
          Comparison => "comparison"
        }
        @WebGPU.GPUBindGroupLayoutEntry::sampler(binding~, visibility~, type_~)
      }
      Texture(sample_type~, view_dimension~, multisampled~) => {
        let st = match sample_type {
          Float => "float"
          UnfilterableFloat => "unfilterable-float"
          Depth => "depth"
          Sint => "sint"
          Uint => "uint"
        }
        @WebGPU.GPUBindGroupLayoutEntry::texture(
          binding~,
          visibility~,
          sample_type=st,
          view_dimension=to_web_view_dim_str(view_dimension),
          multisampled~,
        )
      }
      StorageTexture(format~, access~, view_dimension~) => {
        let acc = match access {
          WriteOnly => "write-only"
          ReadOnly => "read-only"
          ReadWrite => "read-write"
        }
        @WebGPU.GPUBindGroupLayoutEntry::storage_texture(
          binding~,
          visibility~,
          access=acc,
          format=format.name(),
          view_dimension=to_web_view_dim_str(view_dimension),
        )
      }
    }
    entries.push(entry)
  }
  let bgl = self.device.create_bind_group_layout_typed(
    label?=desc.label,
    entries~,
  ) catch {
    e => raise js_err(e)
  }
  self.bind_group_layouts.set(handle, bgl)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_pipeline_layout(
  self,
  handle,
  desc,
) {
  let bgls : Array[@WebGPU.GPUBindGroupLayout] = []
  for id in desc.bind_group_layouts {
    match self.bind_group_layouts.get(id) {
      Some(bgl) => bgls.push(bgl)
      None => raise @gpu.GpuError::GpuError("unknown bind group layout \{id}")
    }
  }
  let pl = self.device.create_pipeline_layout(
    label?=desc.label,
    bind_group_layouts=bgls,
  ) catch {
    e => raise js_err(e)
  }
  self.pipeline_layouts.set(handle, pl)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_bind_group(
  self,
  handle,
  desc,
) {
  let layout = match self.bind_group_layouts.get(desc.layout) {
    Some(l) => l
    None =>
      raise @gpu.GpuError::GpuError("unknown bind group layout \{desc.layout}")
  }
  let entries : Array[@WebGPU.GPUBindGroupEntry] = []
  for e in desc.entries {
    let binding = e.binding.reinterpret_as_int()
    let entry = match e.resource {
      Buffer(buffer~, offset~, size~) =>
        @WebGPU.GPUBindGroupEntry::buffer(
          binding~,
          buffer=self.lookup_buffer(buffer),
          offset=offset.to_int(),
          size?=size.map(fn(s) { s.to_int() }),
        )
      TextureView(vid) | StorageTextureView(vid) =>
        @WebGPU.GPUBindGroupEntry::texture_view(
          binding~,
          view=self.lookup_view(vid),
        )
      Sampler(sid) => {
        let smp = match self.samplers.get(sid) {
          Some(s) => s
          None => raise @gpu.GpuError::GpuError("unknown sampler \{sid}")
        }
        @WebGPU.GPUBindGroupEntry::sampler(binding~, sampler=smp)
      }
    }
    entries.push(entry)
  }
  let bg = self.device.create_bind_group_typed(
    label?=desc.label,
    layout~,
    entries~,
  ) catch {
    e => raise js_err(e)
  }
  self.bind_groups.set(handle, bg)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_render_pipeline(
  self,
  handle,
  desc,
) {
  let v_mod = match self.shaders.get(desc.vertex_module) {
    Some(m) => m
    None =>
      raise @gpu.GpuError::GpuError(
        "unknown vertex shader \{desc.vertex_module}",
      )
  }
  let layout : @WebGPU.GPUPipelineLayoutMode = if desc.layout == 0U {
    @WebGPU.GPUPipelineLayoutMode::Auto
  } else {
    match self.pipeline_layouts.get(desc.layout) {
      Some(pl) => @WebGPU.GPUPipelineLayoutMode::Explicit(pl)
      None =>
        raise @gpu.GpuError::GpuError("unknown pipeline layout \{desc.layout}")
    }
  }
  let vbufs : Array[@WebGPU.GPUVertexBufferLayout] = []
  for vb in desc.vertex_buffers {
    let attrs : Array[@WebGPU.GPUVertexAttribute] = []
    for a in vb.attributes {
      attrs.push(
        @WebGPU.GPUVertexAttribute::new(
          format=a.format.name(),
          offset=a.offset.to_int(),
          shader_location=a.shader_location.reinterpret_as_int(),
        ),
      )
    }
    let sm = match vb.step_mode {
      Vertex => "vertex"
      Instance => "instance"
    }
    vbufs.push(
      @WebGPU.GPUVertexBufferLayout::new(
        array_stride=vb.array_stride.to_int(),
        step_mode=sm,
        attributes=attrs,
      ),
    )
  }
  let vertex = @WebGPU.GPUVertexState::new(
    shader=v_mod,
    entry_point=desc.vertex_entry_point,
    buffers=vbufs,
  )
  let fragment : @WebGPU.GPUFragmentState? = match desc.fragment {
    None => None
    Some(frag) => {
      let f_mod = match self.shaders.get(frag.shader) {
        Some(m) => m
        None =>
          raise @gpu.GpuError::GpuError(
            "unknown fragment shader \{frag.shader}",
          )
      }
      let targets : Array[@WebGPU.GPUColorTargetState?] = []
      for t_opt in frag.targets {
        match t_opt {
          None => targets.push(None)
          Some(t) => {
            let blend = t.blend.map(fn(b) {
              @WebGPU.GPUBlendState::new(
                color=@WebGPU.GPUBlendComponent::new(
                  operation=to_web_blend_op(b.color.operation),
                  src_factor=to_web_blend_factor(b.color.src_factor),
                  dst_factor=to_web_blend_factor(b.color.dst_factor),
                ),
                alpha=@WebGPU.GPUBlendComponent::new(
                  operation=to_web_blend_op(b.alpha.operation),
                  src_factor=to_web_blend_factor(b.alpha.src_factor),
                  dst_factor=to_web_blend_factor(b.alpha.dst_factor),
                ),
              )
            })
            targets.push(
              Some(
                @WebGPU.GPUColorTargetState::new(
                  format=to_web_texture_format(t.format),
                  blend?,
                  write_mask=t.write_mask.reinterpret_as_int(),
                ),
              ),
            )
          }
        }
      }
      Some(
        @WebGPU.GPUFragmentState::new(
          shader=f_mod,
          entry_point=frag.entry_point,
          targets~,
        ),
      )
    }
  }
  let prim = @WebGPU.GPUPrimitiveState::new(
    topology=to_web_topology(desc.primitive.topology),
    strip_index_format?=desc.primitive.strip_index_format.map(
      to_web_index_format,
    ),
    front_face=match desc.primitive.front_face {
      CCW => @WebGPU.GPUFrontFace::Ccw
      CW => @WebGPU.GPUFrontFace::Cw
    },
    cull_mode=match desc.primitive.cull_mode {
      NoCull => @WebGPU.GPUCullMode::None
      Front => @WebGPU.GPUCullMode::Front
      Back => @WebGPU.GPUCullMode::Back
    },
    unclipped_depth=desc.primitive.unclipped_depth,
  )
  let ds : @WebGPU.GPUDepthStencilState? = match desc.depth_stencil {
    None => None
    Some(d) =>
      Some(
        @WebGPU.GPUDepthStencilState::new(
          format=to_web_texture_format(d.format),
          depth_write_enabled=d.depth_write_enabled,
          depth_compare=to_web_compare(d.depth_compare),
          depth_bias=d.depth_bias,
          depth_bias_slope_scale=d.depth_bias_slope_scale.to_double(),
          depth_bias_clamp=d.depth_bias_clamp.to_double(),
        ),
      )
  }
  let ms = @WebGPU.GPUMultisampleState::new(
    count=desc.multisample.count.reinterpret_as_int(),
    mask=desc.multisample.mask.reinterpret_as_int(),
    alpha_to_coverage_enabled=desc.multisample.alpha_to_coverage_enabled,
  )
  let rp = self.device.create_render_pipeline_typed(
    label?=desc.label,
    layout~,
    vertex~,
    primitive=prim,
    depth_stencil?=ds,
    multisample=ms,
    fragment?,
  ) catch {
    e => raise js_err(e)
  }
  self.render_pipelines.set(handle, rp)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_compute_pipeline(
  self,
  handle,
  desc,
) {
  let shader = match self.shaders.get(desc.shader) {
    Some(m) => m
    None =>
      raise @gpu.GpuError::GpuError("unknown compute shader \{desc.shader}")
  }
  let layout : @WebGPU.GPUPipelineLayoutMode = if desc.layout == 0U {
    @WebGPU.GPUPipelineLayoutMode::Auto
  } else {
    match self.pipeline_layouts.get(desc.layout) {
      Some(pl) => @WebGPU.GPUPipelineLayoutMode::Explicit(pl)
      None =>
        raise @gpu.GpuError::GpuError("unknown pipeline layout \{desc.layout}")
    }
  }
  let cp = self.device.create_compute_pipeline_typed(
    label?=desc.label,
    layout~,
    shader~,
    entry_point=desc.entry_point,
  ) catch {
    e => raise js_err(e)
  }
  self.compute_pipelines.set(handle, cp)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_buffer(
  self,
  handle,
  desc,
) {
  let buf = self.device.create_buffer(
    label?=desc.label,
    size=desc.size.to_double(),
    usage=desc.usage.reinterpret_as_int(),
  ) catch {
    e => raise js_err(e)
  }
  self.buffers.set(handle, buf)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn write_buffer(
  self,
  handle,
  offset,
  data,
) {
  let buf = self.lookup_buffer(handle)
  let bytes = bytes_from_view(data)
  self.queue.write_buffer_bytes(buf, offset.to_double(), bytes) catch {
    e => raise js_err(e)
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn read_buffer(
  _self,
  _handle,
  _offset,
  _size,
) {
  raise @gpu.GpuError::GpuError(
    "synchronous read_buffer unsupported on browser WebGPU",
  )
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn map_read_begin(
  self,
  id,
  buffer,
  offset,
  size,
) {
  let src = self.lookup_buffer(buffer)
  let staging = self.device.create_buffer(
    size=size.to_double(),
    usage=@WebGPU.BUFFER_USAGE_MAP_READ | @WebGPU.BUFFER_USAGE_COPY_DST,
  ) catch {
    e => raise js_err(e)
  }
  let enc = self.device.create_command_encoder() catch { e => raise js_err(e) }
  enc.copy_buffer_to_buffer_double(
    src,
    offset.to_double(),
    staging,
    0.0,
    size=size.to_double(),
  ) catch {
    e => raise js_err(e)
  }
  let cb = enc.finish() catch { e => raise js_err(e) }
  self.queue.submit_one(cb) catch {
    e => raise js_err(e)
  }
  let slot : WebMapSlot = { staging, status: @gpu.MapReadStatus::Pending, }
  self.maps.set(id, slot)
  let promise = staging
    .as_any()
    .call_method("mapAsync", [
      @JsRuntime.any(@WebGPU.MAP_MODE_READ),
      @JsRuntime.any(0.0),
      @JsRuntime.any(size.to_double()),
    ]) catch {
      e => raise js_err(e)
    }
  js_promise_then(
    promise,
    fn(_) {
      let bytes = staging.get_mapped_range_bytes(offset=0, size=size.to_int()) catch {
        _ => {
          slot.status = @gpu.MapReadStatus::Failed
          return
        }
      }
      staging.unmap() catch {
        _ => ()
      }
      slot.status = @gpu.MapReadStatus::Ready(bytes)
    },
    fn(_) { slot.status = @gpu.MapReadStatus::Failed },
  )
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn map_read_poll(self, id) {
  match self.maps.get(id) {
    Some(slot) => slot.status
    None => @gpu.MapReadStatus::Failed
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn map_read_cancel(self, id) {
  match self.maps.get(id) {
    Some(slot) => {
      slot.staging.destroy() catch {
        _ => ()
      }
      let _ = self.maps.remove(id)
    }
    None => ()
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn destroy_buffer(
  self,
  handle,
) {
  match self.buffers.get(handle) {
    Some(b) => {
      b.destroy() catch {
        _ => ()
      }
      let _ = self.buffers.remove(handle)
    }
    None => ()
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_texture(
  self,
  handle,
  desc,
) {
  let fmt = to_web_texture_format(desc.format)
  let vfs : Array[@WebGPU.GPUTextureFormat] = []
  for vf in desc.view_formats {
    vfs.push(to_web_texture_format(vf))
  }
  let size = @WebGPU.GPUExtent3D::new(
    width=desc.width.reinterpret_as_int(),
    height=desc.height.reinterpret_as_int(),
    depth_or_array_layers=desc.depth_or_array_layers.reinterpret_as_int(),
  ).to_js_any()
  let tex = self.device.create_texture(
    label?=desc.label,
    size~,
    mip_level_count=desc.mip_level_count.reinterpret_as_int(),
    sample_count=desc.sample_count.reinterpret_as_int(),
    dimension=to_web_texture_dim(desc.dimension),
    format=fmt,
    usage=desc.usage.reinterpret_as_int(),
    view_formats=vfs,
  ) catch {
    e => raise js_err(e)
  }
  self.textures.set(handle, tex)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_texture_view(
  self,
  view,
  texture,
  desc,
) {
  let tex = self.lookup_texture(texture)
  let v = match desc {
    Some(d) => {
      let fmt = match d.format {
        Some(f) => Some(to_web_texture_format(f))
        None => None
      }
      tex.create_view(
        label?=d.label,
        format?=fmt,
        dimension?=d.dimension.map(to_web_view_dimension),
        aspect=to_web_aspect(d.aspect),
        base_mip_level=d.base_mip_level.reinterpret_as_int(),
        mip_level_count?=d.mip_level_count.map(fn(c) { c.reinterpret_as_int() }),
        base_array_layer=d.base_array_layer.reinterpret_as_int(),
        array_layer_count?=d.array_layer_count.map(fn(c) {
          c.reinterpret_as_int()
        }),
      ) catch {
        e => raise js_err(e)
      }
    }
    None => tex.create_view() catch { e => raise js_err(e) }
  }
  self.views.set(view, v)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn release_view(self, view) {
  let _ = self.views.remove(view)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn destroy_texture(
  self,
  handle,
) {
  match self.textures.get(handle) {
    Some(t) => {
      t.destroy() catch {
        _ => ()
      }
      let _ = self.textures.remove(handle)
    }
    None => ()
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn write_texture(
  self,
  desc,
  data,
) {
  let tex = self.lookup_texture(desc.texture)
  let bytes = bytes_from_view(data)
  self.queue.write_texture_bytes(
    texture=tex,
    data=bytes,
    width=desc.width.reinterpret_as_int(),
    height=desc.height.reinterpret_as_int(),
    bytes_per_row=desc.bytes_per_row.reinterpret_as_int(),
    rows_per_image=desc.height.reinterpret_as_int(),
    mip_level=desc.mip_level.reinterpret_as_int(),
    origin=@WebGPU.GPUOrigin3D::new(
      x=desc.x.reinterpret_as_int(),
      y=desc.y.reinterpret_as_int(),
    ),
  ) catch {
    e => raise js_err(e)
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn read_texture_rgba8(
  _self,
  _texture,
  _width,
  _height,
) {
  raise @gpu.GpuError::GpuError(
    "synchronous read_texture_rgba8 unsupported on browser WebGPU",
  )
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_sampler(
  self,
  handle,
  desc,
) {
  let s = self.device.create_sampler(
    label?=desc.label,
    address_mode_u=to_web_address_mode(desc.address_mode_u),
    address_mode_v=to_web_address_mode(desc.address_mode_v),
    address_mode_w=to_web_address_mode(desc.address_mode_w),
    mag_filter=to_web_filter_mode(desc.mag_filter),
    min_filter=to_web_filter_mode(desc.min_filter),
    mipmap_filter=to_web_mipmap_filter(desc.mipmap_filter),
    lod_min_clamp=desc.lod_min_clamp.to_double(),
    lod_max_clamp=desc.lod_max_clamp.to_double(),
    compare?=desc.compare.map(to_web_compare),
    max_anisotropy=desc.max_anisotropy.reinterpret_as_int(),
  ) catch {
    e => raise js_err(e)
  }
  self.samplers.set(handle, s)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_query_set(
  self,
  handle,
  desc,
) {
  let qt = match desc.type_ {
    Occlusion => @WebGPU.GPUQueryType::Occlusion
    Timestamp => @WebGPU.GPUQueryType::Timestamp
  }
  let qs = self.device.create_query_set(
    label?=desc.label,
    type_=qt,
    count=desc.count.reinterpret_as_int(),
  ) catch {
    e => raise js_err(e)
  }
  self.query_sets.set(handle, qs)
}
