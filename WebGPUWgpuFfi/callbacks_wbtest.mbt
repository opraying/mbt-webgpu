///|
test "0.6.2 cb_unregister_* helpers drop pending closures" {
  let before = cb_pending_count()
  let mark = cb_token_mark()
  let t1 = cb_register_pop_error_scope(fn(_, _, _) { () })
  let t2 = cb_register_buffer_map(fn(_, _) { () })
  let t3 = cb_register_device_lost(fn(_, _, _) { () })
  let t4 = cb_register_uncaptured_error(fn(_, _, _) { () })
  let t5 = cb_register_queue_work_done(fn(_, _) { () })
  let t6 = cb_register_compilation_info(fn(_, _) { () })
  let until = cb_token_mark()
  assert_eq(until - mark, 6UL)
  assert_eq(cb_pending_count(), before + 6)

  // Device tokens are recovered from the bracketed range, not a global.
  let tokens = DeviceCallbackTokens::from_range(mark, until)
  assert_eq(tokens, { device_lost: t3, uncaptured_error: t4, })
  tokens.unregister()
  assert_eq(cb_pending_count(), before + 4)
  // Idempotent.
  tokens.unregister()
  cb_unregister_device_lost(t3)
  assert_eq(cb_pending_count(), before + 4)

  cb_unregister_pop_error_scope(t1)
  cb_unregister_buffer_map(t2)
  cb_unregister_queue_work_done(t5)
  cb_unregister_compilation_info(t6)
  assert_eq(cb_pending_count(), before)
}

///|
test "0.6.2 cb_unregister_tokens clears a timed-out call's whole range" {
  let before = cb_pending_count()
  let mark = cb_token_mark()
  let _ = cb_register_request_adapter(fn(_, _, _) { () })
  let _ = cb_register_request_device(fn(_, _, _) { () })
  let _ = cb_register_device_lost(fn(_, _, _) { () })
  let _ = cb_register_uncaptured_error(fn(_, _, _) { () })
  let _ = cb_register_create_compute_pipeline_async(fn(_, _, _) { () })
  let _ = cb_register_create_render_pipeline_async(fn(_, _, _) { () })
  let until = cb_token_mark()
  assert_eq(cb_pending_count(), before + 6)
  // Tokens outside the range stay registered.
  let keep = cb_register_buffer_map(fn(_, _) { () })
  cb_unregister_tokens(mark, until)
  assert_eq(cb_pending_count(), before + 1)
  cb_unregister_tokens(mark, until)
  assert_eq(cb_pending_count(), before + 1)
  cb_unregister_buffer_map(keep)
  assert_eq(cb_pending_count(), before)
  // An empty range is a no-op.
  cb_unregister_tokens(until, until)
  assert_eq(DeviceCallbackTokens::from_range(until, until), {
    device_lost: 0UL,
    uncaptured_error: 0UL,
  })
}

///|
test "0.6.2 Wire::put_str encodes UTF-8 in place with a u32 length prefix" {
  for
    s in [
      "", "label", "h\u{e9}llo", "\u{65e5}\u{672c}", "\u{1F600}x", "webgpu guest",
    ] {
    let w = Wire::new()
    w.put_u8(b'\x07')
    w.put_str(s)
    let encoded = @utf8.encode(s)
    let expected = Wire::new()
    expected.put_u8(b'\x07')
    expected.put_len(encoded.length())
    for b in encoded {
      expected.buf.push(b)
    }
    assert_eq(w.to_bytes(), expected.to_bytes())
    // Round-trips through the reader.
    let r = Reader::new(w.to_bytes())
    assert_eq(r.get_u8(), b'\x07')
    assert_eq(r.get_str(), s)
  }
}

///|
fn wbtest_gpu() -> (Instance, Device, Queue) {
  let instance = create_instance().unwrap()
  let adapter = match instance.request_adapter_sync() {
    Ok(a) => a
    Err(e) => abort(e)
  }
  let device = match adapter.request_device_sync(instance) {
    Ok(d) => d
    Err(e) => abort(e)
  }
  adapter.release()
  (instance, device, device.get_queue().unwrap())
}

///|
fn wbtest_pop_error_scope(
  instance : Instance,
  device : Device,
) -> (PopErrorScopeStatus, ErrorType, String) {
  let cell : Ref[(PopErrorScopeStatus, ErrorType, String)?] = { val: None, }
  let _ = device.pop_error_scope(fn(status, kind, message) {
    cell.val = Some((status, kind, message))
  })
  for i = 0; cell.val is None && i < 10000; i = i + 1 {
    instance.process_events()
  }
  cell.val.unwrap()
}

///|
test "fast_ffi bounds guards reject OOB count, negative offsets, and empty out arrays" {
  let (instance, device, queue) = wbtest_gpu()
  device.push_error_scope(ErrorFilter::Validation)

  // 1. hw_fast_queue_write_buffer_slice: sentinel stays intact across all OOB calls
  let buf = device
    .create_buffer(
      BufferDescriptor::new(
        usage=BufferUsage::copy_dst() | BufferUsage::copy_src(),
        size=16UL,
      ),
    )
    .unwrap()
  let readback = device
    .create_buffer(
      BufferDescriptor::new(
        usage=BufferUsage::map_read() | BufferUsage::copy_dst(),
        size=16UL,
      ),
    )
    .unwrap()
  let sentinel : Bytes = b"\x11\x22\x33\x44"
  let poison : Bytes = b"\xAA\xBB\xCC\xDD"
  hw_fast_queue_write_buffer_slice(queue, buf, 0UL, sentinel, 0, 4)
  // Out-of-bounds / negative offset & length calls must early-return without writing or OOB read
  hw_fast_queue_write_buffer_slice(queue, buf, 0UL, poison, -1, 4)
  hw_fast_queue_write_buffer_slice(queue, buf, 0UL, poison, 0, 0)
  hw_fast_queue_write_buffer_slice(queue, buf, 0UL, poison, 0, -4)
  hw_fast_queue_write_buffer_slice(queue, buf, 0UL, poison, 5, 1)
  hw_fast_queue_write_buffer_slice(queue, buf, 0UL, poison, 2, 4)
  hw_fast_queue_write_buffer_slice(queue, buf, 0UL, poison, 1, 0x7FFF_FFFF)

  // 2. hw_fast_queue_submit_n: OOB count, negative count, empty array, zero handle, and valid submit
  let empty_cmds : FixedArray[UInt64] = []
  hw_fast_queue_submit_n(queue, 0, empty_cmds)
  hw_fast_queue_submit_n(queue, -1, empty_cmds)
  hw_fast_queue_submit_n(queue, 3, empty_cmds)
  let enc1 = device.create_command_encoder_unlabeled().unwrap()
  enc1.copy_buffer_to_buffer(buf, 0UL, readback, 0UL, 16UL)
  let cmd1 = enc1.finish_unlabeled().unwrap()
  enc1.release()
  let enc2 = device.create_command_encoder_unlabeled().unwrap()
  let cmd2 = enc2.finish_unlabeled().unwrap()
  enc2.release()
  // count > cmds.length() must safely early-return without OOB read
  hw_fast_queue_submit_n(queue, 4, [cmd1.to_raw()])
  // Null handle element must safely early-return without panicking wgpu-core
  hw_fast_queue_submit_n(queue, 1, [0UL])
  // Valid multi-command submission
  hw_fast_queue_submit_n(queue, 2, [cmd1.to_raw(), cmd2.to_raw()])
  cmd1.release()
  cmd2.release()

  // Exercise heap-allocated `count > 16` branch in `hw_fast_queue_submit_n`:
  // OOB count, null-element cleanup (`free(cmds)`), and 18 valid command buffers.
  let many_cmds : Array[CommandBuffer] = []
  let many_raw = FixedArray::make(18, 0UL)
  for i = 0; i < 18; i = i + 1 {
    let e = device.create_command_encoder_unlabeled().unwrap()
    let c = e.finish_unlabeled().unwrap()
    e.release()
    many_cmds.push(c)
    many_raw[i] = c.to_raw()
  }
  hw_fast_queue_submit_n(queue, 18, [many_raw[0]])
  let bad_many = FixedArray::make(18, many_raw[0])
  bad_many[17] = 0UL
  hw_fast_queue_submit_n(queue, 18, bad_many)
  hw_fast_queue_submit_n(queue, 18, many_raw)
  for c in many_cmds {
    c.release()
  }

  // Map readback buffer and verify sentinel survived + empty out_ok does not OOB-write
  let map_cell : Ref[(MapAsyncStatus, String)?] = { val: None, }
  let _ = readback.map_async(MapMode::read(), 0UL, 16UL, fn(status, msg) {
    map_cell.val = Some((status, msg))
  })
  for i = 0; map_cell.val is None && i < 10000; i = i + 1 {
    let _ = device.poll_fast(true)
  }
  assert_true(map_cell.val is Some((MapAsyncStatus::Success, _)))
  let empty_ok : FixedArray[Int32] = []
  let copied_empty_ok = hw_fast_buffer_copy_mapped_rows(
    readback, 0UL, 16UL, 0UL, 4U, 4U, 1U, empty_ok,
  )
  assert_eq(copied_empty_ok, sentinel)
  // `glue.gen.c` `holt_wgpu_buffer_copy_mapped_range` must also guard empty `ok` and oversized `size`
  let copied_glue_empty_ok = hw_buffer_copy_mapped_range(
    readback, 0UL, 4UL, empty_ok,
  )
  assert_eq(copied_glue_empty_ok, sentinel)
  let copied_glue_oversize = hw_buffer_copy_mapped_range(
    readback, 0UL, 0x8000_0000UL, empty_ok,
  )
  assert_eq(copied_glue_oversize.length(), 0)
  let copied = readback.copy_mapped_slice(
    map_offset=0UL,
    map_size=16UL,
    slice_offset=0UL,
    slice_len=4UL,
  )
  assert_eq(copied, Some(sentinel))
  readback.unmap()

  // 3. hw_fast_rpass_set_bind_group_n & hw_fast_cpass_set_bind_group_n: count > offsets.length()
  let tex = device
    .create_texture(
      TextureDescriptor::new(
        usage=TextureUsage::render_attachment() | TextureUsage::copy_dst(),
        size=Extent3D::new(width=4U, height=4U),
        format=TextureFormat::RGBA8Unorm,
      ),
    )
    .unwrap()
  let view = tex.create_view().unwrap()
  let empty_offs : FixedArray[UInt32] = []
  let one_off : FixedArray[UInt32] = [0U]

  let r_enc = device.create_command_encoder_unlabeled().unwrap()
  let rpass = r_enc
    .begin_render_pass_1color(
      view,
      None,
      LoadOp::Clear,
      StoreOp::Store,
      0.0,
      0.0,
      0.0,
      1.0,
    )
    .unwrap()
  hw_fast_rpass_set_bind_group_n(rpass, 0U, 0UL, 0, empty_offs)
  hw_fast_rpass_set_bind_group_n(rpass, 0U, 0UL, -1, empty_offs)
  hw_fast_rpass_set_bind_group_n(rpass, 0U, 0UL, 1, empty_offs)
  hw_fast_rpass_set_bind_group_n(rpass, 0U, 0UL, 4, one_off)
  rpass.end()
  rpass.release()
  let rcmd = r_enc.finish_unlabeled().unwrap()
  r_enc.release()

  let c_enc = device.create_command_encoder_unlabeled().unwrap()
  let cpass = c_enc.begin_compute_pass_unlabeled().unwrap()
  hw_fast_cpass_set_bind_group_n(cpass, 0U, 0UL, 0, empty_offs)
  hw_fast_cpass_set_bind_group_n(cpass, 0U, 0UL, -1, empty_offs)
  hw_fast_cpass_set_bind_group_n(cpass, 0U, 0UL, 1, empty_offs)
  hw_fast_cpass_set_bind_group_n(cpass, 0U, 0UL, 4, one_off)
  cpass.end()
  cpass.release()
  let ccmd = c_enc.finish_unlabeled().unwrap()
  c_enc.release()
  queue.submit_slice([rcmd, ccmd][:])
  rcmd.release()
  ccmd.release()

  // 4. hw_fast_queue_write_texture_slice: negative offsets/lengths and OOB slice bounds
  let aspect_all = TextureAspect::All.to_uint()
  hw_fast_queue_write_texture_slice(
    queue, tex, 0U, 0U, 0U, 0U, aspect_all, poison, -1, 4, 16U, 4U, 1U, 1U, 1U,
  )
  hw_fast_queue_write_texture_slice(
    queue, tex, 0U, 0U, 0U, 0U, aspect_all, poison, 0, -1, 16U, 4U, 1U, 1U, 1U,
  )
  hw_fast_queue_write_texture_slice(
    queue, tex, 0U, 0U, 0U, 0U, aspect_all, poison, 16, 4, 16U, 4U, 1U, 1U, 1U,
  )
  hw_fast_queue_write_texture_slice(
    queue, tex, 0U, 0U, 0U, 0U, aspect_all, poison, 2, 4, 16U, 4U, 1U, 1U, 1U,
  )

  let (pop_status, err_kind, err_msg) = wbtest_pop_error_scope(instance, device)
  assert_eq(pop_status, PopErrorScopeStatus::Success)
  assert_eq(err_kind, ErrorType::NoError)
  assert_eq(err_msg, "")

  view.release()
  tex.release()
  readback.release()
  buf.release()
  queue.release()
  device.release()
  instance.release()
}
