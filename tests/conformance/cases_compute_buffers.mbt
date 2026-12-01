///|
/// Conformance suites 01–05: device facts/limits, buffer alignment/copies,
/// compute dynamic offsets, layout="auto" reflection, and GPU-driven indirect dispatch.

///|
fn case_01_device_facts(ctx : @gpu.GpuContext) -> Unit raise @gpu.GpuError {
  let facts = ctx.facts()
  check(
    facts.backend != "fake" && facts.backend != "unknown",
    "expected real GPU backend, got \{facts.backend}",
  )
  check(
    facts.limits.max_texture_dimension_2d >= 8192U,
    "max_texture_dimension_2d too small: \{facts.limits.max_texture_dimension_2d}",
  )
  check(
    facts.limits.max_buffer_size >= 268435456UL,
    "max_buffer_size overflowed or too small: \{facts.limits.max_buffer_size}",
  )
  check(
    facts.limits.min_uniform_buffer_offset_alignment >= 32U,
    "min_uniform_buffer_offset_alignment too small: \{facts.limits.min_uniform_buffer_offset_alignment}",
  )
  check_no_uncaptured(ctx.device(), "case_01")
}

///|
async fn case_02_buffers_copies(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let src = device.create_buffer(
    size=32UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
    label="c02-src",
  )
  let dst = device.create_buffer(
    size=32UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_COPY_DST,
    label="c02-dst",
  )
  defer {
    src.destroy()
    dst.destroy()
  }
  let payload = Bytes::makei(16, fn(i) { (0x10 + i).to_byte() })
  src.write(payload, offset=4UL)
  let enc = device.create_command_encoder(label="c02-copy")
  enc.copy_buffer_to_buffer(
    src,
    source_offset=4UL,
    dst,
    destination_offset=4UL,
    size=16UL,
  )
  enc.clear_buffer(dst, offset=16UL, size=4UL)
  submit_checked(device, enc.finish(), "c02")

  // Aligned read of bytes 4..20.
  let aligned = dst.read_async_bytes(offset=4UL, size=16UL)
  check_eq_int(aligned.length(), 16, "c02 aligned length")
  for i = 0; i < 12; i = i + 1 {
    check_eq_int(aligned[i].to_int(), 0x10 + i, "c02 aligned byte \{i}")
  }
  for i = 12; i < 16; i = i + 1 {
    check_eq_int(aligned[i].to_int(), 0, "c02 cleared byte \{i}")
  }

  // Unaligned read (offset=5, size=6) verifies 4-byte staging alignment + slicing.
  let unaligned = dst.read_async_bytes(offset=5UL, size=6UL)
  check_eq_int(unaligned.length(), 6, "c02 unaligned length")
  for i = 0; i < 6; i = i + 1 {
    check_eq_int(unaligned[i].to_int(), 0x11 + i, "c02 unaligned byte \{i}")
  }
  device.submitted_work_done()
  check_no_uncaptured(device, "case_02")
}

///|
async fn case_03_compute_dynamic(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  // Uniform buffer with 256-byte stride for dynamic offsets [0, 256]:
  // slot 0: scale=3, add=10; slot 1: scale=5, add=1.
  let align = device.facts().limits.min_uniform_buffer_offset_alignment
  let stride = if align < 256U { 256U } else { align }
  let ubuf = device.create_buffer(
    size=(stride * 2U).to_uint64(),
    usage=@gpu.BUFFER_USAGE_UNIFORM | @gpu.BUFFER_USAGE_COPY_DST,
    label="c03-uniform",
  )
  ubuf.write(encode_u32s([3U, 10U, 0U, 0U]), offset=0UL)
  ubuf.write(encode_u32s([5U, 1U, 0U, 0U]), offset=stride.to_uint64())

  let in_buf = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_STORAGE | @gpu.BUFFER_USAGE_COPY_DST,
    label="c03-in",
  )
  in_buf.write(encode_u32s([1U, 2U, 3U, 4U]))

  let out_buf = device.create_buffer(
    size=32UL,
    usage=@gpu.BUFFER_USAGE_STORAGE |
      @gpu.BUFFER_USAGE_COPY_SRC |
      @gpu.BUFFER_USAGE_COPY_DST,
    label="c03-out",
  )
  defer {
    ubuf.destroy()
    in_buf.destroy()
    out_buf.destroy()
  }

  let shader = device.create_shader_module(
    (
      #|struct Params { scale: u32, add: u32, out_offset: u32, _pad: u32 }
      #|@group(0) @binding(0) var<uniform> params: Params;
      #|@group(0) @binding(1) var<storage, read> src: array<u32, 4>;
      #|@group(0) @binding(2) var<storage, read_write> dst: array<u32, 8>;
      #|@compute @workgroup_size(4)
      #|fn main(@builtin(global_invocation_id) id: vec3u) {
      #|  let v = src[id.x] * params.scale + params.add;
      #|  dst[id.x + params.out_offset] = v;
      #|}
    ),
    label="c03-shader",
  )
  ubuf.write(encode_u32s([3U, 10U, 0U, 0U]), offset=0UL)
  ubuf.write(encode_u32s([5U, 1U, 4U, 0U]), offset=stride.to_uint64())

  let bgl = device.create_bind_group_layout([
    {
      binding: 0U,
      visibility: @gpu.SHADER_STAGE_COMPUTE,
      layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Uniform),
      has_dynamic_offset: true,
      min_binding_size: Some(16UL),
    },
    {
      binding: 1U,
      visibility: @gpu.SHADER_STAGE_COMPUTE,
      layout: @gpu.BindingLayout::Buffer(
        @gpu.BufferBindingType::ReadOnlyStorage,
      ),
      has_dynamic_offset: false,
      min_binding_size: None,
    },
    {
      binding: 2U,
      visibility: @gpu.SHADER_STAGE_COMPUTE,
      layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Storage),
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
    [
      { binding: 0U, resource: ubuf.as_binding(offset=0UL, size=16UL), },
      { binding: 1U, resource: in_buf.as_binding(), },
      { binding: 2U, resource: out_buf.as_binding(), },
    ],
    label="c03-bg",
  )

  let enc = device.create_command_encoder(label="c03-enc")
  let cp = enc.begin_compute_pass()
  cp.set_pipeline(pipe)
  cp.set_bind_group(0U, bg, dynamic_offsets=[0U])
  cp.dispatch_workgroups(1U)
  cp.set_bind_group(0U, bg, dynamic_offsets=[stride])
  cp.dispatch_workgroups(1U)
  cp.end()
  submit_checked(device, enc.finish(), "c03")

  let out = out_buf.read_async_bytes()
  let expected : Array[UInt32] = [13U, 16U, 19U, 22U, 6U, 11U, 16U, 21U]
  for i = 0; i < 8; i = i + 1 {
    check_eq_u32(u32_le(out, i * 4), expected[i], "c03 out[\{i}]")
  }
  check_no_uncaptured(device, "case_03")
}

///|
async fn case_04_compute_auto_layout(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let buf = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_STORAGE |
      @gpu.BUFFER_USAGE_COPY_SRC |
      @gpu.BUFFER_USAGE_COPY_DST,
    label="c04-buf",
  )
  defer buf.destroy()
  buf.write(encode_u32s([2U, 4U, 6U, 8U]))

  let shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var<storage, read_write> data: array<u32, 4>;
      #|@compute @workgroup_size(4)
      #|fn main(@builtin(global_invocation_id) id: vec3u) {
      #|  data[id.x] = data[id.x] * data[id.x] + 1u;
      #|}
    ),
    label="c04-auto",
  )
  let pipe = device.create_compute_pipeline(shader, entry_point="main")
  let bgl = pipe.get_bind_group_layout(0U)
  let bg = device.create_bind_group(
    bgl,
    [{ binding: 0U, resource: buf.as_binding(), }],
    label="c04-bg",
  )
  let enc = device.create_command_encoder()
  let cp = enc.begin_compute_pass()
  cp.set_pipeline(pipe)
  cp.set_bind_group(0U, bg)
  cp.dispatch_workgroups(1U)
  cp.end()
  submit_checked(device, enc.finish(), "c04")

  let out = buf.read_async_bytes()
  let expected : Array[UInt32] = [5U, 17U, 37U, 65U]
  for i = 0; i < 4; i = i + 1 {
    check_eq_u32(u32_le(out, i * 4), expected[i], "c04 auto[\{i}]")
  }
  check_no_uncaptured(device, "case_04")
}

///|
async fn case_05_compute_indirect(
  device : @gpu.GpuDevice,
) -> Unit raise @gpu.GpuError {
  let has_indirect = supports_indirect_execution(device)
  let indirect_usage = if has_indirect {
    @gpu.BUFFER_USAGE_INDIRECT |
    @gpu.BUFFER_USAGE_STORAGE |
    @gpu.BUFFER_USAGE_COPY_SRC |
    @gpu.BUFFER_USAGE_COPY_DST
  } else {
    @gpu.BUFFER_USAGE_STORAGE |
    @gpu.BUFFER_USAGE_COPY_SRC |
    @gpu.BUFFER_USAGE_COPY_DST
  }
  let indirect_buf = device.create_buffer(
    size=12UL,
    usage=indirect_usage,
    label="c05-indirect",
  )
  let out_buf = device.create_buffer(
    size=48UL,
    usage=@gpu.BUFFER_USAGE_STORAGE |
      @gpu.BUFFER_USAGE_COPY_SRC |
      @gpu.BUFFER_USAGE_COPY_DST,
    label="c05-out",
  )
  defer {
    indirect_buf.destroy()
    out_buf.destroy()
  }

  let writer_shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var<storage, read_write> args: array<u32, 3>;
      #|@compute @workgroup_size(1)
      #|fn write_args() {
      #|  args[0] = 3u;
      #|  args[1] = 1u;
      #|  args[2] = 1u;
      #|}
    ),
  )
  let worker_shader = device.create_shader_module(
    (
      #|@group(0) @binding(0) var<storage, read_write> out: array<u32, 12>;
      #|@compute @workgroup_size(4)
      #|fn work(@builtin(global_invocation_id) id: vec3u) {
      #|  out[id.x] = id.x * 10u + 7u;
      #|}
    ),
  )
  let p_write = device.create_compute_pipeline(
    writer_shader,
    entry_point="write_args",
  )
  let p_work = device.create_compute_pipeline(worker_shader, entry_point="work")
  let bg_write = device.create_bind_group(
    p_write.get_bind_group_layout(0U),
    [{ binding: 0U, resource: indirect_buf.as_binding(), }],
    label="c05-bg-write",
  )
  let bg_work = device.create_bind_group(
    p_work.get_bind_group_layout(0U),
    [{ binding: 0U, resource: out_buf.as_binding(), }],
    label="c05-bg-work",
  )

  let enc = device.create_command_encoder(label="c05-indirect")
  let cp1 = enc.begin_compute_pass()
  cp1.set_pipeline(p_write)
  cp1.set_bind_group(0U, bg_write)
  cp1.dispatch_workgroups(1U)
  cp1.end()
  let cp2 = enc.begin_compute_pass()
  cp2.set_pipeline(p_work)
  cp2.set_bind_group(0U, bg_work)
  if has_indirect {
    cp2.dispatch_workgroups_indirect(indirect_buf, indirect_offset=0UL)
  } else {
    cp2.dispatch_workgroups(3U)
  }
  cp2.end()
  submit_checked(device, enc.finish(), "c05")

  let out = out_buf.read_async_bytes()
  for i = 0; i < 12; i = i + 1 {
    check_eq_u32(
      u32_le(out, i * 4),
      (i * 10 + 7).reinterpret_as_uint(),
      "c05 indirect[\{i}]",
    )
  }
  check_no_uncaptured(device, "case_05")
}
