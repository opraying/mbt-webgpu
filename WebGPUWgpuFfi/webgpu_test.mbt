///|
fn gpu(
  descriptor? : @WebGPUWgpuFfi.DeviceDescriptor,
) -> (@WebGPUWgpuFfi.Instance, @WebGPUWgpuFfi.Device, @WebGPUWgpuFfi.Queue) {
  let instance = @WebGPUWgpuFfi.create_instance().unwrap()
  let adapter = match instance.request_adapter_sync() {
    Ok(a) => a
    Err(e) => abort(e)
  }
  let device = match adapter.request_device_sync(instance, descriptor?) {
    Ok(d) => d
    Err(e) => abort(e)
  }
  adapter.release()
  (instance, device, device.get_queue().unwrap())
}

///|
fn u32_at(bytes : Bytes, offset : Int32) -> UInt32 {
  bytes[offset].to_uint() |
  (bytes[offset + 1].to_uint() << 8) |
  (bytes[offset + 2].to_uint() << 16) |
  (bytes[offset + 3].to_uint() << 24)
}

///|
test "bitflag values match the linked headers" {
  assert_eq(@WebGPUWgpuFfi.selfcheck(), 0)
}

///|
test "compute shader writes a storage buffer that maps back" {
  let (instance, device, queue) = gpu()
  let n = 64
  let size = (n * 4).to_uint64()
  let storage = device
    .create_buffer(
      @WebGPUWgpuFfi.BufferDescriptor::new(
        label="storage",
        usage=@WebGPUWgpuFfi.BufferUsage::storage() |
          @WebGPUWgpuFfi.BufferUsage::copy_src(),
        size~,
      ),
    )
    .unwrap()
  let readback = device
    .create_buffer(
      @WebGPUWgpuFfi.BufferDescriptor::new(
        usage=@WebGPUWgpuFfi.BufferUsage::map_read() |
          @WebGPUWgpuFfi.BufferUsage::copy_dst(),
        size~,
      ),
    )
    .unwrap()
  let module_ = device
    .create_shader_module_wgsl(
      (
        #|@group(0) @binding(0) var<storage, read_write> out : array<u32>;
        #|@compute @workgroup_size(64)
        #|fn main(@builtin(global_invocation_id) id : vec3<u32>) {
        #|  out[id.x] = id.x * 3u + 7u;
        #|}
      ),
    )
    .unwrap()
  let pipeline = device
    .create_compute_pipeline(
      @WebGPUWgpuFfi.ComputePipelineDescriptor::new(
        compute=@WebGPUWgpuFfi.ComputeState::new(
          module_~,
          entry_point=Some("main"),
        ),
      ),
    )
    .unwrap()
  let bind_group = device
    .create_bind_group(
      @WebGPUWgpuFfi.BindGroupDescriptor::new(
        layout=pipeline.get_bind_group_layout(0).unwrap(),
        entries=[
          @WebGPUWgpuFfi.BindGroupEntry::new(
            binding=0,
            buffer=Some(storage),
            size~,
          ),
        ],
      ),
    )
    .unwrap()
  let encoder = device.create_command_encoder().unwrap()
  let pass = encoder.begin_compute_pass().unwrap()
  pass.set_pipeline(pipeline)
  pass.set_bind_group(0, Some(bind_group), [])
  pass.dispatch_workgroups(1, 1, 1)
  pass.end()
  pass.release()
  encoder.copy_buffer_to_buffer(storage, 0, readback, 0, size)
  queue.submit([encoder.finish().unwrap()])
  let bytes = match readback.map_read_sync(device, size~) {
    Ok(b) => b
    Err(e) => abort(e)
  }
  assert_eq(bytes.length(), n * 4)
  for i in 0..<n {
    assert_eq(u32_at(bytes, i * 4), (i * 3 + 7).reinterpret_as_uint())
  }
  device.release()
  instance.release()
}

///|
test "offscreen render pass draws a triangle into an RGBA8 texture" {
  let (instance, device, queue) = gpu()
  let w = 64U
  let h = 64U
  let format = @WebGPUWgpuFfi.TextureFormat::RGBA8Unorm
  let texture = device
    .create_texture(
      @WebGPUWgpuFfi.TextureDescriptor::new(
        usage=@WebGPUWgpuFfi.TextureUsage::render_attachment() |
          @WebGPUWgpuFfi.TextureUsage::copy_src(),
        size=@WebGPUWgpuFfi.Extent3D::new(width=w, height=h),
        format~,
      ),
    )
    .unwrap()
  let view = texture.create_view().unwrap()
  let module_ = device
    .create_shader_module_wgsl(
      (
        #|@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4<f32> {
        #|  var p = array<vec2<f32>, 3>(vec2(0.0, 0.8), vec2(-0.8, -0.8), vec2(0.8, -0.8));
        #|  return vec4(p[i], 0.0, 1.0);
        #|}
        #|@fragment fn fs() -> @location(0) vec4<f32> {
        #|  return vec4(1.0, 0.0, 0.0, 1.0);
        #|}
      ),
    )
    .unwrap()
  let pipeline = device
    .create_render_pipeline(
      @WebGPUWgpuFfi.RenderPipelineDescriptor::new(
        vertex=@WebGPUWgpuFfi.VertexState::new(module_~, entry_point=Some("vs")),
        fragment=Some(
          @WebGPUWgpuFfi.FragmentState::new(module_~, entry_point=Some("fs"), targets=[
            @WebGPUWgpuFfi.ColorTargetState::new(format~),
          ]),
        ),
      ),
    )
    .unwrap()
  let readback = device
    .create_buffer(
      @WebGPUWgpuFfi.BufferDescriptor::new(
        usage=@WebGPUWgpuFfi.BufferUsage::map_read() |
          @WebGPUWgpuFfi.BufferUsage::copy_dst(),
        size=(w * h * 4).to_uint64(),
      ),
    )
    .unwrap()
  let encoder = device.create_command_encoder().unwrap()
  let pass = encoder
    .begin_render_pass(
      @WebGPUWgpuFfi.RenderPassDescriptor::new(color_attachments=[
        @WebGPUWgpuFfi.RenderPassColorAttachment::new(
          view=Some(view),
          load_op=@WebGPUWgpuFfi.LoadOp::Clear,
          store_op=@WebGPUWgpuFfi.StoreOp::Store,
          clear_value=@WebGPUWgpuFfi.Color::new(r=0.0, g=0.0, b=1.0, a=1.0),
        ),
      ]),
    )
    .unwrap()
  pass.set_pipeline(pipeline)
  pass.draw(3, 1, 0, 0)
  pass.end()
  pass.release()
  encoder.copy_texture_to_buffer(
    @WebGPUWgpuFfi.TexelCopyTextureInfo::new(texture~),
    @WebGPUWgpuFfi.TexelCopyBufferInfo::new(
      buffer=readback,
      layout=@WebGPUWgpuFfi.TexelCopyBufferLayout::new(
        bytes_per_row=w * 4,
        rows_per_image=h,
      ),
    ),
    @WebGPUWgpuFfi.Extent3D::new(width=w, height=h),
  )
  queue.submit([encoder.finish().unwrap()])
  let pixels = match
    readback.map_read_sync(device, size=(w * h * 4).to_uint64()) {
    Ok(b) => b
    Err(e) => abort(e)
  }
  let at = fn(x : UInt32, y : UInt32) {
    u32_at(pixels, ((y * w + x) * 4).reinterpret_as_int())
  }
  // RGBA8 little-endian: 0xAABBGGRR.
  assert_eq(at(32, 32), 0xFF0000FFU)
  assert_eq(at(0, 0), 0xFFFF0000U)
  device.release()
  instance.release()
}

///|
test "error scopes report validation errors with a message" {
  let uncaptured : Ref[Array[(@WebGPUWgpuFfi.ErrorType, String)]] = { val: [], }
  let (instance, device, _) = gpu(
    descriptor=@WebGPUWgpuFfi.DeviceDescriptor::new(
      uncaptured_error_callback_info=Some(fn(_, kind, message) {
        uncaptured.val.push((kind, message))
      }),
    ),
  )
  let pop = fn() {
    let cell : Ref[
      (@WebGPUWgpuFfi.PopErrorScopeStatus, @WebGPUWgpuFfi.ErrorType, String)?,
    ] = { val: None, }
    let _ = device.pop_error_scope(fn(status, kind, message) {
      cell.val = Some((status, kind, message))
    })
    for i = 0; cell.val is None && i < 10000; i = i + 1 {
      instance.process_events()
    }
    cell.val.unwrap()
  }

  // MAP_READ may only be combined with COPY_DST.
  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Validation)
  let bad = device.create_buffer(
    @WebGPUWgpuFfi.BufferDescriptor::new(
      usage=@WebGPUWgpuFfi.BufferUsage::map_read() |
        @WebGPUWgpuFfi.BufferUsage::storage(),
      size=16,
    ),
  )
  let (status, kind, message) = pop()
  assert_eq(status, @WebGPUWgpuFfi.PopErrorScopeStatus::Success)
  assert_eq(kind, @WebGPUWgpuFfi.ErrorType::Validation)
  assert_true(message.length() > 0)
  bad.unwrap().release()

  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Validation)
  let broken = device.create_shader_module_wgsl("fn main( {")
  let (status, kind, message) = pop()
  assert_eq(status, @WebGPUWgpuFfi.PopErrorScopeStatus::Success)
  assert_eq(kind, @WebGPUWgpuFfi.ErrorType::Validation)
  assert_true(message.length() > 0)
  broken.unwrap().release()

  // Nothing went wrong inside this scope.
  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Validation)
  let (_, kind, _) = pop()
  assert_eq(kind, @WebGPUWgpuFfi.ErrorType::NoError)

  // Internal is a real filter: push does not abort, an empty pop is NoError,
  // and a validation failure inside it still reports as Validation.
  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Internal)
  let (status, kind, _) = pop()
  assert_eq(status, @WebGPUWgpuFfi.PopErrorScopeStatus::Success)
  assert_eq(kind, @WebGPUWgpuFfi.ErrorType::NoError)
  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Internal)
  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Validation)
  let nested = device.create_buffer(
    @WebGPUWgpuFfi.BufferDescriptor::new(
      usage=@WebGPUWgpuFfi.BufferUsage::map_read() |
        @WebGPUWgpuFfi.BufferUsage::storage(),
      size=16,
    ),
  )
  let (status, kind, _) = pop()
  assert_eq(status, @WebGPUWgpuFfi.PopErrorScopeStatus::Success)
  assert_eq(kind, @WebGPUWgpuFfi.ErrorType::Validation)
  let (_, kind, _) = pop()
  assert_eq(kind, @WebGPUWgpuFfi.ErrorType::NoError)
  nested.unwrap().release()

  // Outside any scope the error reaches the device's uncaptured-error callback.
  let stray = device.create_buffer(
    @WebGPUWgpuFfi.BufferDescriptor::new(
      usage=@WebGPUWgpuFfi.BufferUsage::map_read() |
        @WebGPUWgpuFfi.BufferUsage::storage(),
      size=16,
    ),
  )
  instance.process_events()
  assert_eq(uncaptured.val.length(), 1)
  assert_eq(uncaptured.val[0].0, @WebGPUWgpuFfi.ErrorType::Validation)
  stray.unwrap().release()
  device.release()
  instance.release()
}

///|
test "shader compilation errors carry the WGSL diagnostic" {
  let (instance, device, _) = gpu()
  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Validation)
  let module_ = device
    .create_shader_module_wgsl(
      (
        #|@compute @workgroup_size(1)
        #|fn main() {
        #|  let x : u32 = undefined_symbol;
        #|}
      ),
    )
    .unwrap()
  let cell : Ref[(@WebGPUWgpuFfi.ErrorType, String)?] = { val: None, }
  let _ = device.pop_error_scope(fn(_, kind, message) {
    cell.val = Some((kind, message))
  })
  for i = 0; cell.val is None && i < 10000; i = i + 1 {
    instance.process_events()
  }
  let (kind, message) = cell.val.unwrap()
  assert_eq(kind, @WebGPUWgpuFfi.ErrorType::Validation)
  assert_true(message.contains("undefined_symbol"))
  module_.release()
  device.release()
  instance.release()
}

///|
test "compilation info locates the WGSL error" {
  let (instance, device, _) = gpu()
  device.push_error_scope(@WebGPUWgpuFfi.ErrorFilter::Validation)
  let module_ = device
    .create_shader_module_wgsl(
      (
        #|@compute @workgroup_size(1)
        #|fn main() {
        #|  let x : u32 = undefined_symbol;
        #|}
      ),
    )
    .unwrap()
  let info : Ref[
    (
      @WebGPUWgpuFfi.CompilationInfoRequestStatus,
      @WebGPUWgpuFfi.CompilationInfo?,
    )?,
  ] = { val: None, }
  let _ = module_.get_compilation_info(fn(status, i) {
    info.val = Some((status, i))
  })
  let popped : Ref[Bool] = { val: false, }
  let _ = device.pop_error_scope(fn(_, _, _) { popped.val = true })
  for i = 0; (info.val is None || !popped.val) && i < 10000; i = i + 1 {
    instance.process_events()
  }
  let (status, compiled) = info.val.unwrap()
  assert_eq(status, @WebGPUWgpuFfi.CompilationInfoRequestStatus::Success)
  let messages = compiled.unwrap().messages
  assert_true(messages.length() > 0)
  let m = messages[0]
  assert_eq(m.type_, @WebGPUWgpuFfi.CompilationMessageType::Error)
  assert_true(m.message.contains("undefined_symbol"))
  assert_eq(m.line_num, 3UL)
  assert_true(m.line_pos > 0UL)
  assert_true(m.length > 0UL)
  module_.release()
  device.release()
  instance.release()
}

///|
test "async render pipeline creation calls back with the pipeline" {
  let (instance, device, _) = gpu()
  let module_ = device
    .create_shader_module_wgsl(
      (
        #|@vertex fn vs(@builtin(vertex_index) i : u32) -> @builtin(position) vec4<f32> {
        #|  return vec4(f32(i), 0.0, 0.0, 1.0);
        #|}
        #|@fragment fn fs() -> @location(0) vec4<f32> {
        #|  return vec4(1.0);
        #|}
      ),
    )
    .unwrap()
  let result : Ref[
    (
      @WebGPUWgpuFfi.CreatePipelineAsyncStatus,
      @WebGPUWgpuFfi.RenderPipeline?,
      String,
    )?,
  ] = { val: None, }
  let _ = device.create_render_pipeline_async(
    @WebGPUWgpuFfi.RenderPipelineDescriptor::new(
      vertex=@WebGPUWgpuFfi.VertexState::new(module_~, entry_point=Some("vs")),
      fragment=Some(
        @WebGPUWgpuFfi.FragmentState::new(module_~, entry_point=Some("fs"), targets=[
          @WebGPUWgpuFfi.ColorTargetState::new(
            format=@WebGPUWgpuFfi.TextureFormat::RGBA8Unorm,
          ),
        ]),
      ),
    ),
    fn(status, pipeline, message) {
      result.val = Some((status, pipeline, message))
    },
  )
  for i = 0; result.val is None && i < 10000; i = i + 1 {
    instance.process_events()
  }
  let (status, pipeline, _) = result.val.unwrap()
  assert_eq(status, @WebGPUWgpuFfi.CreatePipelineAsyncStatus::Success)
  pipeline.unwrap().release()
  module_.release()
  device.release()
  instance.release()
}
