///|
fn u32_le(bytes : Bytes, offset : Int32) -> UInt32 {
  bytes[offset].to_uint() |
  (bytes[offset + 1].to_uint() << 8) |
  (bytes[offset + 2].to_uint() << 16) |
  (bytes[offset + 3].to_uint() << 24)
}

///|
fn encode_u32s(values : ArrayView[UInt32]) -> Bytes {
  Bytes::makei(values.length() * 4, fn(i) {
    let v = values[i / 4]
    ((v >> (i % 4 * 8)) & 0xFFU).to_byte()
  })
}

///|
test "high-level GpuDevice compute shader doubles u32 array on real Metal GPU" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let ctx = @gpu.GpuContext::new(exec)
  let device = ctx.device()
  assert_true(ctx.facts().backend != "fake")

  let buf = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_STORAGE |
      @gpu.BUFFER_USAGE_COPY_SRC |
      @gpu.BUFFER_USAGE_COPY_DST,
    label="numbers",
  )
  buf.write(encode_u32s([1U, 2U, 3U, 4U]))

  let shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var<storage, read_write> data: array<u32, 4>;
      #|@compute @workgroup_size(4)
      #|fn main(@builtin(global_invocation_id) id: vec3u) {
      #|  data[id.x] = data[id.x] * 2u;
      #|}
    ),
    label="double-u32",
  )
  let bgl = device.create_bind_group_layout([
    {
      binding: 0U,
      visibility: @gpu.SHADER_STAGE_COMPUTE,
      layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Storage),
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

  let encoder = device.create_command_encoder(label="compute-double")
  let pass = encoder.begin_compute_pass()
  pass.set_pipeline(pipeline)
  pass.set_bind_group(0U, bg)
  pass.dispatch_workgroups(1U)
  pass.end()
  let cmd = encoder.finish()
  ignore(device.submit([cmd]))

  let out = buf.read()
  assert_eq(out.length(), 16)
  assert_eq([u32_le(out, 0), u32_le(out, 4), u32_le(out, 8), u32_le(out, 12)], [
    2U, 4U, 6U, 8U,
  ])
  assert_eq(device.take_uncaptured_errors(), [])
  buf.destroy()
}

///|
test "high-level GpuDevice offscreen render pass draws green triangle on real Metal GPU" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)
  let w = 32U
  let h = 32U
  let tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
    label="offscreen-color",
  )
  let view = tex.create_view()
  let shader = device.create_shader_module(
    (
      #|@vertex
      #|fn vs(@builtin(vertex_index) idx: u32) -> @builtin(position) vec4f {
      #|  let pos = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(pos[idx], 0.0, 1.0);
      #|}
      #|@fragment
      #|fn fs() -> @location(0) vec4f {
      #|  return vec4f(0.0, 1.0, 0.0, 1.0);
      #|}
    ),
    label="fullscreen-green",
  )
  let pl = device.create_pipeline_layout([])
  let pipeline = device.create_render_pipeline(
    layout=pl,
    shader,
    vertex_entry_point="vs",
    fragment_module=shader,
    fragment_entry_point="fs",
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )

  let encoder = device.create_command_encoder(label="render-green")
  let pass = encoder.begin_render_pass([
    Some({
      view: view.handle,
      resolve_target: None,
      load: @gpu.LoadOp::Clear,
      store: @gpu.StoreOp::Store,
      clear: { r: 0.0, g: 0.0, b: 0.0, a: 1.0, },
    }),
  ])
  pass.set_viewport(0.0, 0.0, 32.0, 32.0)
  pass.set_scissor_rect(0U, 0U, w, h)
  pass.set_pipeline(pipeline)
  pass.draw(3U)
  pass.end()
  let cmd = encoder.finish()
  ignore(device.submit([cmd]))

  let rgba = tex.read_rgba8()
  assert_eq(rgba.length(), (w * h * 4U).reinterpret_as_int())
  // Center pixel (16, 16) must be solid green (0, 255, 0, 255).
  let center = ((16U * w + 16U) * 4U).reinterpret_as_int()
  assert_eq(rgba[center:center + 4].to_owned(), b"\x00\xff\x00\xff")
  assert_eq(device.take_uncaptured_errors(), [])
  view.release()
  tex.destroy()
}

///|
fn encode_f32s(values : ArrayView[Float]) -> Bytes {
  Bytes::makei(values.length() * 4, fn(i) {
    let v = values[i / 4].reinterpret_as_uint()
    ((v >> (i % 4 * 8)) & 0xFFU).to_byte()
  })
}

///|
fn encode_u16s(values : ArrayView[UInt16]) -> Bytes {
  Bytes::makei(values.length() * 2, fn(i) {
    let v = values[i / 2].to_uint()
    ((v >> (i % 2 * 8)) & 0xFFU).to_byte()
  })
}

///|
test "Metal: vertex + index buffer draw_indexed renders red quad" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)
  let w = 16U
  let h = 16U
  let tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let view = tex.create_view()
  let vbuf = device.create_buffer(
    size=32UL,
    usage=@gpu.BUFFER_USAGE_VERTEX | @gpu.BUFFER_USAGE_COPY_DST,
  )
  vbuf.write(encode_f32s([-1.0, -1.0, 1.0, -1.0, 1.0, 1.0, -1.0, 1.0]))
  let ibuf = device.create_buffer(
    size=12UL,
    usage=@gpu.BUFFER_USAGE_INDEX | @gpu.BUFFER_USAGE_COPY_DST,
  )
  ibuf.write(encode_u16s([0, 1, 2, 0, 2, 3]))
  let shader = device.create_shader_module(
    (
      #|@vertex fn vs(@location(0) p: vec2f) -> @builtin(position) vec4f {
      #|  return vec4f(p, 0.0, 1.0);
      #|}
      #|@fragment fn fs() -> @location(0) vec4f {
      #|  return vec4f(1.0, 0.0, 0.0, 1.0);
      #|}
    ),
  )
  let pipeline = device.create_render_pipeline(
    shader,
    fragment_module=shader,
    vertex_buffers=[
      {
        array_stride: 8UL,
        step_mode: @gpu.VertexStepMode::Vertex,
        attributes: [
          {
            format: @gpu.VertexFormat::Float32x2,
            offset: 0UL,
            shader_location: 0U,
          },
        ],
      },
    ],
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let enc = device.create_command_encoder()
  let pass = enc.begin_render_pass([Some(@gpu.color_attachment(view))])
  pass.set_pipeline(pipeline)
  pass.set_vertex_buffer(0U, vbuf)
  pass.set_index_buffer(ibuf, @gpu.IndexFormat::Uint16)
  pass.draw_indexed(6U)
  pass.end()
  ignore(device.submit([enc.finish()]))
  let rgba = tex.read_rgba8()
  let c = ((8U * w + 8U) * 4U).reinterpret_as_int()
  assert_eq(rgba[c:c + 4].to_owned(), b"\xff\x00\x00\xff")
  assert_eq(device.take_uncaptured_errors(), [])
  view.release()
  tex.destroy()
  vbuf.destroy()
  ibuf.destroy()
}

///|
test "Metal: alpha blending, Depth24Plus depth test, and 4x MSAA resolve" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)
  let w = 16U
  let h = 16U

  // 1) Alpha blending: clear red, blend 50% blue over it.
  let blend_tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let blend_view = blend_tex.create_view()
  let blend_shader = device.create_shader_module(
    (
      #|@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@fragment fn fs() -> @location(0) vec4f {
      #|  return vec4f(0.0, 0.0, 1.0, 0.5);
      #|}
    ),
  )
  let blend_pipe = device.create_render_pipeline(
    blend_shader,
    fragment_module=blend_shader,
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: Some({
          color: {
            src_factor: @gpu.BlendFactor::SrcAlpha,
            dst_factor: @gpu.BlendFactor::OneMinusSrcAlpha,
            operation: @gpu.BlendOperation::Add,
          },
          alpha: {
            src_factor: @gpu.BlendFactor::One,
            dst_factor: @gpu.BlendFactor::OneMinusSrcAlpha,
            operation: @gpu.BlendOperation::Add,
          },
        }),
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let enc = device.create_command_encoder()
  let pass = enc.begin_render_pass([
    Some(
      @gpu.color_attachment(blend_view, clear={
        r: 1.0,
        g: 0.0,
        b: 0.0,
        a: 1.0,
      }),
    ),
  ])
  pass.set_pipeline(blend_pipe)
  pass.draw(3U)
  pass.end()
  ignore(device.submit([enc.finish()]))
  let b_rgba = blend_tex.read_rgba8()
  let r = b_rgba[0].to_int()
  let g = b_rgba[1].to_int()
  let b = b_rgba[2].to_int()
  assert_true(r >= 125 && r <= 130)
  assert_eq(g, 0)
  assert_true(b >= 125 && b <= 130)
  blend_view.release()
  blend_tex.destroy()

  // 2) Depth24Plus depth test: near green (z=0.2) drawn before far red (z=0.8) wins.
  let d_color = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let d_depth = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::Depth24Plus,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  )
  let d_cview = d_color.create_view()
  let d_dview = d_depth.create_view()
  let d_shader = device.create_shader_module(
    (
      #|@vertex fn vs_near(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.2, 1.0);
      #|}
      #|@fragment fn fs_green() -> @location(0) vec4f { return vec4f(0.0, 1.0, 0.0, 1.0); }
      #|@vertex fn vs_far(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.8, 1.0);
      #|}
      #|@fragment fn fs_red() -> @location(0) vec4f { return vec4f(1.0, 0.0, 0.0, 1.0); }
    ),
  )
  let ds_state : @gpu.DepthStencilState = {
    format: @gpu.TextureFormat::Depth24Plus,
    depth_write_enabled: true,
    depth_compare: @gpu.CompareFunction::Less,
    stencil_front: {
      compare: @gpu.CompareFunction::Always,
      fail_op: @gpu.StencilOperation::Keep,
      depth_fail_op: @gpu.StencilOperation::Keep,
      pass_op: @gpu.StencilOperation::Keep,
    },
    stencil_back: {
      compare: @gpu.CompareFunction::Always,
      fail_op: @gpu.StencilOperation::Keep,
      depth_fail_op: @gpu.StencilOperation::Keep,
      pass_op: @gpu.StencilOperation::Keep,
    },
    stencil_read_mask: 0U,
    stencil_write_mask: 0U,
    depth_bias: 0,
    depth_bias_slope_scale: 0.0,
    depth_bias_clamp: 0.0,
  }
  let near_pipe = device.create_render_pipeline(
    d_shader,
    vertex_entry_point="vs_near",
    fragment_module=d_shader,
    fragment_entry_point="fs_green",
    depth_stencil=ds_state,
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let far_pipe = device.create_render_pipeline(
    d_shader,
    vertex_entry_point="vs_far",
    fragment_module=d_shader,
    fragment_entry_point="fs_red",
    depth_stencil=ds_state,
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let d_enc = device.create_command_encoder()
  let d_pass = d_enc.begin_render_pass(
    [Some(@gpu.color_attachment(d_cview))],
    depth_stencil_attachment=@gpu.depth_stencil_attachment(d_dview, depth={
      load: @gpu.LoadOp::Clear,
      store: @gpu.StoreOp::Store,
      clear_value: 1.0,
    }),
  )
  d_pass.set_pipeline(near_pipe)
  d_pass.draw(3U)
  d_pass.set_pipeline(far_pipe)
  d_pass.draw(3U)
  d_pass.end()
  ignore(device.submit([d_enc.finish()]))
  let d_rgba = d_color.read_rgba8()
  assert_eq(d_rgba[0:4].to_owned(), b"\x00\xff\x00\xff")
  d_cview.release()
  d_dview.release()
  d_color.destroy()
  d_depth.destroy()

  // 3) 4x MSAA with resolve_target.
  let msaa_tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    sample_count=4U,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  )
  let res_tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let msaa_view = msaa_tex.create_view()
  let res_view = res_tex.create_view()
  let cyan_shader = device.create_shader_module(
    (
      #|@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@fragment fn fs() -> @location(0) vec4f { return vec4f(0.0, 1.0, 1.0, 1.0); }
    ),
  )
  let msaa_pipe = device.create_render_pipeline(
    cyan_shader,
    fragment_module=cyan_shader,
    sample_count=4U,
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let m_enc = device.create_command_encoder()
  let m_pass = m_enc.begin_render_pass([
    Some(@gpu.color_attachment(msaa_view, resolve_target=res_view)),
  ])
  m_pass.set_pipeline(msaa_pipe)
  m_pass.draw(3U)
  m_pass.end()
  ignore(device.submit([m_enc.finish()]))
  let m_rgba = res_tex.read_rgba8()
  assert_eq(m_rgba[0:4].to_owned(), b"\x00\xff\xff\xff")
  assert_eq(device.take_uncaptured_errors(), [])
  msaa_view.release()
  res_view.release()
  msaa_tex.destroy()
  res_tex.destroy()
}

///|
test "Metal: unpadded last-row write_texture + sampler + compute StorageTextureView" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)

  // Unpadded last-row write_texture: 3x2 RGBA8 with bytes_per_row=16 -> 16 + 12 = 28 bytes total.
  let src_tex = device.create_texture(
    width=3U,
    height=2U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_TEXTURE_BINDING | @gpu.TEXTURE_USAGE_COPY_DST,
  )
  let row_data = Bytes::makei(28, fn(i) {
    match i % 4 {
      0 => b'\xff'
      1 => b'\x80'
      2 => b'\x00'
      _ => b'\xff'
    }
  })
  device.write_texture(src_tex, row_data[:], bytes_per_row=16U)
  let src_view = src_tex.create_view()
  let sampler = device.create_sampler()

  let dst_tex = device.create_texture(
    width=4U,
    height=4U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let dst_view = dst_tex.create_view()
  let samp_shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var s: sampler;
      #|@group(0) @binding(1) var t: texture_2d<f32>;
      #|@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@fragment fn fs() -> @location(0) vec4f {
      #|  return textureSample(t, s, vec2f(0.5, 0.5));
      #|}
    ),
  )
  let bgl = device.create_bind_group_layout([
    {
      binding: 0U,
      visibility: @gpu.SHADER_STAGE_FRAGMENT,
      layout: @gpu.BindingLayout::Sampler(@gpu.SamplerBindingType::Filtering),
      has_dynamic_offset: false,
      min_binding_size: None,
    },
    {
      binding: 1U,
      visibility: @gpu.SHADER_STAGE_FRAGMENT,
      layout: @gpu.BindingLayout::Texture(
        sample_type=@gpu.TextureSampleType::Float,
        view_dimension=@gpu.TextureViewDimension::D2,
        multisampled=false,
      ),
      has_dynamic_offset: false,
      min_binding_size: None,
    },
  ])
  let pl = device.create_pipeline_layout([bgl])
  let pipe = device.create_render_pipeline(
    layout=pl,
    samp_shader,
    fragment_module=samp_shader,
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let bg = device.create_bind_group(bgl, [
    { binding: 0U, resource: sampler.as_binding(), },
    { binding: 1U, resource: src_view.as_binding(), },
  ])
  let enc = device.create_command_encoder()
  let pass = enc.begin_render_pass([Some(@gpu.color_attachment(dst_view))])
  pass.set_pipeline(pipe)
  pass.set_bind_group(0U, bg)
  pass.draw(3U)
  pass.end()
  ignore(device.submit([enc.finish()]))
  let sampled = dst_tex.read_rgba8()
  assert_eq(sampled[0:4].to_owned(), b"\xff\x80\x00\xff")

  // Compute StorageTextureView write -> magenta (255, 0, 255, 255).
  let st_tex = device.create_texture(
    width=4U,
    height=4U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_STORAGE_BINDING | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let st_view = st_tex.create_view()
  let cs_shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var out_tex: texture_storage_2d<rgba8unorm, write>;
      #|@compute @workgroup_size(4, 4)
      #|fn main(@builtin(global_invocation_id) id: vec3u) {
      #|  textureStore(out_tex, vec2i(id.xy), vec4f(1.0, 0.0, 1.0, 1.0));
      #|}
    ),
  )
  let st_bgl = device.create_bind_group_layout([
    {
      binding: 0U,
      visibility: @gpu.SHADER_STAGE_COMPUTE,
      layout: @gpu.BindingLayout::StorageTexture(
        format=@gpu.TextureFormat::RGBA8Unorm,
        access=@gpu.StorageTextureAccess::WriteOnly,
        view_dimension=@gpu.TextureViewDimension::D2,
      ),
      has_dynamic_offset: false,
      min_binding_size: None,
    },
  ])
  let st_pl = device.create_pipeline_layout([st_bgl])
  let st_pipe = device.create_compute_pipeline(layout=st_pl, cs_shader)
  let st_bg = device.create_bind_group(st_bgl, [
    { binding: 0U, resource: st_view.as_storage_binding(), },
  ])
  let cenc = device.create_command_encoder()
  let cpass = cenc.begin_compute_pass()
  cpass.set_pipeline(st_pipe)
  cpass.set_bind_group(0U, st_bg)
  cpass.dispatch_workgroups(1U, y=1U)
  cpass.end()
  ignore(device.submit([cenc.finish()]))
  let st_rgba = st_tex.read_rgba8()
  assert_eq(st_rgba[0:4].to_owned(), b"\xff\x00\xff\xff")
  assert_eq(device.take_uncaptured_errors(), [])

  src_view.release()
  dst_view.release()
  st_view.release()
  src_tex.destroy()
  dst_tex.destroy()
  st_tex.destroy()
}

///|
test "Metal: concurrent encoders, copy/clear buffer, layout=auto, error scope, and region bounds" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)

  let a = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
  )
  let b = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
  )
  a.write(encode_u32s([10U, 20U, 30U, 40U]))

  // Open TWO encoders concurrently and interleave recording.
  let enc1 = device.create_command_encoder(label="enc1")
  let enc2 = device.create_command_encoder(label="enc2")
  enc1.copy_buffer_to_buffer(a, b, size=16UL)
  enc2.clear_buffer(b, offset=8UL, size=8UL)
  let cb1 = enc1.finish()
  let cb2 = enc2.finish()
  ignore(device.submit([cb1, cb2]))

  let out = b.read()
  assert_eq([u32_le(out, 0), u32_le(out, 4), u32_le(out, 8), u32_le(out, 12)], [
    10U, 20U, 0U, 0U,
  ])

  // layout="auto" compute pipeline with zero bindings.
  let auto_shader = device.create_shader_module(
    "@compute @workgroup_size(1) fn main() {}",
  )
  let auto_pipe = device.create_compute_pipeline(auto_shader)
  let enc3 = device.create_command_encoder()
  let cp = enc3.begin_compute_pass()
  cp.set_pipeline(auto_pipe)
  cp.dispatch_workgroups(1U)
  cp.end()
  ignore(device.submit([enc3.finish()]))

  // Error scope catches validation error cleanly.
  device.push_error_scope()
  let _ = device.create_shader_module("not valid wgsl @@@")
  let errs = device.pop_error_scope()
  assert_true(errs.length() > 0)
  assert_eq(errs[0].kind, @gpu.GpuErrorKind::Validation)

  // read_region_pixel bounds check raises GpuError instead of panicking.
  @gpu.GpuExecutor::region_allocate(exec, @gpu.REGION_HANDLE_BASE, {
    target: @gpu.RegionTarget::Offscreen,
    width: 4U,
    height: 4U,
    format: @gpu.TextureFormat::RGBA8Unorm,
    usage: 0x11U,
    view_formats: [],
    alpha_opaque: true,
    generation: 1U,
  })
  let oob = try {
    let _ = @gpu.GpuExecutor::read_region_pixel(
      exec,
      @gpu.REGION_HANDLE_BASE,
      4U,
      0U,
    )
    false
  } catch {
    @gpu.GpuError(_) => true
  }
  assert_true(oob)
  @gpu.GpuExecutor::region_release(exec, @gpu.REGION_HANDLE_BASE)

  a.destroy()
  b.destroy()
}

///|
priv struct MultiRegionReadbackHost {
  sizes : Map[Int32, (Int32, Int32)]
  frames : Map[Int32, (Int32, Int32, Bytes)]
}

///|
impl @gpu.GpuSurfaceHost for MultiRegionReadbackHost with fn gpu_surface_source(
  self,
  id,
) {
  if self.sizes.contains(id) {
    Some(@gpu.GpuSurfaceSource::Readback)
  } else {
    None
  }
}

///|
impl @gpu.GpuSurfaceHost for MultiRegionReadbackHost with fn gpu_surface_size(
  self,
  id,
) {
  self.sizes.get(id).unwrap_or((0, 0))
}

///|
impl @gpu.GpuSurfaceHost for MultiRegionReadbackHost with fn present_readback(
  self,
  id,
  width,
  height,
  rgba,
) {
  self.frames[id] = (width, height, rgba)
}

///|
test "Metal: multi-region GpuCanvasContext on shared WgpuRuntime with Readback host" {
  let host : MultiRegionReadbackHost = {
    sizes: { 1: (4, 4), 2: (4, 4) },
    frames: {},
  }
  let runtime = @WebGPUNative.WgpuRuntime::new(host)
  defer runtime.destroy()

  let _ = runtime.executor()
  let ctx = runtime.context()
  let dev = ctx.device()

  let canvas1 = dev.get_canvas_context(1, width=4U, height=4U)
  let canvas2 = dev.get_canvas_context(2, width=4U, height=4U)
  assert_eq(canvas1.node_id(), 1)
  assert_eq(canvas2.node_id(), 2)
  assert_true(canvas1.region_handle() != canvas2.region_handle())
  assert_true(canvas1.region_handle() >= @gpu.REGION_HANDLE_BASE)
  assert_true(canvas2.region_handle() >= @gpu.REGION_HANDLE_BASE)

  // Render RED to node 1 and BLUE to node 2 on the same shared GPU device.
  let view1 = canvas1.get_current_texture_view()
  let view2 = canvas2.get_current_texture_view()
  let enc = dev.create_command_encoder(label="multi-region")
  let pass1 = enc.begin_render_pass([
    Some(
      @gpu.color_attachment(view1, clear={ r: 1.0, g: 0.0, b: 0.0, a: 1.0, }),
    ),
  ])
  pass1.end()
  let pass2 = enc.begin_render_pass([
    Some(
      @gpu.color_attachment(view2, clear={ r: 0.0, g: 0.0, b: 1.0, a: 1.0, }),
    ),
  ])
  pass2.end()
  ignore(dev.submit([enc.finish()]))
  ctx.present_frame()
  view1.release()
  view2.release()

  guard host.frames.get(1) is Some((w1, h1, rgba1)) else {
    fail("node 1 did not receive readback frame")
  }
  assert_eq((w1, h1, rgba1.length()), (4, 4, 64))
  assert_eq(
    (rgba1[0].to_int(), rgba1[1].to_int(), rgba1[2].to_int(), rgba1[3].to_int()),
    (255, 0, 0, 255),
  )

  guard host.frames.get(2) is Some((w2, h2, rgba2)) else {
    fail("node 2 did not receive readback frame")
  }
  assert_eq((w2, h2, rgba2.length()), (4, 4, 64))
  assert_eq(
    (rgba2[0].to_int(), rgba2[1].to_int(), rgba2[2].to_int(), rgba2[3].to_int()),
    (0, 0, 255, 255),
  )

  // Resize node 1 via configure() and render GREEN.
  host.sizes[1] = (8, 6)
  canvas1.configure(width=8U, height=6U)
  assert_eq(canvas1.width(), 8U)
  assert_eq(canvas1.height(), 6U)

  let view1_resized = canvas1.get_current_texture_view()
  let enc2 = dev.create_command_encoder(label="resize-node-1")
  let pass1_resized = enc2.begin_render_pass([
    Some(
      @gpu.color_attachment(view1_resized, clear={
        r: 0.0,
        g: 1.0,
        b: 0.0,
        a: 1.0,
      }),
    ),
  ])
  pass1_resized.end()
  ignore(dev.submit([enc2.finish()]))
  ctx.present_frame()
  view1_resized.release()

  guard host.frames.get(1) is Some((rw1, rh1, rrgba1)) else {
    fail("node 1 did not receive resized readback frame")
  }
  assert_eq((rw1, rh1, rrgba1.length()), (8, 6, 8 * 6 * 4))
  assert_eq(
    (
      rrgba1[0].to_int(),
      rrgba1[1].to_int(),
      rrgba1[2].to_int(),
      rrgba1[3].to_int(),
    ),
    (0, 255, 0, 255),
  )

  // Unconfigure cleanup removes both regions from the runtime.
  canvas1.unconfigure()
  canvas2.unconfigure()
  assert_eq(runtime.region_paths().length(), 0)
}

///|
test "zero-copy write_buffer_view non-zero slice and ByteWriter on real Metal GPU" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)
  let w = @gpu.ByteWriter::new(capacity=32)
  w.put_u32(10U)
  w.put_u32(20U)
  w.put_u32(30U)
  w.put_u32(40U)
  w.put_u32(50U)
  w.put_u32(60U)
  let backing = w.bytes_view()
  let buf = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
    label="slice-test",
  )
  // Upload non-zero slice [8:20] (30, 40, 50) at buffer offset 4
  buf.write(backing[0:4], offset=0UL)
  buf.write(backing[8:20], offset=4UL)
  let out = buf.read()
  assert_eq([u32_le(out, 0), u32_le(out, 4), u32_le(out, 8), u32_le(out, 12)], [
    10U, 30U, 40U, 50U,
  ])
  assert_eq(device.take_uncaptured_errors(), [])
  buf.destroy()
}

///|
test "zero-copy write_texture_view non-256-aligned sub-slice and strided readback" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)
  let w = 5U
  let h = 3U
  let row_bytes = 20U
  let tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_COPY_DST | @gpu.TEXTURE_USAGE_COPY_SRC,
    label="tight-slice-tex",
  )
  // Build a backing buffer with a 7-byte leading prefix and 5-byte trailing suffix
  // so write_texture receives a non-zero-offset BytesView with tight 20-byte rows.
  let prefix = 7
  let payload_len = (row_bytes * h).reinterpret_as_int()
  let raw = FixedArray::make(prefix + payload_len + 5, b'\xee')
  for y = 0; y < 3; y = y + 1 {
    for x = 0; x < 5; x = x + 1 {
      let base = prefix + (y * 5 + x) * 4
      raw[base] = (10 + x * 20).to_byte()
      raw[base + 1] = (30 + y * 50).to_byte()
      raw[base + 2] = (x + y * 10).to_byte()
      raw[base + 3] = b'\xff'
    }
  }
  let backing = raw.unsafe_reinterpret_as_bytes()
  let slice = backing[prefix:prefix + payload_len]
  device.write_texture(tex, slice, bytes_per_row=row_bytes, width=w, height=h)
  let out = tex.read_rgba8()
  assert_eq(out.length(), payload_len)
  assert_eq(out, slice.to_owned())
  assert_eq(device.take_uncaptured_errors(), [])
  tex.destroy()
}

///|
test "single-pass unaligned read_buffer and map_read_async slice on Metal" {
  let exec = @WebGPUNative.WgpuExecutor::new()
  defer exec.destroy()
  let device = @gpu.GpuDevice::new(exec)
  let data = b"\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0a\x0b\x0c\x0d\x0e\x0f"
  let buf = device.create_buffer_init(
    data[:],
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
    label="unaligned-read",
  )
  // Unaligned offset=3, size=7 (crosses 4-byte boundary on both ends)
  let sync_slice = buf.read(offset=3UL, size=7UL)
  assert_eq(sync_slice, b"\x03\x04\x05\x06\x07\x08\x09")
  // Async map_read on unaligned range
  let req_id = 77U
  @gpu.GpuExecutor::map_read_begin(exec, req_id, buf.handle, 5UL, 6UL)
  let mut got : Bytes? = None
  for _ in 0..<10000 {
    match @gpu.GpuExecutor::map_read_poll(exec, req_id) {
      Ready(bytes) => {
        got = Some(bytes)
        break
      }
      Pending => @gpu.GpuExecutor::poll(exec)
      Failed => fail("map_read_poll failed")
    }
  }
  assert_eq(got, Some(b"\x05\x06\x07\x08\x09\x0a"))
  @gpu.GpuExecutor::map_read_cancel(exec, req_id)
  assert_eq(device.take_uncaptured_errors(), [])
  buf.destroy()
}
