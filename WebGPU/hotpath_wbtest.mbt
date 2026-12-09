///|
fn hot_stream_words(n : Int32) -> Array[Double] {
  let words : Array[Double] = []
  for i = 0; i < n; i = i + 1 {
    if i % 2 == 0 {
      words.push(op(OP_SET_STENCIL_REFERENCE))
      words.push((i % 255).to_double())
    } else {
      words.push(op(OP_SET_VIEWPORT))
      for v in [0.0, 0.0, 64.0, 64.0, 0.0, 1.0] {
        words.push(v)
      }
    }
  }
  words
}

///|
fn hot_frame_batch(ops : Int32) -> FrameBatch {
  let list : Array[FrameOp] = []
  for i = 0; i < ops; i = i + 1 {
    list.push(
      WriteBuffer(
        buf_id=(i % 7).reinterpret_as_uint(),
        offset=(i * 256).to_uint64(),
        payload=Bytes::make(256, (i % 251).to_byte()),
      ),
    )
    list.push(
      BeginComputePass(
        encoder_id=i.reinterpret_as_uint(),
        pass_id=i.reinterpret_as_uint(),
        label="pass-\{i}-\u{e9}\u{4e2d}",
      ),
    )
  }
  { version: HGP1_VERSION, ops: list, }
}

///|
test "hot path: buffer usage errors keep their exact text (lazy messages)" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  // UNIFORM only: no COPY_DST / COPY_SRC / VERTEX.
  let buffer = handle_of(
    state, gpu, "createBuffer", "{\"size\":16,\"usage\":64}",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "writeBuffer",
      "{\"handle\":\{buffer},\"offset\":0}",
      bytes=b"\x00\x00\x00\x00",
    ),
    "gpu.writeBuffer: GPU buffer \{buffer} was not created with COPY_DST",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "readBuffer",
      "{\"handle\":\{buffer},\"offset\":0,\"size\":4}",
    ),
    "gpu.readBuffer: GPU buffer \{buffer} was not created with COPY_SRC",
  )
}

///|
test "hot path: a long pass stream applies with zero-alloc checks and reports late failures" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  let region = handle_of(
    state, gpu, "createRegion", "{\"width\":8,\"height\":8}",
  )
  let view = handle_of(state, gpu, "regionView", "{\"region\":\{region}}")
  let encoder = handle_of(state, gpu, "createEncoder", "{}")
  let pass = number_of(
    ok(state, gpu, "beginPass", pass_args(encoder, view)),
    "pass",
  )
  let args = "{\"target\":\"render\",\"encoder\":\{encoder},\"pass\":\{pass}}"
  ok(state, gpu, "passCommands", args, bytes=stream(hot_stream_words(4000)))
  |> ignore
  // Failure index is still exact deep in a stream.
  let words = hot_stream_words(1001)
  words.append([op(OP_SET_VIEWPORT), 0, 0, -1, 1, 0, 1])
  assert_eq(
    error_of(state, gpu, "passCommands", args, bytes=stream(words)),
    "gpu.passCommands: command 1001 (setViewport): a viewport cannot have a negative size (-1x1)",
  )
  // A command after End names its index.
  let after_end = try {
    let _ = decode_pass_commands(
      Bundle(3),
      stream([op(OP_END), op(OP_SET_STENCIL_REFERENCE), 1]),
    )
    ""
  } catch {
    GpuError(msg) => msg
  }
  assert_eq(after_end, "command 1 follows the end of the stream")
  // Target checks that used to be per-command closures.
  let refused = try {
    let _ = decode_pass_commands(
      Bundle(3),
      stream([op(OP_SET_VIEWPORT), 0, 0, 1, 1, 0, 1]),
    )
    ""
  } catch {
    GpuError(msg) => msg
  }
  assert_true(refused.contains("command 0 (setViewport)"))
  let compute_refused = try {
    let _ = decode_pass_commands(
      Compute(encoder=1, pass=0),
      stream([op(OP_DRAW), 3]),
    )
    ""
  } catch {
    GpuError(msg) => msg
  }
  assert_true(compute_refused.contains("command 0 (draw)"))
}

///|
test "hot path: HGP1 writer/reader UTF-8 + large batch roundtrip" {
  for label in ["", "a", "main-surface", "\u{e9}\u{4e2d}\u{1F600}", "nul\u{0}x"] {
    let batch : FrameBatch = {
      version: HGP1_VERSION,
      ops: [BeginComputePass(encoder_id=1U, pass_id=2U, label~)],
    }
    let wire = encode_frame_batch(batch)
    // Header(12) + tag(1) + ids(8) + len(4) + UTF-8 payload.
    let utf8 = @utf8.encode(label)
    assert_eq(wire.length(), 12 + 1 + 8 + 4 + utf8.length())
    assert_eq(wire[25:].to_owned(), utf8)
    assert_eq(decode_frame_batch(wire[:]), batch)
  }
  let big = hot_frame_batch(512)
  let wire = encode_frame_batch(big)
  assert_eq(decode_frame_batch(wire[:]), big)
  assert_eq(encode_frame_batch(decode_frame_batch(wire[:])), wire)
  // A lone surrogate encodes as 3 bytes and is rejected strictly on decode.
  let lone = String::from_array([Int32::unsafe_to_char(0xD800)])
  let bad = encode_frame_batch({
    version: HGP1_VERSION,
    ops: [BeginComputePass(encoder_id=1U, pass_id=2U, label=lone)],
  })
  let rejected = try {
    decode_frame_batch(bad[:]) |> ignore
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
}

///|
test "bench: HGP1 encode 1024 ops" (b : @bench.T) {
  let batch = hot_frame_batch(512)
  b.bench(() => b.keep(encode_frame_batch(batch) catch { _ => b"" }))
}

///|
test "bench: pass stream 4000 commands (GpuState.pass_commands)" (b : @bench.T) {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  let region = handle_of(
    state, gpu, "createRegion", "{\"width\":8,\"height\":8}",
  ) catch {
    _ => 0U
  }
  let view = handle_of(state, gpu, "regionView", "{\"region\":\{region}}") catch {
    _ => 0U
  }
  let bytes = stream(hot_stream_words(4000))
  b.bench(() => {
    let encoder = handle_of(state, gpu, "createEncoder", "{}") catch { _ => 0U }
    let pass = number_of(
      ok(state, gpu, "beginPass", pass_args(encoder, view)),
      "pass",
    ) catch {
      _ => 0U
    }
    let args = "{\"target\":\"render\",\"encoder\":\{encoder},\"pass\":\{pass}}"
    b.keep(dispatch(state, gpu, "passCommands", args, bytes))
    state.encoders.discard(encoder)
  })
}

///|
test "bench: decode_pass_commands 4000 commands" (b : @bench.T) {
  let bytes = stream(hot_stream_words(4000))
  b.bench(fn() {
    b.keep(
      decode_pass_commands(Render(encoder=1, pass=0), bytes) catch {
        _ => []
      },
    )
  })
}
