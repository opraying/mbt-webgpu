///|
/// - **Overlay**: higher-order
/// Command encoder replay, copies, render/compute passes, and queue submission
/// for `WebGpuExecutor` (`supported_targets = "js"`).

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn begin_encoder(
  self,
  encoder,
  label,
) {
  let enc = self.device.create_command_encoder(label?) catch {
    e => raise js_err(e)
  }
  self.encoders.set(encoder, { encoder: enc, render: None, compute: None, })
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn encode_copy(
  self,
  encoder,
  copy,
) {
  let rec = self.lookup_encoder(encoder)
  match copy {
    BufferToBuffer(
      source~,
      source_offset~,
      destination~,
      destination_offset~,
      size~,
    ) => {
      let s = self.lookup_buffer(source)
      let d = self.lookup_buffer(destination)
      rec.encoder.copy_buffer_to_buffer_double(
        s,
        source_offset.to_double(),
        d,
        destination_offset.to_double(),
        size=size.to_double(),
      ) catch {
        e => raise js_err(e)
      }
    }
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
    ) => {
      let b = self.lookup_buffer(buffer)
      let t = self.lookup_texture(texture)
      let src = js_new_obj()
      js_set(src, "buffer", b.as_any())
      js_set_f64(src, "offset", buffer_offset.to_double())
      match bytes_per_row {
        Some(bpr) => js_set_u32(src, "bytesPerRow", bpr)
        None => ()
      }
      match rows_per_image {
        Some(rpi) => js_set_u32(src, "rowsPerImage", rpi)
        None => ()
      }
      let dst = js_new_obj()
      js_set(dst, "texture", t.as_any())
      js_set_u32(dst, "mipLevel", mip_level)
      let orig = js_new_obj()
      js_set_u32(orig, "x", origin.0)
      js_set_u32(orig, "y", origin.1)
      js_set_u32(orig, "z", origin_z)
      js_set(dst, "origin", orig)
      js_set_str(dst, "aspect", to_web_aspect_str(aspect))
      let layers = if depth_or_array_layers == 0U {
        1U
      } else {
        depth_or_array_layers
      }
      let ext = js_new_obj()
      js_set_u32(ext, "width", width)
      js_set_u32(ext, "height", height)
      js_set_u32(ext, "depthOrArrayLayers", layers)
      let _ = rec.encoder
        .as_any()
        .call_method("copyBufferToTexture", [src, dst, ext]) catch {
          e => raise js_err(e)
        }
    }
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
    ) => {
      let t = self.lookup_texture(texture)
      let b = self.lookup_buffer(buffer)
      let src = js_new_obj()
      js_set(src, "texture", t.as_any())
      js_set_u32(src, "mipLevel", mip_level)
      let orig = js_new_obj()
      js_set_u32(orig, "x", origin.0)
      js_set_u32(orig, "y", origin.1)
      js_set_u32(orig, "z", origin_z)
      js_set(src, "origin", orig)
      js_set_str(src, "aspect", to_web_aspect_str(aspect))
      let dst = js_new_obj()
      js_set(dst, "buffer", b.as_any())
      js_set_f64(dst, "offset", buffer_offset.to_double())
      match bytes_per_row {
        Some(bpr) => js_set_u32(dst, "bytesPerRow", bpr)
        None => ()
      }
      match rows_per_image {
        Some(rpi) => js_set_u32(dst, "rowsPerImage", rpi)
        None => ()
      }
      let layers = if depth_or_array_layers == 0U {
        1U
      } else {
        depth_or_array_layers
      }
      let ext = js_new_obj()
      js_set_u32(ext, "width", width)
      js_set_u32(ext, "height", height)
      js_set_u32(ext, "depthOrArrayLayers", layers)
      let _ = rec.encoder
        .as_any()
        .call_method("copyTextureToBuffer", [src, dst, ext]) catch {
          e => raise js_err(e)
        }
    }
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
    ) => {
      let s = self.lookup_texture(source)
      let d = self.lookup_texture(destination)
      let src = js_new_obj()
      js_set(src, "texture", s.as_any())
      js_set_u32(src, "mipLevel", source_mip_level)
      let sorig = js_new_obj()
      js_set_u32(sorig, "x", source_origin.0)
      js_set_u32(sorig, "y", source_origin.1)
      js_set_u32(sorig, "z", source_origin_z)
      js_set(src, "origin", sorig)
      js_set_str(src, "aspect", to_web_aspect_str(aspect))
      let dst = js_new_obj()
      js_set(dst, "texture", d.as_any())
      js_set_u32(dst, "mipLevel", destination_mip_level)
      let dorig = js_new_obj()
      js_set_u32(dorig, "x", destination_origin.0)
      js_set_u32(dorig, "y", destination_origin.1)
      js_set_u32(dorig, "z", destination_origin_z)
      js_set(dst, "origin", dorig)
      js_set_str(dst, "aspect", to_web_aspect_str(aspect))
      let layers = if depth_or_array_layers == 0U {
        1U
      } else {
        depth_or_array_layers
      }
      let ext = js_new_obj()
      js_set_u32(ext, "width", width)
      js_set_u32(ext, "height", height)
      js_set_u32(ext, "depthOrArrayLayers", layers)
      let _ = rec.encoder
        .as_any()
        .call_method("copyTextureToTexture", [src, dst, ext]) catch {
          e => raise js_err(e)
        }
    }
    ClearBuffer(buffer~, offset~, size~) => {
      let b = self.lookup_buffer(buffer)
      rec.encoder.clear_buffer(
        b,
        offset=offset.to_double(),
        size?=size.map(fn(s) { s.to_double() }),
      ) catch {
        e => raise js_err(e)
      }
    }
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn begin_render_pass(
  self,
  encoder,
  desc,
) {
  let rec = self.lookup_encoder(encoder)
  let pass_desc = js_new_obj()
  match desc.label {
    Some(l) => js_set_str(pass_desc, "label", l)
    None => ()
  }
  let colors = js_new_arr()
  for ca_opt in desc.color_attachments {
    match ca_opt {
      None => js_arr_push(colors, @JsRuntime.null())
      Some(ca) => {
        let att = js_new_obj()
        js_set(att, "view", self.lookup_view(ca.view).as_any())
        match ca.resolve_target {
          Some(rid) =>
            js_set(att, "resolveTarget", self.lookup_view(rid).as_any())
          None => ()
        }
        let clear = js_new_obj()
        js_set_f64(clear, "r", ca.clear.r)
        js_set_f64(clear, "g", ca.clear.g)
        js_set_f64(clear, "b", ca.clear.b)
        js_set_f64(clear, "a", ca.clear.a)
        js_set(att, "clearValue", clear)
        js_set_str(att, "loadOp", to_web_load_op_str(ca.load))
        js_set_str(att, "storeOp", to_web_store_op_str(ca.store))
        js_arr_push(colors, att)
      }
    }
  }
  js_set(pass_desc, "colorAttachments", colors)
  match desc.depth_stencil_attachment {
    None => ()
    Some(d) => {
      let ds = js_new_obj()
      js_set(ds, "view", self.lookup_view(d.view).as_any())
      let fmt_opt = self.view_formats.get(d.view)
      let has_depth = match fmt_opt {
        Some(f) => f.has_depth_aspect()
        None => true
      }
      let has_stencil = match fmt_opt {
        Some(f) => f.has_stencil_aspect()
        None => true
      }
      match d.depth {
        Some(op) => {
          js_set_f64(ds, "depthClearValue", op.clear_value.to_double())
          js_set_str(ds, "depthLoadOp", to_web_load_op_str(op.load))
          js_set_str(ds, "depthStoreOp", to_web_store_op_str(op.store))
          js_set_bool(ds, "depthReadOnly", false)
        }
        None => js_set_bool(ds, "depthReadOnly", has_depth)
      }
      match d.stencil {
        Some(op) => {
          js_set_u32(ds, "stencilClearValue", op.clear_value)
          js_set_str(ds, "stencilLoadOp", to_web_load_op_str(op.load))
          js_set_str(ds, "stencilStoreOp", to_web_store_op_str(op.store))
          js_set_bool(ds, "stencilReadOnly", false)
        }
        None => js_set_bool(ds, "stencilReadOnly", has_stencil)
      }
      js_set(pass_desc, "depthStencilAttachment", ds)
    }
  }
  match desc.occlusion_query_set {
    Some(qid) =>
      match self.query_sets.get(qid) {
        Some(qs) => js_set(pass_desc, "occlusionQuerySet", qs.as_any())
        None => raise @gpu.GpuError::GpuError("unknown query set \{qid}")
      }
    None => ()
  }
  match desc.timestamp_writes {
    Some(tw) =>
      match self.query_sets.get(tw.query_set) {
        Some(qs) => {
          let tw_obj = js_new_obj()
          js_set(tw_obj, "querySet", qs.as_any())
          match tw.beginning_of_pass_write_index {
            Some(i) => js_set_u32(tw_obj, "beginningOfPassWriteIndex", i)
            None => ()
          }
          match tw.end_of_pass_write_index {
            Some(i) => js_set_u32(tw_obj, "endOfPassWriteIndex", i)
            None => ()
          }
          js_set(pass_desc, "timestampWrites", tw_obj)
        }
        None =>
          raise @gpu.GpuError::GpuError("unknown query set \{tw.query_set}")
      }
    None => ()
  }
  let raw_pass = rec.encoder
    .as_any()
    .call_method("beginRenderPass", [pass_desc]) catch {
      e => raise js_err(e)
    }
  rec.render = Some(@JsRuntime.identity(raw_pass))
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn render_command(
  self,
  encoder,
  command,
) {
  let rec = self.lookup_encoder(encoder)
  let pass = match rec.render {
    Some(p) => p
    None => raise @gpu.GpuError::GpuError("no active render pass on \{encoder}")
  }
  try {
    match command {
      SetPipeline(pid) =>
        match self.render_pipelines.get(pid) {
          Some(p) => pass.set_pipeline(p)
          None =>
            raise @gpu.GpuError::GpuError("unknown render pipeline \{pid}")
        }
      SetBindGroup(index~, group~, dynamic_offsets~) =>
        match self.bind_groups.get(group) {
          Some(g) =>
            // Fast path: no per-draw JS offsets array when there are none.
            if dynamic_offsets.is_empty() {
              pass.set_bind_group(index.reinterpret_as_int(), g)
            } else {
              let offs = js_new_arr()
              for o in dynamic_offsets {
                js_arr_push(offs, js_u32(o))
              }
              let _ = pass
                .as_any()
                .call_method("setBindGroup", [js_u32(index), g.as_any(), offs])
            }
          None => raise @gpu.GpuError::GpuError("unknown bind group \{group}")
        }
      SetVertexBuffer(slot~, buffer~, offset~, size~) => {
        let b = self.lookup_buffer(buffer)
        pass.set_vertex_buffer(
          slot.reinterpret_as_int(),
          b,
          offset=offset.to_double(),
          size?=size.map(fn(s) { s.to_double() }),
        )
      }
      SetIndexBuffer(buffer~, format~, offset~, size~) => {
        let b = self.lookup_buffer(buffer)
        pass.set_index_buffer(
          b,
          to_web_index_format(format),
          offset=offset.to_double(),
          size?=size.map(fn(s) { s.to_double() }),
        )
      }
      Draw(vertex_count~, instance_count~, first_vertex~, first_instance~) =>
        pass.draw(
          vertex_count.reinterpret_as_int(),
          instance_count=instance_count.reinterpret_as_int(),
          first_vertex=first_vertex.reinterpret_as_int(),
          first_instance=first_instance.reinterpret_as_int(),
        )
      DrawIndexed(
        index_count~,
        instance_count~,
        first_index~,
        base_vertex~,
        first_instance~,
      ) =>
        pass.draw_indexed(
          index_count.reinterpret_as_int(),
          instance_count=instance_count.reinterpret_as_int(),
          first_index=first_index.reinterpret_as_int(),
          base_vertex~,
          first_instance=first_instance.reinterpret_as_int(),
        )
      DrawIndirect(buffer~, offset~, indexed~) => {
        let b = self.lookup_buffer(buffer)
        if indexed {
          pass.draw_indexed_indirect(b, offset.to_double())
        } else {
          pass.draw_indirect(b, offset.to_double())
        }
      }
      SetViewport(x~, y~, width~, height~, min_depth~, max_depth~) =>
        pass.set_viewport(
          x.to_double(),
          y.to_double(),
          width.to_double(),
          height.to_double(),
          min_depth.to_double(),
          max_depth.to_double(),
        )
      SetScissorRect(x~, y~, width~, height~) =>
        pass.set_scissor_rect(
          x.reinterpret_as_int(),
          y.reinterpret_as_int(),
          width.reinterpret_as_int(),
          height.reinterpret_as_int(),
        )
      SetBlendConstant(color) =>
        pass.set_blend_constant_color(
          @WebGPU.GPUColor::new(color.r, color.g, color.b, color.a),
        )
      SetStencilReference(r) => {
        let _ = pass.as_any().call_method("setStencilReference", [js_u32(r)])
      }
      PushDebugGroup(label) => pass.push_debug_group(label)
      PopDebugGroup => pass.pop_debug_group()
      InsertDebugMarker(label) => pass.insert_debug_marker(label)
      BeginOcclusionQuery(qi) =>
        pass.begin_occlusion_query(qi.reinterpret_as_int())
      EndOcclusionQuery => pass.end_occlusion_query()
      other =>
        raise @gpu.GpuError::GpuError(
          "\{@gpu.command_label(other)} is not a render pass command",
        )
    }
  } catch {
    err => raise @gpu.GpuError::GpuError("\{err}")
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn end_render_pass(
  self,
  encoder,
) {
  let rec = self.lookup_encoder(encoder)
  match rec.render {
    Some(p) => {
      p.end() catch {
        e => raise js_err(e)
      }
      rec.render = None
    }
    None =>
      raise @gpu.GpuError::GpuError(
        "no render pass is open on encoder \{encoder}",
      )
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn begin_compute_pass(
  self,
  encoder,
  desc,
) {
  let rec = self.lookup_encoder(encoder)
  let pass_desc = js_new_obj()
  match desc.label {
    Some(l) => js_set_str(pass_desc, "label", l)
    None => ()
  }
  match desc.timestamp_writes {
    Some(tw) =>
      match self.query_sets.get(tw.query_set) {
        Some(qs) => {
          let tw_obj = js_new_obj()
          js_set(tw_obj, "querySet", qs.as_any())
          match tw.beginning_of_pass_write_index {
            Some(i) => js_set_u32(tw_obj, "beginningOfPassWriteIndex", i)
            None => ()
          }
          match tw.end_of_pass_write_index {
            Some(i) => js_set_u32(tw_obj, "endOfPassWriteIndex", i)
            None => ()
          }
          js_set(pass_desc, "timestampWrites", tw_obj)
        }
        None =>
          raise @gpu.GpuError::GpuError("unknown query set \{tw.query_set}")
      }
    None => ()
  }
  let raw_pass = rec.encoder
    .as_any()
    .call_method("beginComputePass", [pass_desc]) catch {
      e => raise js_err(e)
    }
  rec.compute = Some(@JsRuntime.identity(raw_pass))
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn compute_command(
  self,
  encoder,
  command,
) {
  let rec = self.lookup_encoder(encoder)
  let pass = match rec.compute {
    Some(p) => p
    None =>
      raise @gpu.GpuError::GpuError("no active compute pass on \{encoder}")
  }
  try {
    match command {
      SetPipeline(pid) =>
        match self.compute_pipelines.get(pid) {
          Some(p) => pass.set_pipeline(p)
          None =>
            raise @gpu.GpuError::GpuError("unknown compute pipeline \{pid}")
        }
      SetBindGroup(index~, group~, dynamic_offsets~) =>
        match self.bind_groups.get(group) {
          Some(g) =>
            // Fast path: no per-draw JS offsets array when there are none.
            if dynamic_offsets.is_empty() {
              pass.set_bind_group(index.reinterpret_as_int(), g)
            } else {
              let offs = js_new_arr()
              for o in dynamic_offsets {
                js_arr_push(offs, js_u32(o))
              }
              let _ = pass
                .as_any()
                .call_method("setBindGroup", [js_u32(index), g.as_any(), offs])
            }
          None => raise @gpu.GpuError::GpuError("unknown bind group \{group}")
        }
      DispatchWorkgroups(x~, y~, z~) =>
        pass.dispatch_workgroups(
          x.reinterpret_as_int(),
          workgroup_count_y=y.reinterpret_as_int(),
          workgroup_count_z=z.reinterpret_as_int(),
        )
      DispatchWorkgroupsIndirect(buffer~, offset~) => {
        let b = self.lookup_buffer(buffer)
        pass.dispatch_workgroups_indirect(b, offset.to_double())
      }
      PushDebugGroup(label) => pass.push_debug_group(label)
      PopDebugGroup => pass.pop_debug_group()
      InsertDebugMarker(label) => pass.insert_debug_marker(label)
      other =>
        raise @gpu.GpuError::GpuError(
          "\{@gpu.command_label(other)} is not a compute pass command",
        )
    }
  } catch {
    err => raise @gpu.GpuError::GpuError("\{err}")
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn end_compute_pass(
  self,
  encoder,
) {
  let rec = self.lookup_encoder(encoder)
  match rec.compute {
    Some(p) => {
      p.end() catch {
        e => raise js_err(e)
      }
      rec.compute = None
    }
    None =>
      raise @gpu.GpuError::GpuError(
        "no compute pass is open on encoder \{encoder}",
      )
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn resolve_query_set(
  self,
  encoder,
  query_set,
  first_query,
  query_count,
  destination,
  destination_offset,
) {
  let rec = self.lookup_encoder(encoder)
  let qs = match self.query_sets.get(query_set) {
    Some(q) => q
    None => raise @gpu.GpuError::GpuError("unknown query set \{query_set}")
  }
  let dst = self.lookup_buffer(destination)
  rec.encoder.resolve_query_set(
    qs,
    first_query.reinterpret_as_int(),
    query_count.reinterpret_as_int(),
    dst,
    destination_offset.to_double(),
  ) catch {
    e => raise js_err(e)
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn encoder_debug_marker(
  self,
  encoder,
  marker,
) {
  let rec = self.lookup_encoder(encoder)
  match marker {
    PushDebugGroup(label) =>
      rec.encoder.push_debug_group(label) catch {
        e => raise js_err(e)
      }
    PopDebugGroup =>
      rec.encoder.pop_debug_group() catch {
        e => raise js_err(e)
      }
    InsertDebugMarker(label) =>
      rec.encoder.insert_debug_marker(label) catch {
        e => raise js_err(e)
      }
    other =>
      raise @gpu.GpuError::GpuError(
        "\{@gpu.command_label(other)} is not a debug marker",
      )
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn finish_encoder(
  self,
  encoder,
  command_buffer,
) {
  let rec = self.lookup_encoder(encoder)
  let cb = rec.encoder.finish() catch { e => raise js_err(e) }
  self.command_buffers.set(command_buffer, cb)
  let _ = self.encoders.remove(encoder)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn queue_submit(
  self,
  command_buffers,
  serial,
) {
  let cbs : Array[@WebGPU.GPUCommandBuffer] = []
  for id in command_buffers {
    match self.command_buffers.get(id) {
      Some(cb) => {
        cbs.push(cb)
        let _ = self.command_buffers.remove(id)
      }
      None => ()
    }
  }
  // A failed submit is reported (never swallowed); its serial still counts
  // as submitted so `completed_serial` cannot wedge waiters on it.
  self.queue.submit(cbs) catch {
    e =>
      self.uncaptured.push({
        kind: @gpu.GpuErrorKind::Validation,
        message: "queue.submit (serial \{serial}): \{e}",
      })
  }
  if serial > self.submitted {
    self.submitted = serial
  }
}

///|
/// Arms one `onSubmittedWorkDone` lazily (at most one in flight), like
/// `WgpuExecutor::completed_serial`, instead of one promise per submit.
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn completed_serial(self) {
  if self.completed >= self.submitted {
    return self.completed
  }
  if !self.work_done_pending {
    let target = self.submitted
    let on_done = fn(_) {
      if target > self.completed {
        self.completed = target
      }
      self.work_done_pending = false
    }
    let armed = try {
      let done_promise = self.queue
        .as_any()
        .call_method("onSubmittedWorkDone", [])
      if @JsRuntime.is_nullish(done_promise) ||
        @JsRuntime.js_typeof(done_promise.get("then")) != "function" {
        false
      } else {
        js_promise_then(done_promise, on_done, on_done)
        true
      }
    } catch {
      _ => false
    }
    if armed {
      self.work_done_pending = true
    } else {
      // No work-done signal available: treat submitted work as complete.
      self.completed = target
    }
  }
  self.completed
}
