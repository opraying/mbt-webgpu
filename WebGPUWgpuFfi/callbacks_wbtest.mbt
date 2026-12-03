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
