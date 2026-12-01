///|
/// Conformance suites 14–16: GPURenderBundle, occlusion queries + debug
/// groups/markers, async error scopes + shader compilation diagnostics, and
/// multi-region real platform surface GpuCanvasContext presentation & resize.

///|
async fn case_14_render_bundles(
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
  // Left quad triangle (0..3), right quad triangle (3..6).
  vbuf.write(
    encode_f32s([
      -1.0, -1.0, 0.0, -1.0, -1.0, 3.0, 0.0, -1.0, 2.0, -1.0, 0.0, 3.0,
    ]),
  )
  defer {
    view.release()
    tex.destroy()
    vbuf.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@vertex fn vs(@location(0) p: vec2f) -> @builtin(position) vec4f {
      #|  return vec4f(p, 0.0, 1.0);
      #|}
      #|@fragment fn fs_red() -> @location(0) vec4f { return vec4f(1.0, 0.0, 0.0, 1.0); }
      #|@fragment fn fs_green() -> @location(0) vec4f { return vec4f(0.0, 1.0, 0.0, 1.0); }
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
  let p_green = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs",
    fragment_module=shader,
    fragment_entry_point="fs_green",
    vertex_buffers=vbs,
    targets=[Some(target)],
  )

  let b1_enc = device.create_render_bundle_encoder(
    color_formats=[Some(@gpu.TextureFormat::RGBA8Unorm)],
    label="bundle-left",
  )
  b1_enc.push_debug_group("b1")
  b1_enc.insert_debug_marker("b1-draw")
  b1_enc.set_pipeline(p_red)
  b1_enc.set_vertex_buffer(0U, vbuf)
  b1_enc.draw(3U, first_vertex=0U)
  b1_enc.pop_debug_group()
  let b1 = b1_enc.finish()

  let b2_enc = device.create_render_bundle_encoder(
    color_formats=[Some(@gpu.TextureFormat::RGBA8Unorm)],
    label="bundle-right",
  )
  b2_enc.set_pipeline(p_green)
  b2_enc.set_vertex_buffer(0U, vbuf)
  b2_enc.draw(3U, first_vertex=3U)
  let b2 = b2_enc.finish()

  // Execute both bundles inside two separate render passes (verifies reuse).
  let enc = device.create_command_encoder(label="c14-bundles")
  let pass1 = enc.begin_render_pass([Some(@gpu.color_attachment(view))])
  pass1.execute_bundles([b1])
  pass1.end()
  let pass2 = enc.begin_render_pass([
    Some(@gpu.color_attachment(view, load=@gpu.LoadOp::Load)),
  ])
  pass2.execute_bundles([b2])
  pass2.end()
  submit_checked(device, enc.finish(), "c14")

  let rgba = tex.read_rgba8_async()
  check_pixel_exact(rgba, w, 2U, 12U, 255, 0, 0, 255, "c14 bundle1 left red")
  check_pixel_exact(
    rgba, w, 10U, 12U, 0, 255, 0, 255, "c14 bundle2 right green",
  )
  check_no_uncaptured(device, "case_14")
}

///|
async fn case_15_occlusion_queries(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let w = 16U
  let h = 16U
  let color = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let depth = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::Depth24Plus,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  )
  let cview = color.create_view()
  let dview = depth.create_view()
  let qs = device.create_query_set(
    type_=@gpu.QueryType::Occlusion,
    count=2U,
    label="c15-occ",
  )
  let qbuf = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_QUERY_RESOLVE | @gpu.BUFFER_USAGE_COPY_SRC,
    label="c15-qbuf",
  )
  defer {
    cview.release()
    dview.release()
    color.destroy()
    depth.destroy()
    qs.destroy()
    qbuf.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@vertex fn vs_near(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.2, 1.0);
      #|}
      #|@vertex fn vs_far(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.8, 1.0);
      #|}
      #|@fragment fn fs() -> @location(0) vec4f { return vec4f(1.0, 1.0, 0.0, 1.0); }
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
  let ds_state : @gpu.DepthStencilState = {
    format: @gpu.TextureFormat::Depth24Plus,
    depth_write_enabled: true,
    depth_compare: @gpu.CompareFunction::Less,
    stencil_front: keep_face,
    stencil_back: keep_face,
    stencil_read_mask: 0U,
    stencil_write_mask: 0U,
    depth_bias: 0,
    depth_bias_slope_scale: 0.0,
    depth_bias_clamp: 0.0,
  }
  let p_near = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_near",
    fragment_module=shader,
    fragment_entry_point="fs",
    targets=[Some(target)],
    depth_stencil=ds_state,
  )
  let p_far = device.create_render_pipeline(
    shader,
    vertex_entry_point="vs_far",
    fragment_module=shader,
    fragment_entry_point="fs",
    targets=[Some(target)],
    depth_stencil=ds_state,
  )

  let enc = device.create_command_encoder(label="c15-enc")
  enc.push_debug_group("occlusion-test")
  enc.insert_debug_marker("begin-occ")
  let pass = enc.begin_render_pass(
    [Some(@gpu.color_attachment(cview))],
    depth_stencil_attachment=@gpu.depth_stencil_attachment(dview, depth={
      load: @gpu.LoadOp::Clear,
      store: @gpu.StoreOp::Store,
      clear_value: 1.0,
    }),
    occlusion_query_set=qs,
  )
  pass.push_debug_group("visible")
  pass.insert_debug_marker("draw-near")
  pass.set_pipeline(p_near)
  pass.begin_occlusion_query(0U)
  pass.draw(3U)
  pass.end_occlusion_query()
  pass.pop_debug_group()

  pass.push_debug_group("occluded")
  pass.set_pipeline(p_far)
  pass.begin_occlusion_query(1U)
  pass.draw(3U)
  pass.end_occlusion_query()
  pass.pop_debug_group()
  pass.end()

  enc.resolve_query_set(qs, first_query=0U, query_count=2U, qbuf)
  enc.pop_debug_group()
  submit_checked(device, enc.finish(), "c15")

  let bytes = qbuf.read_async_bytes()
  let q0 = u64_le(bytes, 0)
  let q1 = u64_le(bytes, 8)
  check(q0 > 0UL, "c15 visible occlusion query must be > 0, got \{q0}")
  check(q1 == 0UL, "c15 depth-rejected occlusion query must be 0, got \{q1}")
  check_no_uncaptured(device, "case_15")
}

///|
async fn case_16_errors_and_canvas(
  ctx : @gpu.GpuContext,
  canvas_nodes~ : ArrayView[Int32],
  on_resize~ : (Int32, UInt32, UInt32) -> Unit,
) -> Unit raise @gpu.GpuError {
  let device = ctx.device()

  // Part A: Async error scope catches WGSL validation error cleanly WITHOUT
  // leaking into take_uncaptured_errors(), and compilation_info_async reports diagnostics.
  device.push_error_scope()
  let bad_shader = device.create_shader_module(
    "@compute @workgroup_size(1)\nfn bad() {\n  let x: u32 = undefined_ident;\n}\n",
    label="c16-broken-wgsl",
  )
  let scoped = device.pop_error_scope_async()
  check(
    scoped.length() > 0,
    "c16 expected validation error inside pop_error_scope_async",
  )
  check(
    scoped[0].kind == @gpu.GpuErrorKind::Validation,
    "c16 expected Validation error kind",
  )
  let msgs = bad_shader.compilation_info_async()
  let mut saw_error_msg = false
  for m in msgs {
    if m.type_ == @gpu.CompilationMessageType::Error && m.message.length() > 0 {
      saw_error_msg = true
    }
  }
  check(
    saw_error_msg,
    "c16 expected at least one Error message from compilation_info_async (got \{msgs.length()})",
  )
  check_no_uncaptured(device, "case_16_error_scope_no_leak")

  // Part B: Multi-region real platform surface GpuCanvasContext presentation,
  // pixel readback, dynamic resize, and unconfigure.
  if canvas_nodes.length() >= 2 {
    let n1 = canvas_nodes[0]
    let n2 = canvas_nodes[1]
    on_resize(n1, 16U, 16U)
    on_resize(n2, 16U, 16U)
    let c1 = device.get_canvas_context(n1, width=16U, height=16U)
    let c2 = device.get_canvas_context(n2, width=16U, height=16U)
    defer {
      c1.unconfigure()
      c2.unconfigure()
    }
    let shader = device.create_shader_module(
      (
        #|@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
        #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
        #|  return vec4f(p[i], 0.0, 1.0);
        #|}
        #|@fragment fn fs_red() -> @location(0) vec4f { return vec4f(1.0, 0.0, 0.0, 1.0); }
        #|@fragment fn fs_blue() -> @location(0) vec4f { return vec4f(0.0, 0.0, 1.0, 1.0); }
        #|@fragment fn fs_green() -> @location(0) vec4f { return vec4f(0.0, 1.0, 0.0, 1.0); }
      ),
    )
    let p_red = device.create_render_pipeline(
      shader,
      vertex_entry_point="vs",
      fragment_module=shader,
      fragment_entry_point="fs_red",
      targets=[
        Some({
          format: c1.format(),
          blend: None,
          write_mask: @gpu.COLOR_WRITE_ALL,
        }),
      ],
    )
    let p_blue = device.create_render_pipeline(
      shader,
      vertex_entry_point="vs",
      fragment_module=shader,
      fragment_entry_point="fs_blue",
      targets=[
        Some({
          format: c2.format(),
          blend: None,
          write_mask: @gpu.COLOR_WRITE_ALL,
        }),
      ],
    )
    let p_green = device.create_render_pipeline(
      shader,
      vertex_entry_point="vs",
      fragment_module=shader,
      fragment_entry_point="fs_green",
      targets=[
        Some({
          format: c1.format(),
          blend: None,
          write_mask: @gpu.COLOR_WRITE_ALL,
        }),
      ],
    )

    let v1 = c1.get_current_texture_view()
    let v2 = c2.get_current_texture_view()
    let enc = device.create_command_encoder(label="c16-multi-canvas")
    let pass1 = enc.begin_render_pass([Some(@gpu.color_attachment(v1))])
    pass1.set_pipeline(p_red)
    pass1.draw(3U)
    pass1.end()
    let pass2 = enc.begin_render_pass([Some(@gpu.color_attachment(v2))])
    pass2.set_pipeline(p_blue)
    pass2.draw(3U)
    pass2.end()
    submit_checked(device, enc.finish(), "c16_multi")
    ctx.present_frame()
    // Queue readbacks immediately before yielding so browser GPUCanvasContext
    // captures the current frame's texture before end-of-turn presentation,
    // while native WgpuExecutor reads from the presented surface snapshot.
    let r1 = c1.read_rgba8_begin()
    let r2 = c2.read_rgba8_begin()
    v1.release()
    v2.release()
    let px1 = r1.wait()
    let px2 = r2.wait()
    check_eq_int(px1.length(), 16 * 16 * 4, "c16 canvas1 byte length")
    check_eq_int(px2.length(), 16 * 16 * 4, "c16 canvas2 byte length")
    check_pixel_exact(px1, 16U, 8U, 8U, 255, 0, 0, 255, "c16 canvas1 red")
    check_pixel_exact(px2, 16U, 8U, 8U, 0, 0, 255, 255, "c16 canvas2 blue")

    // Resize canvas 1 to 32x24, render solid green, present, and verify pixels.
    on_resize(n1, 32U, 24U)
    c1.configure(width=32U, height=24U)
    let v1r = c1.get_current_texture_view()
    let enc2 = device.create_command_encoder(label="c16-resize-canvas1")
    let pass1r = enc2.begin_render_pass([Some(@gpu.color_attachment(v1r))])
    pass1r.set_pipeline(p_green)
    pass1r.draw(3U)
    pass1r.end()
    submit_checked(device, enc2.finish(), "c16_resize")
    ctx.present_frame()
    let r1r = c1.read_rgba8_begin()
    v1r.release()
    let px1r = r1r.wait()
    check_eq_int(px1r.length(), 32 * 24 * 4, "c16 resized canvas1 byte length")
    check_pixel_exact(
      px1r, 32U, 16U, 12U, 0, 255, 0, 255, "c16 resized canvas1 green",
    )
    check_no_uncaptured(device, "case_16_canvas")
  }
}

///|
async fn case_17_lifecycle_typed_and_surface(
  ctx : @gpu.GpuContext,
  canvas_nodes~ : ArrayView[Int32],
  on_resize~ : (Int32, UInt32, UInt32) -> Unit,
) -> Unit raise @gpu.GpuError {
  let device = ctx.device()
  check(device.backend().length() > 0, "c17 device.backend() non-empty")
  check(
    device.limits().max_texture_dimension_2d >= 2048U,
    "c17 device.limits() valid",
  )
  let _ = device.features()
  let _ = device.has_feature("float32-filterable")
  let _ = device.adapter_info()
  let _ = device.preferred_canvas_format()

  // 1. Typed create_buffer_init + odd 6-byte Uint16 index buffer rendered to RGBA8 texture.
  let vbuf = device.create_buffer_init(
    @gpu.f32_array_to_bytes([-1.0, -1.0, 3.0, -1.0, -1.0, 3.0])[:],
    usage=@gpu.BUFFER_USAGE_VERTEX,
    label="c17-verts",
  )
  let ibuf = device.create_buffer_init(
    @gpu.u16_array_to_bytes([0, 1, 2])[:],
    usage=@gpu.BUFFER_USAGE_INDEX,
    label="c17-odd-u16-idx",
  )
  check(vbuf.size() == 24UL, "c17 vbuf size")
  check(ibuf.size() == 8UL, "c17 odd 6-byte ibuf auto-aligned to 8")
  let tex = device.create_texture(
    width=8U,
    height=8U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  check(tex.width() == 8U && tex.height() == 8U, "c17 tex dims")
  check(tex.depth_or_array_layers() == 1U, "c17 tex layers")
  check(
    tex.mip_level_count() == 1U && tex.sample_count() == 1U,
    "c17 tex mip/sample",
  )
  check(tex.dimension() == @gpu.TextureDimension::D2, "c17 tex dim")
  check(tex.format() == @gpu.TextureFormat::RGBA8Unorm, "c17 tex fmt")
  let view = tex.create_view()

  let rshader = device.create_shader_module(
    (
      #|@vertex fn vs(@location(0) p: vec2f) -> @builtin(position) vec4f {
      #|  return vec4f(p, 0.0, 1.0);
      #|}
      #|@fragment fn fs() -> @location(0) vec4f {
      #|  return vec4f(0.0, 1.0, 0.5, 1.0);
      #|}
    ),
  )
  let rpipe = device.create_render_pipeline(
    rshader,
    vertex_entry_point="vs",
    fragment_module=rshader,
    fragment_entry_point="fs",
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
  let enc = device.create_command_encoder(label="c17-render")
  let pass = enc.begin_render_pass([Some(@gpu.color_attachment(view))])
  pass.set_pipeline(rpipe)
  pass.set_vertex_buffer(0U, vbuf)
  pass.set_index_buffer(ibuf, @gpu.IndexFormat::Uint16)
  pass.draw_indexed(3U)
  pass.end()
  submit_checked(device, enc.finish(), "c17_render")
  let rgba = tex.read_rgba8_async()
  check_pixel_near(rgba, 8U, 4U, 4U, 0, 255, 128, 255, 1, "c17 odd u16 draw")

  // 2. Typed compute buffer init + bytes_to_f32_array readback + explicit .release() on all 7 handle types.
  let cbuf = device.create_buffer_init(
    @gpu.f32_array_to_bytes([1.0, 2.0, 3.0, 4.0])[:],
    usage=@gpu.BUFFER_USAGE_STORAGE | @gpu.BUFFER_USAGE_COPY_SRC,
    label="c17-f32-buf",
  )
  let cshader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var<storage, read_write> xs: array<f32, 4>;
      #|@compute @workgroup_size(4)
      #|fn main(@builtin(global_invocation_id) id: vec3u) {
      #|  xs[id.x] = xs[id.x] * 2.5 + 1.0;
      #|}
    ),
  )
  let sampler = device.create_sampler()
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
  let cpipe = device.create_compute_pipeline(
    layout=pl,
    cshader,
    entry_point="main",
  )
  let bg = device.create_bind_group(
    bgl,
    [{ binding: 0U, resource: cbuf.as_binding(), }],
    label="c17-bg",
  )
  let cenc = device.create_command_encoder(label="c17-compute")
  let cpass = cenc.begin_compute_pass()
  cpass.set_pipeline(cpipe)
  cpass.set_bind_group(0U, bg)
  cpass.dispatch_workgroups(1U)
  cpass.end()
  submit_checked(device, cenc.finish(), "c17_compute")
  let out_bytes = cbuf.read_async_bytes()
  let out_f32s = @gpu.bytes_to_f32_array(out_bytes[:])
  check_eq_int(out_f32s.length(), 4, "c17 f32 count")
  check(
    out_f32s[0] == 3.5 &&
    out_f32s[1] == 6.0 &&
    out_f32s[2] == 8.5 &&
    out_f32s[3] == 11.0,
    "c17 f32 compute values mismatch",
  )

  // Release all resources explicitly.
  bg.release()
  cpipe.release()
  rpipe.release()
  pl.release()
  bgl.release()
  sampler.release()
  cshader.release()
  rshader.release()
  view.release()
  tex.destroy()
  vbuf.destroy()
  ibuf.destroy()
  cbuf.destroy()

  // 3. Zero-snapshot real surface presentation (`set_preserve_drawing_buffer(false)`).
  if canvas_nodes.length() >= 1 {
    let n1 = canvas_nodes[0]
    on_resize(n1, 16U, 16U)
    let c = device.get_canvas_context(n1, width=16U, height=16U)
    defer c.unconfigure()
    c.set_preserve_drawing_buffer(false)
    check(!c.preserve_drawing_buffer(), "c17 preserve_drawing_buffer=false")
    let cv = c.get_current_texture_view()
    let senc = device.create_command_encoder(label="c17-no-snapshot")
    let spass = senc.begin_render_pass([
      Some(
        @gpu.color_attachment(cv, clear={ r: 0.25, g: 0.5, b: 0.75, a: 1.0, }),
      ),
    ])
    spass.end()
    submit_checked(device, senc.finish(), "c17_surface")
    ctx.present_frame()
    cv.release()
  }
  check_no_uncaptured(device, "case_17")
}
