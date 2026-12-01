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
  let entries = js_new_arr()
  for e in desc.entries {
    let entry = js_new_obj()
    js_set_u32(entry, "binding", e.binding)
    js_set_u32(entry, "visibility", e.visibility)
    match e.layout {
      Buffer(btype) => {
        let buf = js_new_obj()
        let type_ = match btype {
          Uniform => "uniform"
          Storage => "storage"
          ReadOnlyStorage => "read-only-storage"
        }
        js_set_str(buf, "type", type_)
        js_set_bool(buf, "hasDynamicOffset", e.has_dynamic_offset)
        match e.min_binding_size {
          Some(s) => js_set_f64(buf, "minBindingSize", s.to_double())
          None => ()
        }
        js_set(entry, "buffer", buf)
      }
      Sampler(stype) => {
        let smp = js_new_obj()
        let type_ = match stype {
          Filtering => "filtering"
          NonFiltering => "non-filtering"
          Comparison => "comparison"
        }
        js_set_str(smp, "type", type_)
        js_set(entry, "sampler", smp)
      }
      Texture(sample_type~, view_dimension~, multisampled~) => {
        let tex = js_new_obj()
        let st = match sample_type {
          Float => "float"
          UnfilterableFloat => "unfilterable-float"
          Depth => "depth"
          Sint => "sint"
          Uint => "uint"
        }
        js_set_str(tex, "sampleType", st)
        js_set_str(tex, "viewDimension", to_web_view_dim_str(view_dimension))
        js_set_bool(tex, "multisampled", multisampled)
        js_set(entry, "texture", tex)
      }
      StorageTexture(format~, access~, view_dimension~) => {
        let stex = js_new_obj()
        let acc = match access {
          WriteOnly => "write-only"
          ReadOnly => "read-only"
          ReadWrite => "read-write"
        }
        js_set_str(stex, "access", acc)
        js_set_str(stex, "format", format.name())
        js_set_str(stex, "viewDimension", to_web_view_dim_str(view_dimension))
        js_set(entry, "storageTexture", stex)
      }
    }
    js_arr_push(entries, entry)
  }
  let bgl_desc = js_new_obj()
  match desc.label {
    Some(l) => js_set_str(bgl_desc, "label", l)
    None => ()
  }
  js_set(bgl_desc, "entries", entries)
  let raw = self.device
    .as_any()
    .call_method("createBindGroupLayout", [bgl_desc]) catch {
      e => raise js_err(e)
    }
  self.bind_group_layouts.set(handle, @JsRuntime.identity(raw))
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
  let entries = js_new_arr()
  for e in desc.entries {
    let entry = js_new_obj()
    js_set_u32(entry, "binding", e.binding)
    match e.resource {
      Buffer(buffer~, offset~, size~) => {
        let res = js_new_obj()
        js_set(res, "buffer", self.lookup_buffer(buffer).as_any())
        js_set_f64(res, "offset", offset.to_double())
        match size {
          Some(s) => js_set_f64(res, "size", s.to_double())
          None => ()
        }
        js_set(entry, "resource", res)
      }
      TextureView(vid) | StorageTextureView(vid) =>
        js_set(entry, "resource", self.lookup_view(vid).as_any())
      Sampler(sid) => {
        let smp = match self.samplers.get(sid) {
          Some(s) => s
          None => raise @gpu.GpuError::GpuError("unknown sampler \{sid}")
        }
        js_set(entry, "resource", smp.as_any())
      }
    }
    js_arr_push(entries, entry)
  }
  let bg_desc = js_new_obj()
  match desc.label {
    Some(l) => js_set_str(bg_desc, "label", l)
    None => ()
  }
  js_set(bg_desc, "layout", layout.as_any())
  js_set(bg_desc, "entries", entries)
  let raw = self.device.as_any().call_method("createBindGroup", [bg_desc]) catch {
      e => raise js_err(e)
    }
  self.bind_groups.set(handle, @JsRuntime.identity(raw))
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
  let rp_desc = js_new_obj()
  match desc.label {
    Some(l) => js_set_str(rp_desc, "label", l)
    None => ()
  }
  if desc.layout == 0U {
    js_set_str(rp_desc, "layout", "auto")
  } else {
    match self.pipeline_layouts.get(desc.layout) {
      Some(pl) => js_set(rp_desc, "layout", pl.as_any())
      None =>
        raise @gpu.GpuError::GpuError("unknown pipeline layout \{desc.layout}")
    }
  }
  let vbufs = js_new_arr()
  for vb in desc.vertex_buffers {
    let attrs = js_new_arr()
    for a in vb.attributes {
      let attr = js_new_obj()
      js_set_str(attr, "format", a.format.name())
      js_set_f64(attr, "offset", a.offset.to_double())
      js_set_u32(attr, "shaderLocation", a.shader_location)
      js_arr_push(attrs, attr)
    }
    let sm = match vb.step_mode {
      Vertex => "vertex"
      Instance => "instance"
    }
    let vbo = js_new_obj()
    js_set_f64(vbo, "arrayStride", vb.array_stride.to_double())
    js_set_str(vbo, "stepMode", sm)
    js_set(vbo, "attributes", attrs)
    js_arr_push(vbufs, vbo)
  }
  let vertex = js_new_obj()
  js_set(vertex, "module", v_mod.as_any())
  js_set_str(vertex, "entryPoint", desc.vertex_entry_point)
  js_set(vertex, "buffers", vbufs)
  js_set(rp_desc, "vertex", vertex)
  match desc.fragment {
    None => ()
    Some(frag) => {
      let f_mod = match self.shaders.get(frag.shader) {
        Some(m) => m
        None =>
          raise @gpu.GpuError::GpuError(
            "unknown fragment shader \{frag.shader}",
          )
      }
      let targets = js_new_arr()
      for t_opt in frag.targets {
        match t_opt {
          None => js_arr_push(targets, @JsRuntime.null())
          Some(t) => {
            let _ = to_web_texture_format(t.format)
            let to = js_new_obj()
            js_set_str(to, "format", t.format.name())
            js_set_u32(to, "writeMask", t.write_mask)
            match t.blend {
              Some(b) => {
                let bo = js_new_obj()
                let co = js_new_obj()
                js_set_str(co, "operation", to_web_blend_op(b.color.operation))
                js_set_str(
                  co,
                  "srcFactor",
                  to_web_blend_factor(b.color.src_factor),
                )
                js_set_str(
                  co,
                  "dstFactor",
                  to_web_blend_factor(b.color.dst_factor),
                )
                let ao = js_new_obj()
                js_set_str(ao, "operation", to_web_blend_op(b.alpha.operation))
                js_set_str(
                  ao,
                  "srcFactor",
                  to_web_blend_factor(b.alpha.src_factor),
                )
                js_set_str(
                  ao,
                  "dstFactor",
                  to_web_blend_factor(b.alpha.dst_factor),
                )
                js_set(bo, "color", co)
                js_set(bo, "alpha", ao)
                js_set(to, "blend", bo)
              }
              None => ()
            }
            js_arr_push(targets, to)
          }
        }
      }
      let f_obj = js_new_obj()
      js_set(f_obj, "module", f_mod.as_any())
      js_set_str(f_obj, "entryPoint", frag.entry_point)
      js_set(f_obj, "targets", targets)
      js_set(rp_desc, "fragment", f_obj)
    }
  }
  let prim = js_new_obj()
  js_set_str(prim, "topology", to_web_topology_str(desc.primitive.topology))
  match desc.primitive.strip_index_format {
    Some(f) => js_set_str(prim, "stripIndexFormat", to_web_index_format_str(f))
    None => ()
  }
  js_set_str(
    prim,
    "frontFace",
    match desc.primitive.front_face {
      CCW => "ccw"
      CW => "cw"
    },
  )
  js_set_str(
    prim,
    "cullMode",
    match desc.primitive.cull_mode {
      NoCull => "none"
      Front => "front"
      Back => "back"
    },
  )
  js_set_bool(prim, "unclippedDepth", desc.primitive.unclipped_depth)
  js_set(rp_desc, "primitive", prim)
  match desc.depth_stencil {
    None => ()
    Some(d) => {
      let _ = to_web_texture_format(d.format)
      let ds = js_new_obj()
      js_set_str(ds, "format", d.format.name())
      js_set_bool(ds, "depthWriteEnabled", d.depth_write_enabled)
      js_set_str(ds, "depthCompare", to_web_compare_str(d.depth_compare))
      js_set(ds, "stencilFront", to_web_stencil_face_obj(d.stencil_front))
      js_set(ds, "stencilBack", to_web_stencil_face_obj(d.stencil_back))
      js_set_u32(ds, "stencilReadMask", d.stencil_read_mask)
      js_set_u32(ds, "stencilWriteMask", d.stencil_write_mask)
      js_set_int(ds, "depthBias", d.depth_bias)
      js_set_f64(
        ds,
        "depthBiasSlopeScale",
        d.depth_bias_slope_scale.to_double(),
      )
      js_set_f64(ds, "depthBiasClamp", d.depth_bias_clamp.to_double())
      js_set(rp_desc, "depthStencil", ds)
    }
  }
  let ms = js_new_obj()
  js_set_u32(ms, "count", desc.multisample.count)
  js_set_u32(ms, "mask", desc.multisample.mask)
  js_set_bool(
    ms,
    "alphaToCoverageEnabled",
    desc.multisample.alpha_to_coverage_enabled,
  )
  js_set(rp_desc, "multisample", ms)
  let raw = self.device.as_any().call_method("createRenderPipeline", [rp_desc]) catch {
      e => raise js_err(e)
    }
  self.render_pipelines.set(handle, @JsRuntime.identity(raw))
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
  let view = bytes_view_to_uint8array(data)
  let _ = self.queue
    .as_any()
    .call_method("writeBuffer", [
      buf.as_any(),
      @JsRuntime.any(offset.to_double()),
      view,
    ]) catch {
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
      let bytes = try {
        let ab = staging
          .as_any()
          .call_method("getMappedRange", [
            @JsRuntime.any(0.0),
            @JsRuntime.any(size.to_double()),
          ])
        js_arraybuffer_to_bytes(ab)
      } catch {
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
extern "js" fn js_arraybuffer_to_bytes(ab : @JsRuntime.Any) -> Bytes =
  #| (ab) => new Uint8Array(ab.slice(0))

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
  self.texture_formats.set(handle, desc.format)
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
      let view_desc = to_web_view_desc_obj(d)
      let raw = tex.as_any().call_method("createView", [view_desc]) catch {
          e => raise js_err(e)
        }
      @JsRuntime.identity(raw)
    }
    None => tex.create_view() catch { e => raise js_err(e) }
  }
  self.views.set(view, v)
  let resolved_format = match desc {
    Some({ format: Some(f), .. }) => Some(f)
    _ => self.texture_formats.get(texture)
  }
  match resolved_format {
    Some(f) => self.view_formats.set(view, f)
    None => ()
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn release_view(self, view) {
  let _ = self.views.remove(view)
  let _ = self.view_formats.remove(view)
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
      let _ = self.texture_formats.remove(handle)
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
  let view = bytes_view_to_uint8array(data)
  let dst = js_new_obj()
  js_set(dst, "texture", tex.as_any())
  js_set_u32(dst, "mipLevel", desc.mip_level)
  let origin = js_new_obj()
  js_set_u32(origin, "x", desc.x)
  js_set_u32(origin, "y", desc.y)
  js_set_u32(origin, "z", 0U)
  js_set(dst, "origin", origin)
  let layout = js_new_obj()
  js_set_u32(layout, "bytesPerRow", desc.bytes_per_row)
  js_set_u32(layout, "rowsPerImage", desc.height)
  let size = js_new_obj()
  js_set_u32(size, "width", desc.width)
  js_set_u32(size, "height", desc.height)
  js_set_u32(size, "depthOrArrayLayers", 1U)
  let _ = self.queue
    .as_any()
    .call_method("writeTexture", [dst, view, layout, size]) catch {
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
