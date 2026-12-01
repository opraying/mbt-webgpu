///|
/// Conformance suites 06–10: viewport/scissor/culling, multi-slot vertex +
/// instancing + Uint16/Uint32 index + triangle strip, indirect draws,
/// constant blending + write masks + MRT, depth + stencil + 4x MSAA resolve.

///|
async fn case_06_render_viewport_scissor_culling(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let w = 16U
  let h = 16U
  let tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let view = tex.create_view()
  defer {
    view.release()
    tex.destroy()
  }

  // CCW fullscreen triangle = green; CW fullscreen triangle = red (must be back-culled).
  let shader = device.create_shader_module(
    (
      #|@vertex fn vs_ccw(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@vertex fn vs_cw(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(-1.0, 3.0), vec2f(3.0, -1.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@fragment fn fs_green() -> @location(0) vec4f { return vec4f(0.0, 1.0, 0.0, 1.0); }
      #|@fragment fn fs_red() -> @location(0) vec4f { return vec4f(1.0, 0.0, 0.0, 1.0); }
    ),
  )
  let target : @gpu.ColorTargetState = {
    format: @gpu.TextureFormat::RGBA8Unorm,
    blend: None,
    write_mask: @gpu.COLOR_WRITE_ALL,
  }
  let p_ccw = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_ccw",
    fragment_module=shader,
    fragment_entry_point="fs_green",
    targets=[Some(target)],
    front_face=@gpu.FrontFace::CCW,
    cull_mode=@gpu.CullMode::Back,
  )
  let p_cw = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_cw",
    fragment_module=shader,
    fragment_entry_point="fs_red",
    targets=[Some(target)],
    front_face=@gpu.FrontFace::CCW,
    cull_mode=@gpu.CullMode::Back,
  )

  let enc = device.create_command_encoder()
  let pass = enc.begin_render_pass([
    Some(@gpu.color_attachment(view, clear={ r: 0.0, g: 0.0, b: 1.0, a: 1.0, })),
  ])
  // Restrict viewport to right half and scissor to bottom-right quadrant (8..16, 8..16).
  pass.set_viewport(8.0, 0.0, 8.0, 16.0)
  pass.set_scissor_rect(8U, 8U, 8U, 8U)
  pass.set_pipeline(p_ccw)
  pass.draw(3U)
  // CW red triangle must be culled by Back + CCW, leaving green intact.
  pass.set_pipeline(p_cw)
  pass.draw(3U)
  pass.end()
  submit_checked(device, enc.finish(), "c06")

  let rgba = tex.read_rgba8_async()
  check_pixel_exact(rgba, w, 2U, 2U, 0, 0, 255, 255, "c06 top-left clear")
  check_pixel_exact(rgba, w, 12U, 2U, 0, 0, 255, 255, "c06 top-right scissored")
  check_pixel_exact(
    rgba, w, 12U, 12U, 0, 255, 0, 255, "c06 bottom-right green not culled",
  )
  check_no_uncaptured(device, "case_06")
}

///|
async fn case_07_render_vertex_instancing(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let w = 16U
  let h = 16U
  let tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let view = tex.create_view()
  // Quad in [-1, 0] x [-1, 1] shifted per instance by x_off.
  // Vertex buffer has a dummy vertex at index 0 to test base_vertex=1.
  let vbuf = device.create_buffer(
    size=40UL,
    usage=@gpu.BUFFER_USAGE_VERTEX | @gpu.BUFFER_USAGE_COPY_DST,
  )
  vbuf.write(
    encode_f32s([
      0.0, 0.0, // index 0 (skipped via base_vertex=1)
       -1.0, -1.0, 0.0, -1.0, -1.0, 1.0, 0.0, 1.0,
    ]),
  )
  // Per-instance buffer: (x_offset: f32, rgba: unorm8x4) = 8 bytes/instance.
  let ibuf_inst = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_VERTEX | @gpu.BUFFER_USAGE_COPY_DST,
  )
  let inst_bytes = FixedArray::make(16, b'\x00')
  let f0 = encode_f32s([0.0])
  let f1 = encode_f32s([1.0])
  for i = 0; i < 4; i = i + 1 {
    inst_bytes[i] = f0[i]
    inst_bytes[8 + i] = f1[i]
  }
  // Instance 0: red; Instance 1: cyan.
  inst_bytes[4] = b'\xff'
  inst_bytes[5] = b'\x00'
  inst_bytes[6] = b'\x00'
  inst_bytes[7] = b'\xff'
  inst_bytes[12] = b'\x00'
  inst_bytes[13] = b'\xff'
  inst_bytes[14] = b'\xff'
  inst_bytes[15] = b'\xff'
  ibuf_inst.write(Bytes::from_array(inst_bytes[:]))

  // TriangleStrip Uint16 index buffer: [0, 1, 2, 3].
  let idx_u16 = device.create_buffer(
    size=8UL,
    usage=@gpu.BUFFER_USAGE_INDEX | @gpu.BUFFER_USAGE_COPY_DST,
  )
  idx_u16.write(encode_u16s([0, 1, 2, 3]))
  defer {
    view.release()
    tex.destroy()
    vbuf.destroy()
    ibuf_inst.destroy()
    idx_u16.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|struct Out { @builtin(position) pos: vec4f, @location(0) color: vec4f }
      #|@vertex fn vs(@location(0) p: vec2f, @location(1) xoff: f32, @location(2) col: vec4f) -> Out {
      #|  return Out(vec4f(p.x + xoff, p.y, 0.0, 1.0), col);
      #|}
      #|@fragment fn fs(in: Out) -> @location(0) vec4f { return in.color; }
    ),
  )
  let pipe = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs",
    fragment_module=shader,
    fragment_entry_point="fs",
    topology=@gpu.PrimitiveTopology::TriangleStrip,
    strip_index_format=@gpu.IndexFormat::Uint16,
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
      {
        array_stride: 8UL,
        step_mode: @gpu.VertexStepMode::Instance,
        attributes: [
          {
            format: @gpu.VertexFormat::Float32,
            offset: 0UL,
            shader_location: 1U,
          },
          {
            format: @gpu.VertexFormat::Unorm8x4,
            offset: 4UL,
            shader_location: 2U,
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
  let pass = enc.begin_render_pass([
    Some(@gpu.color_attachment(view, clear={ r: 0.0, g: 0.0, b: 0.0, a: 1.0, })),
  ])
  pass.set_pipeline(pipe)
  pass.set_vertex_buffer(0U, vbuf)
  pass.set_vertex_buffer(1U, ibuf_inst)
  pass.set_index_buffer(idx_u16, @gpu.IndexFormat::Uint16)
  pass.draw_indexed(4U, instance_count=2U, base_vertex=1)
  pass.end()
  submit_checked(device, enc.finish(), "c07")

  let rgba = tex.read_rgba8_async()
  check_pixel_exact(rgba, w, 4U, 8U, 255, 0, 0, 255, "c07 inst0 red")
  check_pixel_exact(rgba, w, 12U, 8U, 0, 255, 255, 255, "c07 inst1 cyan")
  check_no_uncaptured(device, "case_07")
}

///|
async fn case_08_render_indirect(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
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
    size=48UL,
    usage=@gpu.BUFFER_USAGE_VERTEX | @gpu.BUFFER_USAGE_COPY_DST,
  )
  // Left-half triangle (verts 0..3), right-half triangle (verts 3..6).
  vbuf.write(
    encode_f32s([
      -1.0, -1.0, 0.0, -1.0, -1.0, 3.0, 0.0, -1.0, 2.0, -1.0, 0.0, 3.0,
    ]),
  )
  let ibuf_u32 = device.create_buffer(
    size=12UL,
    usage=@gpu.BUFFER_USAGE_INDEX | @gpu.BUFFER_USAGE_COPY_DST,
  )
  ibuf_u32.write(encode_u32s([3U, 4U, 5U]))
  let has_indirect = supports_indirect_execution(device)
  let indirect_usage = if has_indirect {
    @gpu.BUFFER_USAGE_INDIRECT | @gpu.BUFFER_USAGE_COPY_DST
  } else {
    @gpu.BUFFER_USAGE_COPY_DST
  }
  let indirect_draw = device.create_buffer(size=16UL, usage=indirect_usage)
  indirect_draw.write(encode_u32s([3U, 1U, 0U, 0U]))
  let indirect_indexed = device.create_buffer(size=20UL, usage=indirect_usage)
  indirect_indexed.write(encode_u32s([3U, 1U, 0U, 0U, 0U]))
  defer {
    view.release()
    tex.destroy()
    vbuf.destroy()
    ibuf_u32.destroy()
    indirect_draw.destroy()
    indirect_indexed.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@vertex fn vs(@location(0) p: vec2f) -> @builtin(position) vec4f {
      #|  return vec4f(p, 0.0, 1.0);
      #|}
      #|@fragment fn fs_red() -> @location(0) vec4f { return vec4f(1.0, 0.0, 0.0, 1.0); }
      #|@fragment fn fs_blue() -> @location(0) vec4f { return vec4f(0.0, 0.0, 1.0, 1.0); }
    ),
  )
  let vbs : Array[@gpu.VertexBufferLayout] = [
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
  ]
  let target : @gpu.ColorTargetState = {
    format: @gpu.TextureFormat::RGBA8Unorm,
    blend: None,
    write_mask: @gpu.COLOR_WRITE_ALL,
  }
  let p_red = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs",
    fragment_module=shader,
    fragment_entry_point="fs_red",
    vertex_buffers=vbs,
    targets=[Some(target)],
  )
  let p_blue = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs",
    fragment_module=shader,
    fragment_entry_point="fs_blue",
    vertex_buffers=vbs,
    targets=[Some(target)],
  )

  let enc = device.create_command_encoder()
  let pass = enc.begin_render_pass([
    Some(@gpu.color_attachment(view, clear={ r: 0.0, g: 0.0, b: 0.0, a: 1.0, })),
  ])
  pass.set_vertex_buffer(0U, vbuf)
  pass.set_pipeline(p_red)
  if has_indirect {
    pass.draw_indirect(indirect_draw)
  } else {
    pass.draw(3U)
  }
  pass.set_pipeline(p_blue)
  pass.set_index_buffer(ibuf_u32, @gpu.IndexFormat::Uint32)
  if has_indirect {
    pass.draw_indexed_indirect(indirect_indexed)
  } else {
    pass.draw_indexed(3U)
  }
  pass.end()
  submit_checked(device, enc.finish(), "c08")

  let rgba = tex.read_rgba8_async()
  check_pixel_exact(rgba, w, 2U, 12U, 255, 0, 0, 255, "c08 draw_indirect red")
  check_pixel_exact(
    rgba, w, 10U, 12U, 0, 0, 255, 255, "c08 draw_indexed_indirect blue",
  )
  check_no_uncaptured(device, "case_08")
}

///|
async fn case_09_render_blend_mrt(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let w = 8U
  let h = 8U
  let t0 = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let t1 = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::BGRA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let v0 = t0.create_view()
  let v1 = t1.create_view()
  defer {
    v0.release()
    v1.release()
    t0.destroy()
    t1.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|struct MrtOut { @location(0) c0: vec4f, @location(1) c1: vec4f }
      #|@fragment fn fs() -> MrtOut {
      #|  // c0 writes (1,1,1,1) with Constant blend (0.5,0.25,1.0,1.0) over black -> ~(128,64,255,255)
      #|  // c1 writes (1,0,1,1) with write_mask = RED|BLUE over (0,1,0,1) -> (255,255,255,255)
      #|  return MrtOut(vec4f(1.0, 1.0, 1.0, 1.0), vec4f(1.0, 0.0, 1.0, 1.0));
      #|}
    ),
  )
  let pipe = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs",
    fragment_module=shader,
    fragment_entry_point="fs",
    targets=[
      Some({
        format: @gpu.TextureFormat::RGBA8Unorm,
        blend: Some({
          color: {
            src_factor: @gpu.BlendFactor::Constant,
            dst_factor: @gpu.BlendFactor::Zero,
            operation: @gpu.BlendOperation::Add,
          },
          alpha: {
            src_factor: @gpu.BlendFactor::One,
            dst_factor: @gpu.BlendFactor::Zero,
            operation: @gpu.BlendOperation::Add,
          },
        }),
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
      Some({
        format: @gpu.TextureFormat::BGRA8Unorm,
        blend: None,
        write_mask: @gpu.COLOR_WRITE_RED | @gpu.COLOR_WRITE_BLUE,
      }),
    ],
  )

  let enc = device.create_command_encoder()
  let pass = enc.begin_render_pass([
    Some(@gpu.color_attachment(v0, clear={ r: 0.0, g: 0.0, b: 0.0, a: 1.0, })),
    Some(@gpu.color_attachment(v1, clear={ r: 0.0, g: 1.0, b: 0.0, a: 1.0, })),
  ])
  pass.set_pipeline(pipe)
  pass.set_blend_constant({ r: 0.5, g: 0.25, b: 1.0, a: 1.0, })
  pass.draw(3U)
  pass.end()
  submit_checked(device, enc.finish(), "c09")

  let rgba0 = t0.read_rgba8_async()
  let rgba1 = t1.read_rgba8_async()
  check_pixel_near(rgba0, w, 4U, 4U, 128, 64, 255, 255, 2, "c09 blend constant")
  check_pixel_exact(
    rgba1, w, 4U, 4U, 255, 255, 255, 255, "c09 MRT BGRA write_mask R|B preserves G",
  )
  check_no_uncaptured(device, "case_09")
}

///|
async fn case_10_depth_stencil_msaa(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  // Part A: Depth24PlusStencil8 depth + stencil mask (ref = 0x2A).
  let w = 16U
  let h = 16U
  let color = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let ds = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::Depth24PlusStencil8,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  )
  let cview = color.create_view()
  let dsview = ds.create_view()

  // Part B: 4x MSAA resolve texture.
  let msaa = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
    sample_count=4U,
  )
  let resolved = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let mview = msaa.create_view()
  let rview = resolved.create_view()
  defer {
    cview.release()
    dsview.release()
    color.destroy()
    ds.destroy()
    mview.release()
    rview.release()
    msaa.destroy()
    resolved.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@vertex fn vs_inner(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(
      #|    vec2f(-0.5, -0.5), vec2f(0.5, -0.5), vec2f(0.5, 0.5),
      #|    vec2f(-0.5, -0.5), vec2f(0.5, 0.5), vec2f(-0.5, 0.5),
      #|  );
      #|  return vec4f(p[i], 0.3, 1.0);
      #|}
      #|@vertex fn vs_full_near(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.2, 1.0);
      #|}
      #|@vertex fn vs_full_far(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.8, 1.0);
      #|}
      #|@vertex fn vs_diag(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, 1.0), vec2f(1.0, 1.0), vec2f(-1.0, -1.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@fragment fn fs_red() -> @location(0) vec4f { return vec4f(1.0, 0.0, 0.0, 1.0); }
      #|@fragment fn fs_green() -> @location(0) vec4f { return vec4f(0.0, 1.0, 0.0, 1.0); }
      #|@fragment fn fs_blue() -> @location(0) vec4f { return vec4f(0.0, 0.0, 1.0, 1.0); }
    ),
  )
  let target : @gpu.ColorTargetState = {
    format: @gpu.TextureFormat::RGBA8Unorm,
    blend: None,
    write_mask: @gpu.COLOR_WRITE_ALL,
  }
  let keep_face : @gpu.StencilFaceState = {
    compare: @gpu.CompareFunction::Always,
    fail_op: @gpu.StencilOperation::Keep,
    depth_fail_op: @gpu.StencilOperation::Keep,
    pass_op: @gpu.StencilOperation::Keep,
  }
  let replace_face : @gpu.StencilFaceState = {
    compare: @gpu.CompareFunction::Always,
    fail_op: @gpu.StencilOperation::Keep,
    depth_fail_op: @gpu.StencilOperation::Keep,
    pass_op: @gpu.StencilOperation::Replace,
  }
  let eq_face : @gpu.StencilFaceState = {
    compare: @gpu.CompareFunction::Equal,
    fail_op: @gpu.StencilOperation::Keep,
    depth_fail_op: @gpu.StencilOperation::Keep,
    pass_op: @gpu.StencilOperation::Keep,
  }
  let p_stencil_write = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_inner",
    fragment_module=shader,
    fragment_entry_point="fs_red",
    targets=[Some(target)],
    depth_stencil={
      format: @gpu.TextureFormat::Depth24PlusStencil8,
      depth_write_enabled: true,
      depth_compare: @gpu.CompareFunction::Less,
      stencil_front: replace_face,
      stencil_back: replace_face,
      stencil_read_mask: 0xFFU,
      stencil_write_mask: 0xFFU,
      depth_bias: 0,
      depth_bias_slope_scale: 0.0,
      depth_bias_clamp: 0.0,
    },
  )
  let p_stencil_test = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_full_near",
    fragment_module=shader,
    fragment_entry_point="fs_green",
    targets=[Some(target)],
    depth_stencil={
      format: @gpu.TextureFormat::Depth24PlusStencil8,
      depth_write_enabled: true,
      depth_compare: @gpu.CompareFunction::Less,
      stencil_front: eq_face,
      stencil_back: eq_face,
      stencil_read_mask: 0xFFU,
      stencil_write_mask: 0x00U,
      depth_bias: 0,
      depth_bias_slope_scale: 0.0,
      depth_bias_clamp: 0.0,
    },
  )
  let p_far_rejected = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_full_far",
    fragment_module=shader,
    fragment_entry_point="fs_blue",
    targets=[Some(target)],
    depth_stencil={
      format: @gpu.TextureFormat::Depth24PlusStencil8,
      depth_write_enabled: false,
      depth_compare: @gpu.CompareFunction::Less,
      stencil_front: keep_face,
      stencil_back: keep_face,
      stencil_read_mask: 0xFFU,
      stencil_write_mask: 0x00U,
      depth_bias: 0,
      depth_bias_slope_scale: 0.0,
      depth_bias_clamp: 0.0,
    },
  )
  let p_msaa = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_diag",
    fragment_module=shader,
    fragment_entry_point="fs_red",
    targets=[Some(target)],
    sample_count=4U,
  )

  let enc = device.create_command_encoder()
  let pass = enc.begin_render_pass(
    [
      Some(
        @gpu.color_attachment(cview, clear={ r: 0.0, g: 0.0, b: 0.0, a: 1.0, }),
      ),
    ],
    depth_stencil_attachment=@gpu.depth_stencil_attachment(
      dsview,
      depth={
        load: @gpu.LoadOp::Clear,
        store: @gpu.StoreOp::Store,
        clear_value: 1.0,
      },
      stencil={
        load: @gpu.LoadOp::Clear,
        store: @gpu.StoreOp::Store,
        clear_value: 0U,
      },
    ),
  )
  pass.set_stencil_reference(0x2AU)
  pass.set_pipeline(p_stencil_write)
  pass.draw(6U)
  // Fullscreen near green passes ONLY inside stencil == 0x2A (inner rect) and writes z=0.2.
  pass.set_pipeline(p_stencil_test)
  pass.draw(3U)
  // Far blue (z=0.8) passes outside inner rect (depth=1.0) and is rejected inside (depth=0.2).
  pass.set_pipeline(p_far_rejected)
  pass.draw(3U)
  pass.end()

  let mpass = enc.begin_render_pass([
    Some(
      @gpu.color_attachment(mview, resolve_target=rview, clear={
        r: 0.0,
        g: 0.0,
        b: 0.0,
        a: 1.0,
      }),
    ),
  ])
  mpass.set_pipeline(p_msaa)
  mpass.draw(3U)
  mpass.end()
  submit_checked(device, enc.finish(), "c10")

  let ds_rgba = color.read_rgba8_async()
  check_pixel_exact(
    ds_rgba, w, 8U, 8U, 0, 255, 0, 255, "c10 inner stencil+depth green",
  )
  check_pixel_exact(ds_rgba, w, 1U, 1U, 0, 0, 255, 255, "c10 outer depth blue")

  let ms_rgba = resolved.read_rgba8_async()
  check_pixel_exact(
    ms_rgba, w, 2U, 2U, 255, 0, 0, 255, "c10 msaa interior solid red",
  )
  check_pixel_exact(
    ms_rgba, w, 14U, 14U, 0, 0, 0, 255, "c10 msaa exterior clear black",
  )
  // Diagonal hypotenuse spans (0,15)->(15,0): at least one diagonal pixel must have intermediate coverage.
  let mut has_aa = false
  for k = 1U; k < 15U; k = k + 1U {
    let idx = (((15U - k) * w + k) * 4U).reinterpret_as_int()
    let r = ms_rgba[idx].to_int()
    if r > 0 && r < 255 {
      has_aa = true
    }
  }
  check(has_aa, "c10 msaa expected partial anti-aliased coverage on diagonal")
  check_no_uncaptured(device, "case_10")
}
