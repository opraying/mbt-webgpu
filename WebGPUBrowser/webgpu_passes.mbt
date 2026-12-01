///|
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
      width~,
      height~,
    ) => {
      let b = self.lookup_buffer(buffer)
      let t = self.lookup_texture(texture)
      rec.encoder.copy_buffer_to_texture_typed(
        buffer=b,
        offset=buffer_offset.to_double(),
        bytes_per_row?=bytes_per_row.map(fn(v) { v.reinterpret_as_int() }),
        rows_per_image?=rows_per_image.map(fn(v) { v.reinterpret_as_int() }),
        texture=t,
        mip_level=mip_level.reinterpret_as_int(),
        origin=@WebGPU.GPUOrigin3D::new(
          x=origin.0.reinterpret_as_int(),
          y=origin.1.reinterpret_as_int(),
        ),
        copy_size=@WebGPU.GPUExtent3D::new(
          width=width.reinterpret_as_int(),
          height=height.reinterpret_as_int(),
        ),
      ) catch {
        e => raise js_err(e)
      }
    }
    TextureToBuffer(
      texture~,
      mip_level~,
      origin~,
      width~,
      height~,
      buffer~,
      buffer_offset~,
      bytes_per_row~,
      rows_per_image~,
    ) => {
      let t = self.lookup_texture(texture)
      let b = self.lookup_buffer(buffer)
      rec.encoder.copy_texture_to_buffer_typed(
        texture=t,
        mip_level=mip_level.reinterpret_as_int(),
        origin=@WebGPU.GPUOrigin3D::new(
          x=origin.0.reinterpret_as_int(),
          y=origin.1.reinterpret_as_int(),
        ),
        buffer=b,
        offset=buffer_offset.to_double(),
        bytes_per_row?=bytes_per_row.map(fn(v) { v.reinterpret_as_int() }),
        rows_per_image?=rows_per_image.map(fn(v) { v.reinterpret_as_int() }),
        copy_size=@WebGPU.GPUExtent3D::new(
          width=width.reinterpret_as_int(),
          height=height.reinterpret_as_int(),
        ),
      ) catch {
        e => raise js_err(e)
      }
    }
    TextureToTexture(
      source~,
      source_mip_level~,
      source_origin~,
      destination~,
      destination_mip_level~,
      destination_origin~,
      width~,
      height~,
    ) => {
      let s = self.lookup_texture(source)
      let d = self.lookup_texture(destination)
      rec.encoder.copy_texture_to_texture_typed(
        source=s,
        source_mip_level=source_mip_level.reinterpret_as_int(),
        source_origin=@WebGPU.GPUOrigin3D::new(
          x=source_origin.0.reinterpret_as_int(),
          y=source_origin.1.reinterpret_as_int(),
        ),
        destination=d,
        destination_mip_level=destination_mip_level.reinterpret_as_int(),
        destination_origin=@WebGPU.GPUOrigin3D::new(
          x=destination_origin.0.reinterpret_as_int(),
          y=destination_origin.1.reinterpret_as_int(),
        ),
        copy_size=@WebGPU.GPUExtent3D::new(
          width=width.reinterpret_as_int(),
          height=height.reinterpret_as_int(),
        ),
      ) catch {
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
  let colors : Array[@WebGPU.GPURenderPassColorAttachment?] = []
  for ca_opt in desc.color_attachments {
    match ca_opt {
      None => colors.push(None)
      Some(ca) => {
        let view = self.lookup_view(ca.view)
        let resolve_target = match ca.resolve_target {
          Some(rid) => Some(self.lookup_view(rid))
          None => None
        }
        colors.push(
          Some(
            @WebGPU.GPURenderPassColorAttachment::new(
              view~,
              resolve_target?,
              clear_value=@WebGPU.GPUColor::new(
                ca.clear.r,
                ca.clear.g,
                ca.clear.b,
                ca.clear.a,
              ),
              load_op=to_web_load_op(ca.load),
              store_op=to_web_store_op(ca.store),
            ),
          ),
        )
      }
    }
  }
  let ds : @WebGPU.GPURenderPassDepthStencilAttachment? = match
    desc.depth_stencil_attachment {
    None => None
    Some(d) =>
      Some(
        @WebGPU.GPURenderPassDepthStencilAttachment::new(
          view=self.lookup_view(d.view),
          depth_clear_value?=d.depth.map(fn(op) { op.clear_value.to_double() }),
          depth_load_op?=d.depth.map(fn(op) { to_web_load_op(op.load) }),
          depth_store_op?=d.depth.map(fn(op) { to_web_store_op(op.store) }),
          depth_read_only=d.depth is None,
          stencil_clear_value?=d.stencil.map(fn(op) {
            op.clear_value.reinterpret_as_int()
          }),
          stencil_load_op?=d.stencil.map(fn(op) { to_web_load_op(op.load) }),
          stencil_store_op?=d.stencil.map(fn(op) { to_web_store_op(op.store) }),
          stencil_read_only=d.stencil is None,
        ),
      )
  }
  let pass = rec.encoder.begin_render_pass_typed(
    label?=desc.label,
    color_attachments=colors,
    depth_stencil_attachment?=ds,
  ) catch {
    e => raise js_err(e)
  }
  rec.render = Some(pass)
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
          Some(g) => {
            let offs = dynamic_offsets.map(fn(o) { o.reinterpret_as_int() })
            pass.set_bind_group(
              index.reinterpret_as_int(),
              g,
              dynamic_offsets=offs,
            )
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
      SetStencilReference(r) =>
        pass.set_stencil_reference(r.reinterpret_as_int())
      PushDebugGroup(label) => pass.push_debug_group(label)
      PopDebugGroup => pass.pop_debug_group()
      InsertDebugMarker(label) => pass.insert_debug_marker(label)
      BeginOcclusionQuery(qi) =>
        pass.begin_occlusion_query(qi.reinterpret_as_int())
      EndOcclusionQuery => pass.end_occlusion_query()
      _ => ()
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
    None => ()
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn begin_compute_pass(
  self,
  encoder,
  desc,
) {
  let rec = self.lookup_encoder(encoder)
  let pass = rec.encoder.begin_compute_pass(label?=desc.label) catch {
    e => raise js_err(e)
  }
  rec.compute = Some(pass)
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
          Some(g) => {
            let offs = dynamic_offsets.map(fn(o) { o.reinterpret_as_int() })
            pass.set_bind_group(
              index.reinterpret_as_int(),
              g,
              dynamic_offsets=offs,
            )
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
      _ => ()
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
    None => ()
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
    _ => ()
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
  self.queue.submit(cbs) catch {
    _ => ()
  }
  try {
    let done_promise = self.queue
      .as_any()
      .call_method("onSubmittedWorkDone", [])
    js_promise_then(
      done_promise,
      fn(_) { if serial > self.completed { self.completed = serial } },
      fn(_) { () },
    )
  } catch {
    _ => ()
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn completed_serial(self) {
  self.completed
}
