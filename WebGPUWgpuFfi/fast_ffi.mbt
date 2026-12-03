///|
/// - **Overlay**: c-procedural
/// Zero-allocation hot-path C FFI wrappers bypassing descriptor wire packing
/// for per-frame buffer uploads, bind groups, pass encoding, queue submission,
/// and swapchain texture acquisition.

///|
#borrow(data)
extern "C" fn hw_fast_queue_write_buffer_slice(
  queue : Queue,
  buffer : Buffer,
  buffer_offset : UInt64,
  data : Bytes,
  data_offset : Int32,
  byte_len : Int32,
) -> Unit = "mbt_wgpu_fast_queue_write_buffer_slice"

///|
extern "C" fn hw_fast_queue_submit_one(
  queue : Queue,
  cmd : CommandBuffer,
) -> Unit = "mbt_wgpu_fast_queue_submit_one"

///|
#borrow(cmds)
extern "C" fn hw_fast_queue_submit_n(
  queue : Queue,
  count : Int32,
  cmds : FixedArray[UInt64],
) -> Unit = "mbt_wgpu_fast_queue_submit_n"

///|
extern "C" fn hw_fast_create_command_encoder_unlabeled(
  device : Device,
) -> UInt64 = "mbt_wgpu_fast_create_command_encoder_unlabeled"

///|
extern "C" fn hw_fast_command_encoder_finish(
  encoder : CommandEncoder,
) -> UInt64 = "mbt_wgpu_fast_command_encoder_finish"

///|
extern "C" fn hw_fast_begin_compute_pass_unlabeled(
  encoder : CommandEncoder,
) -> UInt64 = "mbt_wgpu_fast_begin_compute_pass_unlabeled"

///|
extern "C" fn hw_fast_begin_render_pass_1color(
  encoder : CommandEncoder,
  view_raw : UInt64,
  resolve_raw : UInt64,
  load_op : UInt32,
  store_op : UInt32,
  clear_r : Double,
  clear_g : Double,
  clear_b : Double,
  clear_a : Double,
) -> UInt64 = "mbt_wgpu_fast_begin_render_pass_1color"

///|
extern "C" fn hw_fast_rpass_set_bind_group_0(
  pass : RenderPassEncoder,
  group_index : UInt32,
  group_raw : UInt64,
) -> Unit = "mbt_wgpu_fast_rpass_set_bind_group_0"

///|
#borrow(offsets)
extern "C" fn hw_fast_rpass_set_bind_group_n(
  pass : RenderPassEncoder,
  group_index : UInt32,
  group_raw : UInt64,
  count : Int32,
  offsets : FixedArray[UInt32],
) -> Unit = "mbt_wgpu_fast_rpass_set_bind_group_n"

///|
extern "C" fn hw_fast_cpass_set_bind_group_0(
  pass : ComputePassEncoder,
  group_index : UInt32,
  group_raw : UInt64,
) -> Unit = "mbt_wgpu_fast_cpass_set_bind_group_0"

///|
#borrow(offsets)
extern "C" fn hw_fast_cpass_set_bind_group_n(
  pass : ComputePassEncoder,
  group_index : UInt32,
  group_raw : UInt64,
  count : Int32,
  offsets : FixedArray[UInt32],
) -> Unit = "mbt_wgpu_fast_cpass_set_bind_group_n"

///|
#borrow(out_status)
extern "C" fn hw_fast_surface_get_current_texture(
  surface : Surface,
  out_status : FixedArray[UInt32],
) -> UInt64 = "mbt_wgpu_fast_surface_get_current_texture"

///|
extern "C" fn hw_fast_device_poll(device : Device, wait : Int32) -> Int32 = "mbt_wgpu_fast_device_poll"

///|
#borrow(data)
extern "C" fn hw_fast_queue_write_texture_slice(
  queue : Queue,
  texture : Texture,
  mip_level : UInt32,
  origin_x : UInt32,
  origin_y : UInt32,
  origin_z : UInt32,
  aspect : UInt32,
  data : Bytes,
  data_offset : Int32,
  byte_len : Int32,
  bytes_per_row : UInt32,
  rows_per_image : UInt32,
  width : UInt32,
  height : UInt32,
  depth_or_array_layers : UInt32,
) -> Unit = "mbt_wgpu_fast_queue_write_texture_slice"

///|
#borrow(out_ok)
extern "C" fn hw_fast_buffer_copy_mapped_rows(
  buffer : Buffer,
  map_offset : UInt64,
  map_size : UInt64,
  slice_offset : UInt64,
  src_pitch : UInt32,
  dst_row_len : UInt32,
  rows : UInt32,
  out_ok : FixedArray[Int32],
) -> Bytes = "mbt_wgpu_fast_buffer_copy_mapped_rows"

///|
extern "C" fn hw_fast_rpass_set_blend_constant(
  pass : RenderPassEncoder,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit = "mbt_wgpu_fast_rpass_set_blend_constant"

///|
/// Zero-copy `wgpuQueueWriteBuffer` directly from any `BytesView` slice
/// (including non-zero offsets) without allocating or copying backing bytes.
pub fn Queue::write_buffer_view(
  self : Queue,
  buffer : Buffer,
  buffer_offset : UInt64,
  data : BytesView,
) -> Unit {
  let len = data.length()
  if len <= 0 {
    return
  }
  hw_fast_queue_write_buffer_slice(
    self,
    buffer,
    buffer_offset,
    data.data(),
    data.start_offset(),
    len,
  )
}

///|
/// Zero-allocation `wgpuQueueSubmit` for the common single-command-buffer case.
pub fn Queue::submit_one(self : Queue, command : CommandBuffer) -> Unit {
  hw_fast_queue_submit_one(self, command)
}

///|
/// Low-overhead `wgpuQueueSubmit` over an `ArrayView[CommandBuffer]` without
/// wire serialization.
pub fn Queue::submit_slice(
  self : Queue,
  commands : ArrayView[CommandBuffer],
) -> Unit {
  let n = commands.length()
  if n == 1 {
    hw_fast_queue_submit_one(self, commands[0])
    return
  }
  let raw = FixedArray::make(n, 0UL)
  for i = 0; i < n; i = i + 1 {
    raw[i] = commands[i].to_raw()
  }
  hw_fast_queue_submit_n(self, n, raw)
}

///|
/// Zero-allocation `wgpuDeviceCreateCommandEncoder(device, NULL)`.
pub fn Device::create_command_encoder_unlabeled(
  self : Device,
) -> CommandEncoder? {
  CommandEncoder::from_raw(hw_fast_create_command_encoder_unlabeled(self))
}

///|
/// Zero-allocation `wgpuCommandEncoderFinish(encoder, NULL)`.
pub fn CommandEncoder::finish_unlabeled(
  self : CommandEncoder,
) -> CommandBuffer? {
  CommandBuffer::from_raw(hw_fast_command_encoder_finish(self))
}

///|
/// Zero-allocation `wgpuCommandEncoderBeginComputePass(encoder, NULL)`.
pub fn CommandEncoder::begin_compute_pass_unlabeled(
  self : CommandEncoder,
) -> ComputePassEncoder? {
  ComputePassEncoder::from_raw(hw_fast_begin_compute_pass_unlabeled(self))
}

///|
/// Zero-allocation `wgpuCommandEncoderBeginRenderPass` for the common
/// single-color-attachment pass without depth-stencil or query writes.
pub fn CommandEncoder::begin_render_pass_1color(
  self : CommandEncoder,
  view : TextureView,
  resolve_target : TextureView?,
  load_op : LoadOp,
  store_op : StoreOp,
  clear_r : Double,
  clear_g : Double,
  clear_b : Double,
  clear_a : Double,
) -> RenderPassEncoder? {
  let resolve_raw = match resolve_target {
    Some(rv) => rv.to_raw()
    None => 0UL
  }
  RenderPassEncoder::from_raw(
    hw_fast_begin_render_pass_1color(
      self,
      view.to_raw(),
      resolve_raw,
      load_op.to_uint(),
      store_op.to_uint(),
      clear_r,
      clear_g,
      clear_b,
      clear_a,
    ),
  )
}

///|
/// Zero-allocation `wgpuRenderPassEncoderSetBindGroup` fast path for empty
/// or sliced dynamic offsets.
pub fn RenderPassEncoder::set_bind_group_slice(
  self : RenderPassEncoder,
  group_index : UInt32,
  group : BindGroup?,
  dynamic_offsets : ArrayView[UInt32],
) -> Unit {
  let group_raw = match group {
    Some(g) => g.to_raw()
    None => 0UL
  }
  let n = dynamic_offsets.length()
  if n == 0 {
    hw_fast_rpass_set_bind_group_0(self, group_index, group_raw)
  } else {
    let offs = FixedArray::make(n, 0U)
    for i = 0; i < n; i = i + 1 {
      offs[i] = dynamic_offsets[i]
    }
    hw_fast_rpass_set_bind_group_n(self, group_index, group_raw, n, offs)
  }
}

///|
/// Zero-allocation `wgpuComputePassEncoderSetBindGroup` fast path for empty
/// or sliced dynamic offsets.
pub fn ComputePassEncoder::set_bind_group_slice(
  self : ComputePassEncoder,
  group_index : UInt32,
  group : BindGroup?,
  dynamic_offsets : ArrayView[UInt32],
) -> Unit {
  let group_raw = match group {
    Some(g) => g.to_raw()
    None => 0UL
  }
  let n = dynamic_offsets.length()
  if n == 0 {
    hw_fast_cpass_set_bind_group_0(self, group_index, group_raw)
  } else {
    let offs = FixedArray::make(n, 0U)
    for i = 0; i < n; i = i + 1 {
      offs[i] = dynamic_offsets[i]
    }
    hw_fast_cpass_set_bind_group_n(self, group_index, group_raw, n, offs)
  }
}

///|
/// Zero-wire-allocation `wgpuSurfaceGetCurrentTexture`.
pub fn Surface::get_current_texture_fast(self : Surface) -> SurfaceTexture {
  let out_status = FixedArray::make(1, 0U)
  let raw_tex = hw_fast_surface_get_current_texture(self, out_status)
  {
    texture: Texture::from_raw(raw_tex),
    status: SurfaceGetCurrentTextureStatus::from_uint(out_status[0]),
  }
}

///|
/// Zero-wire-allocation `wgpuDevicePoll(device, wait, NULL)` plus callback drain.
pub fn Device::poll_fast(self : Device, wait : Bool) -> Bool {
  let ready = hw_fast_device_poll(self, if wait { 1 } else { 0 }) != 0
  drain_callbacks() |> ignore
  ready
}

///|
/// Zero-copy `wgpuQueueWriteTexture` directly from any `BytesView` slice
/// (including non-zero offsets and tight non-256-aligned `bytes_per_row`)
/// without intermediate row-padding copies or wire serialization.
pub fn Queue::write_texture_view(
  self : Queue,
  texture : Texture,
  mip_level : UInt32,
  origin_x : UInt32,
  origin_y : UInt32,
  origin_z : UInt32,
  aspect : TextureAspect,
  data : BytesView,
  bytes_per_row : UInt32,
  rows_per_image : UInt32,
  width : UInt32,
  height : UInt32,
  depth_or_array_layers : UInt32,
) -> Unit {
  hw_fast_queue_write_texture_slice(
    self,
    texture,
    mip_level,
    origin_x,
    origin_y,
    origin_z,
    aspect.to_uint(),
    data.data(),
    data.start_offset(),
    data.length(),
    bytes_per_row,
    rows_per_image,
    width,
    height,
    depth_or_array_layers,
  )
}

///|
/// Single-pass strided readback from a mapped buffer range into a tightly
/// packed `Bytes` allocated with `moonbit_make_bytes_raw` (no zero-fill or
/// intermediate padded buffer).
pub fn Buffer::copy_mapped_rows(
  self : Buffer,
  map_offset~ : UInt64 = 0UL,
  map_size~ : UInt64,
  slice_offset~ : UInt64 = 0UL,
  src_pitch~ : UInt32,
  dst_row_len~ : UInt32,
  rows~ : UInt32,
) -> Bytes? {
  let ok = FixedArray::make(1, 0)
  let bytes = hw_fast_buffer_copy_mapped_rows(
    self, map_offset, map_size, slice_offset, src_pitch, dst_row_len, rows, ok,
  )
  if ok[0] != 0 {
    Some(bytes)
  } else {
    None
  }
}

///|
/// Single-pass sub-slice readback from a mapped buffer range without copying
/// aligned padding bytes.
pub fn Buffer::copy_mapped_slice(
  self : Buffer,
  map_offset~ : UInt64 = 0UL,
  map_size~ : UInt64,
  slice_offset~ : UInt64,
  slice_len~ : UInt64,
) -> Bytes? {
  if slice_len > 0x7FFF_FFFFUL {
    return None
  }
  let len = slice_len.to_uint()
  self.copy_mapped_rows(
    map_offset~,
    map_size~,
    slice_offset~,
    src_pitch=len,
    dst_row_len=len,
    rows=1U,
  )
}

///|
/// Zero-allocation `wgpuRenderPassEncoderSetBlendConstant` passing channels in
/// registers without wire serialization.
pub fn RenderPassEncoder::set_blend_constant_fast(
  self : RenderPassEncoder,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Unit {
  hw_fast_rpass_set_blend_constant(self, r, g, b, a)
}
