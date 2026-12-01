///|
test "WebGPU version string" {
  assert_eq(@WebGPU.version(), "0.2.0")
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
