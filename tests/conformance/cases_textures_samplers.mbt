///|
/// Conformance suites 11–13: mipmaps, samplers (linear/repeat/comparison shadow),
/// 2D-Array / Cube / 3D textures + GPU texture copy round-trip, and compute
/// storage textures.

///|
async fn case_11_textures_mipmaps_samplers(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  // 2x2 texture with 2 mip levels:
  // mip 0 (2x2): left column red, right column blue -> linear sample at u=0.5 gives ~(128, 0, 128, 255).
  // mip 1 (1x1): solid green -> sampler with lod_min_clamp=1.0 gives (0, 255, 0, 255).
  let src_tex = device.create_texture(
    width=2U,
    height=2U,
    mip_level_count=2U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_TEXTURE_BINDING | @gpu.TEXTURE_USAGE_COPY_DST,
  )
  device.write_texture(
    src_tex,
    b"\xff\x00\x00\xff\x00\x00\xff\xff\xff\x00\x00\xff\x00\x00\xff\xff",
    bytes_per_row=8U,
    width=2U,
    height=2U,
    mip_level=0U,
  )
  device.write_texture(
    src_tex,
    b"\x00\xff\x00\xff",
    bytes_per_row=4U,
    width=1U,
    height=1U,
    mip_level=1U,
  )
  let src_view = src_tex.create_view()

  let smp_lin = device.create_sampler(
    address_mode_u=@gpu.AddressMode::Repeat,
    address_mode_v=@gpu.AddressMode::MirrorRepeat,
    mag_filter=@gpu.FilterMode::Linear,
    min_filter=@gpu.FilterMode::Linear,
    mipmap_filter=@gpu.MipmapFilterMode::Nearest,
    lod_min_clamp=0.0,
    lod_max_clamp=0.0,
  )
  let smp_mip1 = device.create_sampler(
    mag_filter=@gpu.FilterMode::Nearest,
    min_filter=@gpu.FilterMode::Nearest,
    mipmap_filter=@gpu.MipmapFilterMode::Nearest,
    lod_min_clamp=1.0,
    lod_max_clamp=1.0,
  )

  // Depth32Float shadow map cleared to 0.5, sampled with CompareFunction::Less:
  // ref=0.25 < 0.5 -> 1.0 (white); ref=0.75 < 0.5 -> 0.0 (black).
  let depth_tex = device.create_texture(
    width=4U,
    height=4U,
    format=@gpu.TextureFormat::Depth32Float,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT |
      @gpu.TEXTURE_USAGE_TEXTURE_BINDING,
  )
  let depth_view = depth_tex.create_view()
  let smp_cmp = device.create_sampler(
    mag_filter=@gpu.FilterMode::Nearest,
    min_filter=@gpu.FilterMode::Nearest,
    compare=@gpu.CompareFunction::Less,
  )

  let out_tex = device.create_texture(
    width=4U,
    height=1U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let out_view = out_tex.create_view()
  defer {
    src_view.release()
    depth_view.release()
    out_view.release()
    src_tex.destroy()
    depth_tex.destroy()
    out_tex.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var t_color: texture_2d<f32>;
      #|@group(0) @binding(1) var s_lin: sampler;
      #|@group(0) @binding(2) var s_mip1: sampler;
      #|@group(0) @binding(3) var t_depth: texture_depth_2d;
      #|@group(0) @binding(4) var s_cmp: sampler_comparison;
      #|@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@fragment fn fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
      #|  let x = u32(pos.x);
      #|  let c_lin = textureSample(t_color, s_lin, vec2f(1.5, 0.5));
      #|  let c_mip1 = textureSample(t_color, s_mip1, vec2f(0.5, 0.5));
      #|  let sh_pass = textureSampleCompare(t_depth, s_cmp, vec2f(0.5, 0.5), 0.25);
      #|  let sh_fail = textureSampleCompare(t_depth, s_cmp, vec2f(0.5, 0.5), 0.75);
      #|  if (x == 0u) { return c_lin; }
      #|  if (x == 1u) { return c_mip1; }
      #|  if (x == 2u) { return vec4f(sh_pass, sh_pass, sh_pass, 1.0); }
      #|  return vec4f(sh_fail, sh_fail, sh_fail, 1.0);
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
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let bg = device.create_bind_group(
    pipe.get_bind_group_layout(0U),
    [
      { binding: 0U, resource: src_view.as_binding(), },
      { binding: 1U, resource: smp_lin.as_binding(), },
      { binding: 2U, resource: smp_mip1.as_binding(), },
      { binding: 3U, resource: depth_view.as_binding(), },
      { binding: 4U, resource: smp_cmp.as_binding(), },
    ],
    label="c11-bg",
  )

  let enc = device.create_command_encoder()
  // Clear depth_tex to 0.5.
  let dpass = enc.begin_render_pass(
    [],
    depth_stencil_attachment=@gpu.depth_stencil_attachment(depth_view, depth={
      load: @gpu.LoadOp::Clear,
      store: @gpu.StoreOp::Store,
      clear_value: 0.5,
    }),
  )
  dpass.end()
  // Sample mip0 linear, mip1, and comparison shadow map into 4x1 output.
  let cpass = enc.begin_render_pass([Some(@gpu.color_attachment(out_view))])
  cpass.set_pipeline(pipe)
  cpass.set_bind_group(0U, bg)
  cpass.draw(3U)
  cpass.end()
  submit_checked(device, enc.finish(), "c11")

  let rgba = out_tex.read_rgba8_async()
  check_pixel_near(
    rgba, 4U, 0U, 0U, 128, 0, 128, 255, 8, "c11 linear+repeat midpoint",
  )
  check_pixel_exact(rgba, 4U, 1U, 0U, 0, 255, 0, 255, "c11 mip1 green")
  check_pixel_exact(
    rgba, 4U, 2U, 0U, 255, 255, 255, 255, "c11 shadow compare pass",
  )
  check_pixel_exact(rgba, 4U, 3U, 0U, 0, 0, 0, 255, "c11 shadow compare fail")
  check_no_uncaptured(device, "case_11")
}

///|
async fn case_12_textures_array_cube_3d(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  // 1. 2D Array texture (2x2 x 2 layers): layer 0 via write_texture (red),
  //    layer 1 via copy_buffer_to_texture -> copy_texture_to_texture (green),
  //    plus copy_texture_to_buffer verification!
  let arr_src = device.create_texture(
    width=2U,
    height=2U,
    depth_or_array_layers=2U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_COPY_SRC |
      @gpu.TEXTURE_USAGE_COPY_DST |
      @gpu.TEXTURE_USAGE_TEXTURE_BINDING,
  )
  let arr_dst = device.create_texture(
    width=2U,
    height=2U,
    depth_or_array_layers=2U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_COPY_SRC |
      @gpu.TEXTURE_USAGE_COPY_DST |
      @gpu.TEXTURE_USAGE_TEXTURE_BINDING,
  )
  device.write_texture(
    arr_dst,
    solid_rgba(2U, 2U, b'\xff', b'\x00', b'\x00', b'\xff'),
    bytes_per_row=8U,
    width=2U,
    height=2U,
    z=0U,
  )
  // Upload green 2x2 into staging buffer (256-byte row pitch) -> arr_src layer 1 -> arr_dst layer 1 -> readback buf.
  let stage_in = device.create_buffer(
    size=512UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
  )
  let stage_out = device.create_buffer(
    size=512UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
  )
  let row_green = FixedArray::make(512, b'\x00')
  for row = 0; row < 2; row = row + 1 {
    for col = 0; col < 2; col = col + 1 {
      let at = row * 256 + col * 4
      row_green[at] = b'\x00'
      row_green[at + 1] = b'\xff'
      row_green[at + 2] = b'\x00'
      row_green[at + 3] = b'\xff'
    }
  }
  stage_in.write(Bytes::from_array(row_green[:]))

  // 2. Cube texture (2x2 x 6 faces): +X=red, -X=green, +Y=blue, -Y=yellow, +Z=cyan, -Z=magenta.
  let cube_tex = device.create_texture(
    width=2U,
    height=2U,
    depth_or_array_layers=6U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_COPY_DST | @gpu.TEXTURE_USAGE_TEXTURE_BINDING,
  )
  let face_colors : Array[(Byte, Byte, Byte)] = [
    (b'\xff', b'\x00', b'\x00'),
    (b'\x00', b'\xff', b'\x00'),
    (b'\x00', b'\x00', b'\xff'),
    (b'\xff', b'\xff', b'\x00'),
    (b'\x00', b'\xff', b'\xff'),
    (b'\xff', b'\x00', b'\xff'),
  ]
  for f = 0; f < 6; f = f + 1 {
    let (r, g, b) = face_colors[f]
    device.write_texture(
      cube_tex,
      solid_rgba(2U, 2U, r, g, b, b'\xff'),
      bytes_per_row=8U,
      width=2U,
      height=2U,
      z=f.reinterpret_as_uint(),
    )
  }

  // 3. 3D volume texture (2x2x2): z=0 orange (255,128,0), z=1 purple (128,0,255).
  let vol_tex = device.create_texture(
    width=2U,
    height=2U,
    depth_or_array_layers=2U,
    dimension=@gpu.TextureDimension::D3,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_COPY_DST | @gpu.TEXTURE_USAGE_TEXTURE_BINDING,
  )
  device.write_texture(
    vol_tex,
    solid_rgba(2U, 2U, b'\xff', b'\x80', b'\x00', b'\xff'),
    bytes_per_row=8U,
    width=2U,
    height=2U,
    z=0U,
  )
  device.write_texture(
    vol_tex,
    solid_rgba(2U, 2U, b'\x80', b'\x00', b'\xff', b'\xff'),
    bytes_per_row=8U,
    width=2U,
    height=2U,
    z=1U,
  )

  let arr_view = arr_dst.create_view(desc={
    label: None,
    format: None,
    dimension: Some(@gpu.TextureViewDimension::D2Array),
    aspect: @gpu.TextureAspect::All,
    base_mip_level: 0U,
    mip_level_count: Some(1U),
    base_array_layer: 0U,
    array_layer_count: Some(2U),
  })
  let cube_view = cube_tex.create_view(desc={
    label: None,
    format: None,
    dimension: Some(@gpu.TextureViewDimension::Cube),
    aspect: @gpu.TextureAspect::All,
    base_mip_level: 0U,
    mip_level_count: Some(1U),
    base_array_layer: 0U,
    array_layer_count: Some(6U),
  })
  let vol_view = vol_tex.create_view(desc={
    label: None,
    format: None,
    dimension: Some(@gpu.TextureViewDimension::D3),
    aspect: @gpu.TextureAspect::All,
    base_mip_level: 0U,
    mip_level_count: Some(1U),
    base_array_layer: 0U,
    array_layer_count: Some(1U),
  })
  let smp = device.create_sampler()
  let out_tex = device.create_texture(
    width=10U,
    height=1U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let out_view = out_tex.create_view()
  defer {
    arr_view.release()
    cube_view.release()
    vol_view.release()
    out_view.release()
    arr_src.destroy()
    arr_dst.destroy()
    cube_tex.destroy()
    vol_tex.destroy()
    out_tex.destroy()
    stage_in.destroy()
    stage_out.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var t_arr: texture_2d_array<f32>;
      #|@group(0) @binding(1) var t_cube: texture_cube<f32>;
      #|@group(0) @binding(2) var t_vol: texture_3d<f32>;
      #|@group(0) @binding(3) var smp: sampler;
      #|@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
      #|  let p = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
      #|  return vec4f(p[i], 0.0, 1.0);
      #|}
      #|@fragment fn fs(@builtin(position) pos: vec4f) -> @location(0) vec4f {
      #|  let x = u32(pos.x);
      #|  let a0 = textureSample(t_arr, smp, vec2f(0.5, 0.5), 0);
      #|  let a1 = textureSample(t_arr, smp, vec2f(0.5, 0.5), 1);
      #|  let c0 = textureSample(t_cube, smp, vec3f(1.0, 0.0, 0.0));
      #|  let c1 = textureSample(t_cube, smp, vec3f(-1.0, 0.0, 0.0));
      #|  let c2 = textureSample(t_cube, smp, vec3f(0.0, 1.0, 0.0));
      #|  let c3 = textureSample(t_cube, smp, vec3f(0.0, -1.0, 0.0));
      #|  let c4 = textureSample(t_cube, smp, vec3f(0.0, 0.0, 1.0));
      #|  let c5 = textureSample(t_cube, smp, vec3f(0.0, 0.0, -1.0));
      #|  let v0 = textureSample(t_vol, smp, vec3f(0.5, 0.5, 0.25));
      #|  let v1 = textureSample(t_vol, smp, vec3f(0.5, 0.5, 0.75));
      #|  switch x {
      #|    case 0u: { return a0; }
      #|    case 1u: { return a1; }
      #|    case 2u: { return c0; }
      #|    case 3u: { return c1; }
      #|    case 4u: { return c2; }
      #|    case 5u: { return c3; }
      #|    case 6u: { return c4; }
      #|    case 7u: { return c5; }
      #|    case 8u: { return v0; }
      #|    default: { return v1; }
      #|  }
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
        blend: None,
        write_mask: @gpu.COLOR_WRITE_ALL,
      }),
    ],
  )
  let bg = device.create_bind_group(
    pipe.get_bind_group_layout(0U),
    [
      { binding: 0U, resource: arr_view.as_binding(), },
      { binding: 1U, resource: cube_view.as_binding(), },
      { binding: 2U, resource: vol_view.as_binding(), },
      { binding: 3U, resource: smp.as_binding(), },
    ],
    label="c12-bg",
  )

  let enc = device.create_command_encoder()
  enc.copy_buffer_to_texture(
    stage_in,
    bytes_per_row=256U,
    rows_per_image=2U,
    arr_src,
    origin_z=1U,
    width=2U,
    height=2U,
  )
  enc.copy_texture_to_texture(
    arr_src,
    source_origin_z=1U,
    arr_dst,
    destination_origin_z=1U,
    width=2U,
    height=2U,
  )
  enc.copy_texture_to_buffer(
    arr_dst,
    origin_z=1U,
    stage_out,
    bytes_per_row=256U,
    rows_per_image=2U,
    width=2U,
    height=2U,
  )
  let pass = enc.begin_render_pass([Some(@gpu.color_attachment(out_view))])
  pass.set_pipeline(pipe)
  pass.set_bind_group(0U, bg)
  pass.draw(3U)
  pass.end()
  submit_checked(device, enc.finish(), "c12")

  // Verify copy_texture_to_buffer output (layer 1 = green).
  let copied = stage_out.read_async_bytes(offset=0UL, size=8UL)
  check_eq_int(copied[0].to_int(), 0, "c12 copy_t2b r")
  check_eq_int(copied[1].to_int(), 255, "c12 copy_t2b g")
  check_eq_int(copied[2].to_int(), 0, "c12 copy_t2b b")
  check_eq_int(copied[3].to_int(), 255, "c12 copy_t2b a")

  let rgba = out_tex.read_rgba8_async()
  check_pixel_exact(rgba, 10U, 0U, 0U, 255, 0, 0, 255, "c12 array layer 0 red")
  check_pixel_exact(
    rgba, 10U, 1U, 0U, 0, 255, 0, 255, "c12 array layer 1 green",
  )
  check_pixel_exact(rgba, 10U, 2U, 0U, 255, 0, 0, 255, "c12 cube +X red")
  check_pixel_exact(rgba, 10U, 3U, 0U, 0, 255, 0, 255, "c12 cube -X green")
  check_pixel_exact(rgba, 10U, 4U, 0U, 0, 0, 255, 255, "c12 cube +Y blue")
  check_pixel_exact(rgba, 10U, 5U, 0U, 255, 255, 0, 255, "c12 cube -Y yellow")
  check_pixel_exact(rgba, 10U, 6U, 0U, 0, 255, 255, 255, "c12 cube +Z cyan")
  check_pixel_exact(rgba, 10U, 7U, 0U, 255, 0, 255, 255, "c12 cube -Z magenta")
  check_pixel_exact(
    rgba, 10U, 8U, 0U, 255, 128, 0, 255, "c12 3d slice 0 orange",
  )
  check_pixel_exact(
    rgba, 10U, 9U, 0U, 128, 0, 255, 255, "c12 3d slice 1 purple",
  )
  check_no_uncaptured(device, "case_12")
}

///|
async fn case_13_compute_storage_texture(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let w = 4U
  let h = 4U
  let tex = device.create_texture(
    width=w,
    height=h,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_STORAGE_BINDING | @gpu.TEXTURE_USAGE_COPY_SRC,
  )
  let view = tex.create_view()
  defer {
    view.release()
    tex.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var out_tex: texture_storage_2d<rgba8unorm, write>;
      #|@compute @workgroup_size(4, 4)
      #|fn main(@builtin(global_invocation_id) id: vec3u) {
      #|  let odd = ((id.x + id.y) & 1u) == 1u;
      #|  let c = select(vec4f(1.0, 0.0, 0.0, 1.0), vec4f(0.0, 1.0, 1.0, 1.0), odd);
      #|  textureStore(out_tex, vec2i(id.xy), c);
      #|}
    ),
  )
  let bgl = device.create_bind_group_layout([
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
  let pl = device.create_pipeline_layout([bgl])
  let pipe = device.create_compute_pipeline(
    layout=pl,
    shader,
    entry_point="main",
  )
  let bg = device.create_bind_group(
    bgl,
    [{ binding: 0U, resource: view.as_storage_binding(), }],
    label="c13-bg",
  )

  let enc = device.create_command_encoder()
  let cp = enc.begin_compute_pass()
  cp.set_pipeline(pipe)
  cp.set_bind_group(0U, bg)
  cp.dispatch_workgroups(1U)
  cp.end()
  submit_checked(device, enc.finish(), "c13")

  let rgba = tex.read_rgba8_async()
  check_pixel_exact(rgba, w, 0U, 0U, 255, 0, 0, 255, "c13 checker (0,0) red")
  check_pixel_exact(rgba, w, 1U, 0U, 0, 255, 255, 255, "c13 checker (1,0) cyan")
  check_pixel_exact(rgba, w, 1U, 1U, 255, 0, 0, 255, "c13 checker (1,1) red")
  check_pixel_exact(rgba, w, 2U, 3U, 0, 255, 255, 255, "c13 checker (2,3) cyan")
  check_no_uncaptured(device, "case_13")
}
