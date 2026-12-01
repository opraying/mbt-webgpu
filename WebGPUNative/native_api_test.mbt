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
