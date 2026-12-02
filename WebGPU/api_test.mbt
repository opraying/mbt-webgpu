///|
test "WebGPU version string" {
  assert_eq(@WebGPU.version(), "0.6.0")
}

///|
test "high-level GpuDevice compute workflow on FakeExecutor" {
  let fake = @WebGPU.FakeExecutor::new()
  let ctx = @WebGPU.GpuContext::new(fake)
  let device = ctx.device()
  assert_eq(ctx.facts().backend, "fake")

  let buf = device.create_buffer(
    size=16UL,
    usage=@WebGPU.BUFFER_USAGE_STORAGE |
      @WebGPU.BUFFER_USAGE_COPY_SRC |
      @WebGPU.BUFFER_USAGE_COPY_DST,
    label="data",
  )
  buf.write(b"\x01\x00\x00\x00\x02\x00\x00\x00\x03\x00\x00\x00\x04\x00\x00\x00")
  let shader = device.create_shader_module(
    "@compute @workgroup_size(4) fn main() {}",
    label="double",
  )
  let bgl = device.create_bind_group_layout([
    {
      binding: 0U,
      visibility: @WebGPU.SHADER_STAGE_COMPUTE,
      layout: @WebGPU.BindingLayout::Buffer(@WebGPU.BufferBindingType::Storage),
      has_dynamic_offset: false,
      min_binding_size: None,
    },
  ])
  let pl = device.create_pipeline_layout([bgl])
  let pipeline = device.create_compute_pipeline(
    layout=pl,
    shader,
    entry_point="main",
  )
  let bg = device.create_bind_group(bgl, [
    { binding: 0U, resource: buf.as_binding(), },
  ])

  let encoder = device.create_command_encoder(label="compute")
  let pass = encoder.begin_compute_pass(label="pass")
  pass.set_pipeline(pipeline)
  pass.set_bind_group(0U, bg)
  pass.dispatch_workgroups(1U)
  pass.end()
  let cmd = encoder.finish()
  let serial = device.submit([cmd])
  assert_eq(serial, 1UL)

  let bytes = buf.read()
  assert_eq(
    bytes, b"\x01\x00\x00\x00\x02\x00\x00\x00\x03\x00\x00\x00\x04\x00\x00\x00",
  )
  assert_eq(fake.compute_pipelines.length(), 1)
  assert_eq(fake.submits.length(), 1)
  assert_true(
    fake.commands.contains(
      @WebGPU.PassCommand::DispatchWorkgroups(x=1U, y=1U, z=1U),
    ),
  )
  buf.destroy()
}

///|
test "high-level GpuDevice render workflow on FakeExecutor" {
  let fake = @WebGPU.FakeExecutor::new()
  let device = @WebGPU.GpuDevice::new(fake)
  let tex = device.create_texture(
    width=16U,
    height=16U,
    format=@WebGPU.TextureFormat::RGBA8Unorm,
    usage=@WebGPU.TEXTURE_USAGE_RENDER_ATTACHMENT |
      @WebGPU.TEXTURE_USAGE_COPY_SRC,
    label="target",
  )
  let view = tex.create_view()
  let shader = device.create_shader_module(
    "@vertex fn vs() -> @builtin(position) vec4f { return vec4f(0.0); } @fragment fn fs() -> @location(0) vec4f { return vec4f(1.0); }",
  )
  let pl = device.create_pipeline_layout([])
  let pipeline = device.create_render_pipeline(
    layout=pl,
    shader,
    fragment_module=shader,
    targets=[
      Some({
        format: @WebGPU.TextureFormat::RGBA8Unorm,
        blend: None,
        write_mask: @WebGPU.COLOR_WRITE_ALL,
      }),
    ],
  )
  let encoder = device.create_command_encoder()
  let pass = encoder.begin_render_pass([
    Some({
      view: view.handle,
      resolve_target: None,
      load: @WebGPU.LoadOp::Clear,
      store: @WebGPU.StoreOp::Store,
      clear: { r: 0.0, g: 0.0, b: 1.0, a: 1.0, },
    }),
  ])
  pass.set_viewport(0.0, 0.0, 16.0, 16.0)
  pass.set_scissor_rect(0U, 0U, 16U, 16U)
  pass.set_pipeline(pipeline)
  pass.draw(3U)
  pass.end()
  let cmd = encoder.finish()
  ignore(device.submit([cmd]))
  assert_eq(fake.render_pipelines.length(), 1)
  assert_eq(fake.submits.length(), 1)
  assert_true(
    fake.commands.contains(
      @WebGPU.PassCommand::Draw(
        vertex_count=3U,
        instance_count=1U,
        first_vertex=0U,
        first_instance=0U,
      ),
    ),
  )
  view.release()
  tex.destroy()
}

///|
test "0.2.0 async readback, copies, queries, indirect, debug markers, and bounds checks" {
  let fake = @WebGPU.FakeExecutor::new()
  let device = @WebGPU.GpuDevice::new(fake)

  let src = device.create_buffer(
    size=8UL,
    usage=@WebGPU.BUFFER_USAGE_COPY_SRC | @WebGPU.BUFFER_USAGE_COPY_DST,
  )
  let dst = device.create_buffer(
    size=8UL,
    usage=@WebGPU.BUFFER_USAGE_COPY_SRC |
      @WebGPU.BUFFER_USAGE_COPY_DST |
      @WebGPU.BUFFER_USAGE_INDIRECT |
      @WebGPU.BUFFER_USAGE_QUERY_RESOLVE,
  )
  src.write(b"\x11\x22\x33\x44\x55\x66\x77\x88")

  // OOB write_buffer raises GpuError instead of panicking.
  let write_oob = try {
    src.write(b"\x01\x02\x03\x04", offset=6UL)
    false
  } catch {
    @WebGPU.GpuError(_) => true
  }
  assert_true(write_oob)

  // Underflow / OOB read_buffer raises GpuError.
  let read_underflow = try {
    let _ = src.read(offset=12UL)
    false
  } catch {
    @WebGPU.GpuError(_) => true
  }
  assert_true(read_underflow)

  // FakeExecutor simulates BufferToBuffer and ClearBuffer.
  let enc = device.create_command_encoder(label="copies")
  enc.push_debug_group("copy-group")
  enc.insert_debug_marker("copy-start")
  enc.copy_buffer_to_buffer(src, dst, size=8UL)
  enc.clear_buffer(dst, offset=4UL, size=4UL)
  enc.pop_debug_group()

  // Queries & indirect draws/dispatches + layout="auto".
  let qs = device.create_query_set(
    type_=@WebGPU.QueryType::Occlusion,
    count=2U,
    label="occ",
  )
  let tex = device.create_texture(
    width=4U,
    height=4U,
    format=@WebGPU.TextureFormat::RGBA8Unorm,
    usage=@WebGPU.TEXTURE_USAGE_RENDER_ATTACHMENT |
      @WebGPU.TEXTURE_USAGE_COPY_SRC |
      @WebGPU.TEXTURE_USAGE_COPY_DST |
      @WebGPU.TEXTURE_USAGE_STORAGE_BINDING,
  )
  let view = tex.create_view()
  let _ = view.as_storage_binding()
  let write_tex_bad = try {
    device.write_texture(tex, b"\x00\x00\x00\x00", bytes_per_row=0U)
    false
  } catch {
    @WebGPU.GpuError(_) => true
  }
  assert_true(write_tex_bad)

  enc.copy_buffer_to_texture(src, tex, width=1U, height=1U)
  enc.copy_texture_to_buffer(tex, dst, width=1U, height=1U)
  enc.copy_texture_to_texture(tex, tex, width=1U, height=1U)

  let shader = device.create_shader_module(
    "@vertex fn vs() -> @builtin(position) vec4f { return vec4f(0.0); } @fragment fn fs() -> @location(0) vec4f { return vec4f(1.0); } @compute @workgroup_size(1) fn cs() {}",
  )
  let rp = device.create_render_pipeline(shader, fragment_module=shader, targets=[
    Some({
      format: @WebGPU.TextureFormat::RGBA8Unorm,
      blend: None,
      write_mask: @WebGPU.COLOR_WRITE_ALL,
    }),
  ])
  let cp = device.create_compute_pipeline(shader, entry_point="cs")

  let rpass = enc.begin_render_pass(
    [Some(@WebGPU.color_attachment(view))],
    occlusion_query_set=qs,
    timestamp_writes=@WebGPU.timestamp_writes(
      qs,
      beginning_of_pass_write_index=0U,
      end_of_pass_write_index=1U,
    ),
  )
  rpass.push_debug_group("draw")
  rpass.insert_debug_marker("indirect")
  rpass.set_pipeline(rp)
  rpass.begin_occlusion_query(0U)
  rpass.draw_indirect(dst)
  rpass.draw_indexed_indirect(dst)
  rpass.end_occlusion_query()
  rpass.pop_debug_group()
  rpass.end()

  let cpass = enc.begin_compute_pass()
  cpass.push_debug_group("compute")
  cpass.insert_debug_marker("dispatch")
  cpass.set_pipeline(cp)
  cpass.dispatch_workgroups_indirect(dst)
  cpass.pop_debug_group()
  cpass.end()

  enc.resolve_query_set(qs, query_count=1U, dst)
  let cb = enc.finish()
  ignore(device.submit([cb]))

  assert_eq(dst.read(), b"\x11\x22\x33\x44\x00\x00\x00\x00")

  // Async readback (GpuPendingRead).
  let pending = dst.read_async(offset=0UL, size=4UL)
  assert_eq(pending.poll(), @WebGPU.MapReadStatus::Ready(b"\x11\x22\x33\x44"))
  pending.cancel()
  assert_eq(pending.poll(), @WebGPU.MapReadStatus::Failed)

  // Error scope API.
  device.push_error_scope()
  assert_eq(device.pop_error_scope(), [])

  view.release()
  tex.destroy()
  src.destroy()
  dst.destroy()
}

///|
test "0.3.0 GpuCanvasContext lifecycle on FakeExecutor" {
  let fake = @WebGPU.FakeExecutor::new()
  let ctx = @WebGPU.GpuContext::new(fake)
  let device = ctx.device()

  let canvas = device.get_canvas_context(
    42,
    width=128U,
    height=64U,
    format=@WebGPU.TextureFormat::BGRA8Unorm,
    view_formats=[@WebGPU.TextureFormat::BGRA8UnormSrgb],
  )
  assert_eq(canvas.node_id(), 42)
  assert_true(canvas.region_handle() >= @WebGPU.REGION_HANDLE_BASE)
  assert_eq(canvas.width(), 128U)
  assert_eq(canvas.height(), 64U)
  assert_eq(canvas.format(), @WebGPU.TextureFormat::BGRA8Unorm)
  assert_eq(fake.regions.length(), 1)

  let view = canvas.get_current_texture_view()
  let enc = device.create_command_encoder(label="canvas-frame")
  let pass = enc.begin_render_pass([
    Some(
      @WebGPU.color_attachment(view, clear={ r: 1.0, g: 0.0, b: 0.0, a: 1.0, }),
    ),
  ])
  pass.end()
  ignore(device.submit([enc.finish()]))
  ctx.present_frame()
  assert_eq(fake.presented_frames, 1)
  assert_true(fake.calls.contains("present_frame"))
  view.release()

  // Reconfigure / resize preserves format when omitted.
  canvas.configure(width=256U, height=128U)
  assert_eq(canvas.width(), 256U)
  assert_eq(canvas.height(), 128U)
  assert_eq(canvas.format(), @WebGPU.TextureFormat::BGRA8Unorm)

  // Zero-sized configure raises GpuError.
  let bad_size = try {
    canvas.configure(width=0U, height=64U)
    false
  } catch {
    @WebGPU.GpuError(_) => true
  }
  assert_true(bad_size)

  // Unconfigure releases region and rejects subsequent view acquisition.
  canvas.unconfigure()
  assert_eq(fake.regions.length(), 0)
  let unconfigured_err = try {
    let _ = canvas.get_current_texture_view()
    false
  } catch {
    @WebGPU.GpuError(_) => true
  }
  assert_true(unconfigured_err)
}

///|
test "0.5.0 resource release, getters, create_buffer_init, typed codecs, and surface options" {
  let fake = @WebGPU.FakeExecutor::new(features=["float32-filterable"])
  let ctx = @WebGPU.GpuContext::new(fake)
  let dev = ctx.device()

  assert_eq(dev.backend(), "fake")
  assert_true(dev.has_feature("float32-filterable"))
  assert_false(dev.has_feature("nonexistent-feature"))
  assert_eq(dev.features().length(), 1)
  assert_true(dev.limits().max_texture_dimension_2d >= 2048U)
  assert_eq(dev.adapter_info().description, "fake")
  assert_eq(dev.preferred_canvas_format(), @WebGPU.TextureFormat::RGBA8Unorm)

  // Typed array codecs round-trip.
  let f32s : Array[Float] = [0.0, 1.5, -2.25, 42.0]
  let f32_bytes = @WebGPU.f32_array_to_bytes(f32s)
  assert_eq(f32_bytes.length(), 16)
  assert_eq(@WebGPU.bytes_to_f32_array(f32_bytes[:]), f32s)

  let u32s : Array[UInt32] = [0U, 1U, 0x12345678U, 0xFFFFFFFFU]
  let u32_bytes = @WebGPU.u32_array_to_bytes(u32s)
  assert_eq(@WebGPU.bytes_to_u32_array(u32_bytes[:]), u32s)

  let i32s : Array[Int32] = [-1, 0, 12345, -98765]
  let i32_bytes = @WebGPU.i32_array_to_bytes(i32s)
  assert_eq(@WebGPU.bytes_to_i32_array(i32_bytes[:]), i32s)

  // Odd 6-byte Uint16 index buffer auto-aligns to 8 bytes in create_buffer_init.
  let idx_bytes = @WebGPU.u16_array_to_bytes([0, 1, 2])
  assert_eq(idx_bytes.length(), 6)
  let ibuf = dev.create_buffer_init(
    idx_bytes[:],
    usage=@WebGPU.BUFFER_USAGE_INDEX | @WebGPU.BUFFER_USAGE_COPY_SRC,
    label="odd-u16-idx",
  )
  assert_eq(ibuf.size(), 8UL)
  assert_true((ibuf.usage() & @WebGPU.BUFFER_USAGE_INDEX) != 0U)
  assert_true((ibuf.usage() & @WebGPU.BUFFER_USAGE_COPY_DST) != 0U)
  let readback = ibuf.read()
  assert_eq(readback.length(), 8)
  assert_eq(readback[0], b'\x00')
  assert_eq(readback[2], b'\x01')
  assert_eq(readback[4], b'\x02')
  assert_eq(readback[6], b'\x00')
  ibuf.destroy()

  // Texture and QuerySet getters.
  let tex = dev.create_texture(
    width=8U,
    height=4U,
    depth_or_array_layers=2U,
    dimension=@WebGPU.TextureDimension::D2,
    mip_level_count=2U,
    sample_count=1U,
    format=@WebGPU.TextureFormat::RGBA8Unorm,
    usage=@WebGPU.TEXTURE_USAGE_TEXTURE_BINDING | @WebGPU.TEXTURE_USAGE_COPY_DST,
  )
  assert_eq(tex.width(), 8U)
  assert_eq(tex.height(), 4U)
  assert_eq(tex.depth_or_array_layers(), 2U)
  assert_eq(tex.dimension(), @WebGPU.TextureDimension::D2)
  assert_eq(tex.mip_level_count(), 2U)
  assert_eq(tex.sample_count(), 1U)
  assert_eq(tex.format(), @WebGPU.TextureFormat::RGBA8Unorm)
  assert_true((tex.usage() & @WebGPU.TEXTURE_USAGE_TEXTURE_BINDING) != 0U)
  tex.destroy()

  let qs = dev.create_query_set(type_=@WebGPU.QueryType::Occlusion, count=4U)
  assert_eq(qs.type_(), @WebGPU.QueryType::Occlusion)
  assert_eq(qs.count(), 4U)
  qs.destroy()

  // All 7 handle types support `.release()` and drop entries from executor maps.
  let shader = dev.create_shader_module(
    "@compute @workgroup_size(1) fn main() {}",
  )
  let sampler = dev.create_sampler()
  let bgl = dev.create_bind_group_layout([])
  let pl = dev.create_pipeline_layout([bgl])
  let bg = dev.create_bind_group(bgl, [])
  let rp = dev.create_render_pipeline(layout=pl, shader)
  let cp = dev.create_compute_pipeline(layout=pl, shader)
  assert_eq(fake.shaders.length(), 1)
  assert_eq(fake.samplers.length(), 1)
  assert_eq(fake.bind_group_layouts.length(), 1)
  assert_eq(fake.bind_groups.length(), 1)
  assert_eq(fake.render_pipelines.length(), 1)
  assert_eq(fake.compute_pipelines.length(), 1)

  bg.release()
  rp.release()
  cp.release()
  pl.release()
  bgl.release()
  sampler.release()
  shader.release()
  assert_eq(fake.shaders.length(), 0)
  assert_eq(fake.samplers.length(), 0)
  assert_eq(fake.bind_group_layouts.length(), 0)
  assert_eq(fake.bind_groups.length(), 0)
  assert_eq(fake.render_pipelines.length(), 0)
  assert_eq(fake.compute_pipelines.length(), 0)

  // Surface options: preserve_drawing_buffer, present_mode & alpha_opaque.
  let caps = dev.surface_capabilities(7)
  assert_true(caps.formats.length() >= 1)
  assert_true(caps.present_modes.length() >= 1)
  let canvas = dev.get_canvas_context(7, width=32U, height=32U)
  assert_true(canvas.preserve_drawing_buffer())
  assert_true(canvas.alpha_opaque())
  assert_eq(canvas.present_mode(), @WebGPU.PresentMode::AutoVsync)
  canvas.set_present_mode(@WebGPU.PresentMode::Mailbox)
  assert_eq(canvas.present_mode(), @WebGPU.PresentMode::Mailbox)
  canvas.set_preserve_drawing_buffer(false)
  assert_false(canvas.preserve_drawing_buffer())
  canvas.set_alpha_opaque(false)
  assert_false(canvas.alpha_opaque())
  canvas.unconfigure()
}

///|
test "ByteWriter zero-copy little-endian encoding and PresentMode parsing" {
  let w = @WebGPU.ByteWriter::new(capacity=16)
  w.put_u32(0x1234_5678U)
  w.put_f32(1.0)
  w.put_f32x2(2.0, -3.5)
  w.put_f32_slice([Float::from_double(4.0), Float::from_double(5.0)][:])
  assert_eq(w.length(), 24)
  let bv = w.bytes_view()
  assert_eq(bv.length(), 24)
  assert_eq(bv[0], b'\x78')
  assert_eq(bv[1], b'\x56')
  assert_eq(bv[2], b'\x34')
  assert_eq(bv[3], b'\x12')
  // Reuse without reallocation
  w.clear()
  assert_eq(w.length(), 0)
  w.put_f32x4(1.0, 2.0, 3.0, 4.0)
  assert_eq(w.length(), 16)
  assert_eq(@WebGPU.PresentMode::parse("mailbox"), Some(@WebGPU.Mailbox))
  assert_eq(
    @WebGPU.PresentMode::parse("fifo-relaxed"),
    Some(@WebGPU.FifoRelaxed),
  )
  assert_eq(@WebGPU.PresentMode::Immediate.name(), "immediate")
}
