///|
test "0.6.2 get_current_texture_view handles are purged at present_frame" {
  let host : TestHost = {
    node: 1,
    source: Some(@gpu.Readback),
    size: (4, 4),
    presented: [],
  }
  let rt = WgpuRuntime::new(host)
  defer rt.destroy()
  let exec = rt.executor()
  let ctx = rt.context()
  let dev = ctx.device()
  let canvas = dev.get_canvas_context(1, width=4U, height=4U)
  // A guest (HGP1) region view names the region across frames: never purged.
  @gpu.GpuExecutor::create_region_view(
    exec,
    0x7FFF_0000U,
    canvas.region_handle(),
    None,
  )
  let base_views = exec.views.length()
  let base_formats = exec.view_formats.length()
  let base_regions = exec.view_regions.length()
  for frame = 0; frame < 8; frame = frame + 1 {
    let view = canvas.get_current_texture_view()
    assert_eq(exec.views.length(), base_views + 1)
    assert_eq(exec.frame_view_handles.length(), 1)
    let enc = dev.create_command_encoder(label="frame-view-purge")
    let pass = enc.begin_render_pass([
      Some(
        @gpu.color_attachment(view, clear={ r: 0.0, g: 1.0, b: 0.0, a: 1.0, }),
      ),
    ])
    pass.end()
    ignore(dev.submit([enc.finish()]))
    ctx.present_frame()
    // No handle map growth across frames.
    assert_eq(exec.views.length(), base_views)
    assert_eq(exec.view_formats.length(), base_formats)
    assert_eq(exec.view_regions.length(), base_regions)
    assert_eq(exec.frame_view_handles.length(), 0)
    // Manual release after present stays an idempotent no-op.
    view.release()
    view.release()
    assert_eq(exec.views.length(), base_views)
  }
  assert_true(exec.views.contains(0x7FFF_0000U))
  assert_eq(host.presented.length(), 8)
  let (_, _, _, rgba) = host.presented[7]
  assert_eq(rgba[0:4].to_owned(), b"\x00\xff\x00\xff")
  // Releasing before present is also fine.
  let early = canvas.get_current_texture_view()
  early.release()
  assert_eq(exec.views.length(), base_views)
  ctx.present_frame()
  assert_eq(exec.views.length(), base_views)
  canvas.unconfigure()
}

///|
test "0.6.2 map_read_cancel unregisters the pending map_async callback" {
  let rt = WgpuRuntime::headless()
  defer rt.destroy()
  let dev = rt.context().device()
  let buf = dev.create_buffer_init(
    @gpu.u32_array_to_bytes([1U, 2U, 3U, 4U])[:],
    usage=@gpu.BUFFER_USAGE_STORAGE | @gpu.BUFFER_USAGE_COPY_SRC,
  )
  defer buf.destroy()
  let before = @webgpu.cb_pending_count()
  for _i = 0; _i < 16; _i = _i + 1 {
    let pending = buf.read_async()
    assert_true(@webgpu.cb_pending_count() <= before + 1)
    pending.cancel()
    assert_eq(@webgpu.cb_pending_count(), before)
  }
  // A completed read leaves nothing behind either.
  let pending = buf.read_async()
  let mut got : Bytes? = None
  for _i = 0; _i < 100000 && got is None; _i = _i + 1 {
    match pending.poll() {
      Ready(b) => got = Some(b)
      Failed => fail("async read failed")
      Pending => dev.poll()
    }
  }
  pending.cancel()
  assert_eq(@gpu.bytes_to_u32_array(got.unwrap()[:]), [1U, 2U, 3U, 4U])
  assert_eq(@webgpu.cb_pending_count(), before)
}

///|
test "0.6.2 releasing the executor unregisters its device callbacks" {
  let before = @webgpu.cb_pending_count()
  let rt = WgpuRuntime::headless()
  let exec = rt.executor()
  assert_true(exec.device_tokens.uncaptured_error != 0UL)
  assert_eq(@webgpu.cb_pending_count(), before + 1)
  // Error scopes and compilation info pump to completion without leaking.
  let dev = rt.context().device()
  let shader = dev.create_shader_module(
    "@compute @workgroup_size(1) fn main() {}",
  )
  ignore(shader.compilation_info())
  @gpu.GpuExecutor::begin_error_scope(exec)
  ignore(@gpu.GpuExecutor::end_error_scope(exec))
  assert_eq(@webgpu.cb_pending_count(), before + 1)
  shader.release()
  rt.destroy()
  assert_eq(@webgpu.cb_pending_count(), before)
}
