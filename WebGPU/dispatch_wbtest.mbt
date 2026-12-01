///|
test "the TypeGPU triangle frame records one deferred pass" {
  // The sequence webgpu-shim.test.ts drives through webgpu.ts, as JSON.
  let state = GpuState::new(density=2)
  let gpu = FakeExecutor::new()
  let region = ok(state, gpu, "createRegion", "{\"width\":320,\"height\":200}")
  assert_eq(
    region,
    @json.parse(
      "{\"handle\":2000000,\"width\":320,\"height\":200,\"pixelWidth\":640,\"pixelHeight\":400,\"format\":\"rgba8unorm\"}",
    ),
  )
  assert_eq(gpu.regions.get(2000000).map(fn(r) { r.target }), Some(Offscreen))
  let configured = ok(
    state, gpu, "configureRegion", "{\"handle\":2000000,\"format\":\"rgba8unorm\",\"usage\":16,\"viewFormats\":[],\"alphaMode\":\"opaque\"}",
  )
  assert_eq(
    configured,
    @json.parse(
      "{\"format\":\"rgba8unorm\",\"pixelWidth\":640,\"pixelHeight\":400}",
    ),
  )
  let shader = handle_of(
    state,
    gpu,
    "createShader",
    "{\"label\":\"triangle\",\"code\":\{Json::string(TRIANGLE_WGSL).stringify()}}",
  )
  let layout = handle_of(
    state, gpu, "createPipelineLayout", "{\"label\":null,\"bindGroupLayouts\":[]}",
  )
  let pipeline = handle_of(
    state,
    gpu,
    "createRenderPipeline",
    triangle_pipeline_args(layout, shader),
  )
  // TypeGPU names no entry point; the module's single ones are selected.
  let desc = gpu.render_pipelines.get(pipeline).unwrap()
  assert_eq(desc.vertex_entry_point, "vs")
  assert_eq(desc.fragment.map(fn(f) { f.entry_point }), Some("fs"))
  let view = handle_of(state, gpu, "regionView", "{\"region\":2000000}")
  assert_eq(handle_of(state, gpu, "regionView", "{\"region\":2000000}"), view)
  let encoder = handle_of(state, gpu, "createEncoder", "{\"label\":\"frame\"}")
  let pass = number_of(
    ok(state, gpu, "beginPass", pass_args(encoder, view)),
    "pass",
  )
  assert_eq(pass, 0)
  let commands = stream([
    op(OP_SET_VIEWPORT),
    0,
    0,
    640,
    400,
    0,
    1,
    op(OP_SET_SCISSOR),
    0,
    0,
    640,
    400,
    op(OP_SET_PIPELINE),
    pipeline.to_double(),
    op(OP_DRAW),
    3,
    1,
    0,
    0,
    op(OP_END),
  ])
  assert_eq(
    dispatch(
      state,
      gpu,
      "passCommands",
      "{\"target\":\"render\",\"encoder\":\{encoder},\"pass\":\{pass}}",
      commands,
    ),
    Str("{}"),
  )
  let command_buffer = handle_of(
    state,
    gpu,
    "encoderFinish",
    "{\"encoder\":\{encoder}}",
  )
  let submitted = ok(
    state,
    gpu,
    "submit",
    "{\"commandBuffers\":[\{command_buffer}]}",
  )
  assert_eq(submitted, @json.parse("{\"deferred\":1,\"serial\":1}"))
  // `queue.submit` never submits: the frame boundary does.
  assert_eq(gpu.submits.length(), 0)
  assert_eq(
    ok(state, gpu, "deferredCount", ""),
    @json.parse("{\"deferred\":1}"),
  )
  assert_eq(
    ok(state, gpu, "lastEncoderSummary", "{}"),
    @json.parse(
      "{\"summary\":\"render[colors=1 depth=false viewport scissor pipeline1 draw(3) ] \"}",
    ),
  )
  assert_eq(gpu.render_passes.length(), 1)
  assert_eq(
    gpu.render_passes[0].color_attachments[0].map(fn(c) { c.view }),
    Some(view),
  )
  assert_eq(gpu.commands.map(command_label), [
    "setViewport", "setScissorRect", "setPipeline(1)", "draw(3)",
  ])
  assert_true(gpu.calls.contains("finish_encoder 1 -> 1"))
  state.flush_deferred(gpu)
  assert_eq(gpu.submits.length(), 1)
  assert_eq(gpu.submits[0].0, [command_buffer])
  assert_eq(
    ok(state, gpu, "submittedWorkDone", "{}"),
    @json.parse("{\"submitted\":1,\"flushed\":1,\"completed\":1}"),
  )
  ok(state, gpu, "destroyRegion", "{\"handle\":2000000}") |> ignore
  assert_true(gpu.calls.contains("region_release 2000000"))
}

///|
test "failures answer __error with the op name" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  assert_eq(
    dispatch(state, gpu, "nope", "{}", b""),
    Str("{\"__error\":\"gpu.nope: unsupported GPU operation nope\"}"),
  )
  assert_has(
    error_of(state, gpu, "createBuffer", "{size"),
    "gpu.createBuffer: bad arguments:",
  )
  assert_eq(
    error_of(state, gpu, "createBuffer", "{\"usage\":8}"),
    "gpu.createBuffer: missing size",
  )
  assert_eq(
    error_of(state, gpu, "createBuffer", "{\"size\":0,\"usage\":8}"),
    "gpu.createBuffer: GPU buffer size must be nonzero",
  )
  assert_eq(
    error_of(state, gpu, "createBuffer", "{\"size\":4,\"usage\":65}"),
    "gpu.createBuffer: GPUBufferUsage.MAP_READ may only be combined with COPY_DST",
  )
  assert_eq(
    error_of(state, gpu, "createBuffer", "{\"size\":536870912,\"usage\":8}"),
    "gpu.createBuffer: GPU buffer of 536870912 bytes exceeds the device limit (268435456)",
  )
  assert_eq(
    error_of(state, gpu, "createBuffer", "{\"size\":4,\"usage\":1024}"),
    "gpu.createBuffer: GPU buffer needs at least one usage flag",
  )
  assert_eq(
    error_of(state, gpu, "destroyBuffer", "{\"handle\":7}"),
    "gpu.destroyBuffer: unknown GPU buffer handle 7",
  )
  assert_eq(
    error_of(
      state, gpu, "createBindGroupLayout", "{\"entries\":[{\"binding\":0,\"visibility\":0,\"buffer\":{}}]}",
    ),
    "gpu.createBindGroupLayout: a binding needs a shader stage",
  )
}

///|
test "a device error the op raised rides along as __gpuError" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  gpu.fail_next_op({ kind: Validation, message: "naga: expected ';'", })
  let reply = ok(state, gpu, "createShader", "{\"code\":\"fn (\"}")
  assert_eq(
    reply,
    @json.parse(
      "{\"handle\":1,\"__gpuError\":{\"type\":\"validation\",\"message\":\"gpu.createShader: naga: expected ';'\"}}",
    ),
  )
  gpu.set_compilation_messages(1, [
    {
      message: "expected ';'",
      type_: Error,
      line_num: Some(1),
      line_pos: Some(4),
      offset: Some(3),
      length: Some(1),
    },
  ])
  assert_eq(
    ok(state, gpu, "shaderCompilationInfo", "{\"module\":1}"),
    @json.parse(
      "{\"messages\":[{\"message\":\"expected ';'\",\"type\":\"error\",\"lineNum\":1,\"linePos\":4,\"offset\":3,\"length\":1}]}",
    ),
  )
}

///|
test "takeErrors drains uncaptured errors, oldest first and bounded" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  gpu.raise_uncaptured({ kind: Validation, message: "first", })
  gpu.raise_uncaptured({ kind: OutOfMemory, message: "second", })
  assert_eq(
    ok(state, gpu, "takeErrors", "{}"),
    @json.parse(
      "{\"errors\":[{\"type\":\"validation\",\"message\":\"first\"},{\"type\":\"out-of-memory\",\"message\":\"second\"}]}",
    ),
  )
  assert_eq(ok(state, gpu, "takeErrors", "{}"), @json.parse("{\"errors\":[]}"))
  for i in 0..<70 {
    gpu.raise_uncaptured({ kind: Internal, message: "e\{i}", })
  }
  state.flush_deferred(gpu)
  match get(ok(state, gpu, "takeErrors", "{}"), "errors") {
    Some(Array(errors)) => {
      assert_eq(errors.length(), GUEST_ERROR_LIMIT)
      assert_eq(get(errors[0], "message"), Some(Json::string("e6")))
    }
    _ => fail("no errors array")
  }
}

///|
test "buffer writes, batched writes, reads and non-blocking maps" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  // UNIFORM | COPY_DST | COPY_SRC
  let buffer = handle_of(
    state, gpu, "createBuffer", "{\"size\":32,\"usage\":76,\"label\":null,\"mappedAtCreation\":false}",
  )
  assert_eq(
    ok(
      state,
      gpu,
      "writeBuffer",
      "{\"handle\":\{buffer},\"offset\":4}",
      bytes=b"\x01\x02\x03\x04",
    ),
    @json.parse("{\"written\":4}"),
  )
  // webgpu.ts flushWrites: count, then (handle, offset, size, at) per write.
  let other = handle_of(state, gpu, "createBuffer", "{\"size\":8,\"usage\":12}")
  let header = stream([
    2,
    buffer.to_double(),
    8,
    2,
    72,
    other.to_double(),
    0,
    3,
    74,
  ])
  let payload = Bytes::makei(header.length() + 5, fn(i) {
    if i < header.length() {
      header[i]
    } else {
      (i - header.length() + 0xa0).to_byte()
    }
  })
  assert_eq(
    ok(state, gpu, "writeBuffers", "{}", bytes=payload),
    @json.parse("{\"written\":5}"),
  )
  // An unaligned read is staged aligned and sliced back.
  match
    dispatch(
      state,
      gpu,
      "readBuffer",
      "{\"handle\":\{buffer},\"offset\":3,\"size\":7}",
      b"",
    ) {
    Bytes(data) => assert_eq(data, b"\x00\x01\x02\x03\x04\xa0\xa1")
    Str(text) => fail("readBuffer answered \{text}")
  }
  assert_true(gpu.calls.contains("read_buffer 1 offset=0 size=12"))
  match
    dispatch(state, gpu, "readBuffer", "{\"handle\":\{other},\"size\":4}", b"") {
    Bytes(data) => assert_eq(data, b"\xa2\xa3\xa4\x00")
    Str(text) => fail("readBuffer answered \{text}")
  }
  assert_has(
    error_of(state, gpu, "writeBuffers", "{}", bytes=stream([1, 1, 0, 64, 0])),
    "gpu.writeBuffers: writeBuffers entry 0 reads past the payload",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "writeBuffer",
      "{\"handle\":\{other},\"offset\":6}",
      bytes=b"\x00\x00\x00",
    ),
    "gpu.writeBuffer: writeBuffer of 3 bytes at 6 exceeds buffer 2 (8 bytes)",
  )
  // MAP_READ | COPY_DST: the native buffer gets COPY_SRC instead of MAP_READ.
  let readable = handle_of(
    state, gpu, "createBuffer", "{\"size\":16,\"usage\":9}",
  )
  assert_true(gpu.calls.contains("create_buffer 3 size=16 usage=12"))
  gpu.set_map_ready(false)
  let id = number_of(
    ok(
      state,
      gpu,
      "mapReadBegin",
      "{\"handle\":\{readable},\"offset\":0,\"size\":8}",
    ),
    "id",
  )
  assert_eq(
    dispatch(state, gpu, "mapReadPoll", "{\"id\":\{id}}", b""),
    Str("{\"pending\":true}"),
  )
  gpu.set_map_ready(true)
  assert_eq(
    dispatch(state, gpu, "mapReadPoll", "{\"id\":\{id}}", b""),
    Bytes(b"\x00\x00\x00\x00\x00\x00\x00\x00"),
  )
  assert_eq(
    dispatch(state, gpu, "mapReadPoll", "{\"id\":\{id}}", b""),
    Str(error_json("gpu.mapReadPoll: unknown pending map handle 1")),
  )
  ok(state, gpu, "mapReadCancel", "{\"id\":\{id}}") |> ignore
  assert_eq(
    error_of(
      state,
      gpu,
      "mapReadBegin",
      "{\"handle\":\{readable},\"offset\":8,\"size\":12}",
    ),
    "gpu.mapReadBegin: mapAsync range 8+12 exceeds buffer 3 (16 bytes)",
  )
}

///|
test "surface regions resize exactly to the box" {
  let state = GpuState::new(density=2)
  let gpu = FakeExecutor::new()
  let handle = handle_of(
    state, gpu, "createRegion", "{\"width\":100,\"height\":50,\"nodeId\":42}",
  )
  assert_eq(
    gpu.regions.get(handle).map(fn(r) { r.target }),
    Some(Surface(node_id=42)),
  )
  let resize = fn(width : Int32, height : Int32) raise {
    ok(
      state,
      gpu,
      "resizeRegion",
      "{\"handle\":\{handle},\"width\":\{width},\"height\":\{height}}",
    )
  }
  assert_eq(
    resize(300, 50),
    @json.parse(
      "{\"handle\":2000000,\"width\":300,\"height\":50,\"pixelWidth\":600,\"pixelHeight\":100}",
    ),
  )
  assert_eq(gpu.regions.get(handle).map(fn(r) { r.width }), Some(600U))
  // A smaller box replaces the texture too: the surface is the view's size.
  assert_eq(
    resize(290, 40),
    @json.parse(
      "{\"handle\":2000000,\"width\":290,\"height\":40,\"pixelWidth\":580,\"pixelHeight\":80}",
    ),
  )
  assert_eq(gpu.regions.get(handle).map(fn(r) { r.generation }), Some(3U))
  // The same box keeps it.
  resize(290, 40) |> ignore
  assert_eq(gpu.regions.get(handle).map(fn(r) { r.generation }), Some(3U))
}

///|
test "a density change resizes node regions and leaves offscreen buckets" {
  let state = GpuState::new(density=1)
  let gpu = FakeExecutor::new()
  let node = handle_of(
    state, gpu, "createRegion", "{\"width\":240,\"height\":180,\"nodeId\":9}",
  )
  let offscreen = handle_of(
    state, gpu, "createRegion", "{\"width\":128,\"height\":96}",
  )
  assert_eq(state.region(node).unwrap().pixel_size(), (240, 180))
  assert_eq(gpu.regions.get(node).map(fn(r) { r.width }), Some(240U))
  assert_eq(gpu.regions.get(offscreen).map(fn(r) { r.width }), Some(128U))
  state.set_density(gpu, 2)
  assert_eq(state.region(node).unwrap().logical_size(), (240, 180))
  assert_eq(state.region(node).unwrap().pixel_size(), (480, 360))
  assert_eq(gpu.regions.get(node).map(fn(r) { r.width }), Some(480U))
  assert_eq(gpu.regions.get(node).map(fn(r) { r.height }), Some(360U))
  assert_eq(gpu.regions.get(node).map(fn(r) { r.generation }), Some(3U))
  // Offscreen keeps its covering texture; bucketing does not rebuild on density.
  assert_eq(state.region(offscreen).unwrap().pixel_size(), (128, 96))
  assert_eq(gpu.regions.get(offscreen).map(fn(r) { r.generation }), Some(2U))
  state.set_density(gpu, 2)
  assert_eq(gpu.regions.get(node).map(fn(r) { r.generation }), Some(3U))
}

///|
test "offscreen regions resize in buckets and keep covering textures" {
  let state = GpuState::new(density=2)
  let gpu = FakeExecutor::new()
  let handle = handle_of(
    state, gpu, "createRegion", "{\"width\":100,\"height\":50}",
  )
  assert_eq(gpu.regions.get(handle).map(fn(r) { r.target }), Some(Offscreen))
  let view = handle_of(state, gpu, "regionView", "{\"region\":\{handle}}")
  // A smaller box the texture still covers keeps it.
  assert_eq(
    ok(
      state,
      gpu,
      "resizeRegion",
      "{\"handle\":\{handle},\"width\":90,\"height\":40}",
    ),
    @json.parse(
      "{\"handle\":2000000,\"width\":100,\"height\":50,\"pixelWidth\":200,\"pixelHeight\":100}",
    ),
  )
  assert_eq(gpu.regions.get(handle).map(fn(r) { r.generation }), Some(1U))
  // A growing one is bucketed: 600 px -> 640 px.
  assert_eq(
    ok(
      state,
      gpu,
      "resizeRegion",
      "{\"handle\":\{handle},\"width\":300,\"height\":50}",
    ),
    @json.parse(
      "{\"handle\":2000000,\"width\":320,\"height\":50,\"pixelWidth\":640,\"pixelHeight\":100}",
    ),
  )
  assert_eq(gpu.regions.get(handle).map(fn(r) { r.generation }), Some(2U))
  assert_true(gpu.calls.contains("release_view \{view}"))
  assert_true(
    handle_of(state, gpu, "regionView", "{\"region\":\{handle}}") != view,
  )
  // An sRGB canvas lists its unorm twin; usage keeps the drawable bits.
  ok(
    state,
    gpu,
    "configureRegion",
    "{\"handle\":\{handle},\"format\":\"bgra8unorm-srgb\",\"usage\":24,\"viewFormats\":[\"bgra8unorm-srgb\"]}",
  )
  |> ignore
  let allocation = gpu.regions.get(handle).unwrap()
  assert_eq(allocation.format, BGRA8UnormSrgb)
  assert_eq(allocation.view_formats, [BGRA8UnormSrgb, BGRA8Unorm])
  assert_eq(allocation.usage, 0x1f)
  assert_eq(allocation.alpha_opaque, true)
  assert_eq(
    error_of(
      state,
      gpu,
      "regionView",
      "{\"region\":\{handle},\"descriptor\":{\"format\":\"rgba8unorm\"}}",
    ),
    "gpu.regionView: region view format rgba8unorm is not the canvas format and not in viewFormats",
  )
  // Canvas readback: [width u32 LE][height u32 LE][rgba rows].
  match dispatch(state, gpu, "readRegionRgba", "{\"region\":\{handle}}", b"") {
    Bytes(data) => {
      assert_eq(data[0:8].to_owned(), b"\x80\x02\x00\x00\x64\x00\x00\x00")
      assert_eq(data.length(), 8 + 640 * 100 * 4)
    }
    Str(text) => fail("readRegionRgba answered \{text}")
  }
  assert_eq(
    ok(state, gpu, "readRegionPixel", "{\"region\":\{handle},\"x\":1,\"y\":2}"),
    @json.parse("{\"rgba\":[1,2,3,255]}"),
  )
  assert_eq(
    error_of(state, gpu, "readRegionPixel", "{\"region\":\{handle},\"x\":640}"),
    "gpu.readRegionPixel: texel (640, 0) is outside region 2000000 (640, 100)",
  )
  for _ in 0..<7 {
    handle_of(state, gpu, "createRegion", "{\"width\":8,\"height\":8}")
    |> ignore
  }
  assert_eq(
    error_of(state, gpu, "createRegion", "{\"width\":8,\"height\":8}"),
    "gpu.createRegion: GPU region limit (8) reached",
  )
  ok(state, gpu, "destroyRegion", "{\"handle\":\{handle}}") |> ignore
  assert_eq(
    error_of(state, gpu, "destroyRegion", "{\"handle\":\{handle}}"),
    "gpu.destroyRegion: unknown GPU region handle 2000000",
  )
  assert_eq(state.region_handles().length(), 7)
}

///|
test "a pass stream applies with the per-command checks and names failures" {
  // webgpu.rs a_command_stream_names_the_command_that_failed, through dispatch.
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
  let failed = fn(words : Array[Double]) raise {
    error_of(state, gpu, "passCommands", args, bytes=stream(words))
  }
  assert_eq(
    failed([op(OP_SET_STENCIL_REFERENCE), 1, op(OP_DRAW), 0.0 / 0.0]),
    "gpu.passCommands: command 1 (draw): missing vertexCount",
  )
  assert_eq(
    failed([op(OP_SET_PIPELINE), 9]),
    "gpu.passCommands: command 0 (setPipeline): unknown render pipeline handle 9",
  )
  let index_buffer = handle_of(
    state, gpu, "createBuffer", "{\"size\":16,\"usage\":16}",
  )
  assert_eq(
    failed([op(OP_SET_INDEX_BUFFER), index_buffer.to_double(), 1, 2, -1]),
    "gpu.passCommands: command 0 (setIndexBuffer): index buffer offset 2 is not a multiple of 4",
  )
  assert_eq(
    failed([op(OP_SET_VERTEX_BUFFER), 0, index_buffer.to_double(), 0, -1]),
    "gpu.passCommands: command 0 (setVertexBuffer): GPU buffer 1 was not created with VERTEX",
  )
  assert_eq(
    failed([op(OP_SET_VIEWPORT), 0, 0, -1, 1, 0, 1]),
    "gpu.passCommands: command 0 (setViewport): a viewport cannot have a negative size (-1x1)",
  )
  assert_eq(
    failed([op(OP_BEGIN_OCCLUSION_QUERY), 0]),
    "gpu.passCommands: command 0 (beginOcclusionQuery): beginOcclusionQuery needs occlusionQuerySet on the render pass",
  )
  assert_eq(
    failed([op(OP_PUSH_DEBUG_GROUP), 0]),
    "gpu.passCommands: command 0 (pushDebugGroup): debug marker command without a marker table",
  )
  // The stencil reference recorded before the failure stays recorded.
  ok(state, gpu, "passCommands", args, bytes=stream([op(OP_END)])) |> ignore
  assert_eq(
    failed([op(OP_DRAW), 3]),
    "gpu.passCommands: command 0 (draw): render pass 0 already ended",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "passCommands",
      "{\"target\":\"compute\",\"encoder\":\{encoder},\"pass\":0}",
      bytes=stream([op(OP_END)]),
    ),
    "gpu.passCommands: command 0 (end): 0 is not a compute pass",
  )
  handle_of(state, gpu, "encoderFinish", "{\"encoder\":\{encoder}}") |> ignore
  assert_eq(
    get(ok(state, gpu, "lastEncoderSummary", "{}"), "summary"),
    Some(Json::string("render[colors=1 depth=false stencilRef(1) ] ")),
  )
}

///|
test "a render bundle expands where the pass executes it" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  let shader = handle_of(
    state,
    gpu,
    "createShader",
    "{\"code\":\{Json::string(TRIANGLE_WGSL).stringify()}}",
  )
  let layout = handle_of(state, gpu, "createPipelineLayout", "{}")
  let pipeline = handle_of(
    state,
    gpu,
    "createRenderPipeline",
    triangle_pipeline_args(layout, shader),
  )
  let bundle = handle_of(
    state, gpu, "createRenderBundleEncoder", "{\"label\":null}",
  )
  let finished = ok(
    state,
    gpu,
    "passCommands",
    "{\"target\":\"bundle\",\"bundle\":\{bundle},\"debugMarkers\":[\"tri\"]}",
    bytes=stream([
      op(OP_PUSH_DEBUG_GROUP),
      0,
      op(OP_SET_PIPELINE),
      pipeline.to_double(),
      op(OP_DRAW),
      3,
      1,
      0,
      0,
      op(OP_POP_DEBUG_GROUP),
      op(OP_END),
    ]),
  )
  assert_eq(finished, @json.parse("{\"handle\":\{bundle}}"))
  let region = handle_of(
    state, gpu, "createRegion", "{\"width\":8,\"height\":8}",
  )
  let view = handle_of(state, gpu, "regionView", "{\"region\":\{region}}")
  let encoder = handle_of(state, gpu, "createEncoder", "{}")
  let pass = number_of(
    ok(state, gpu, "beginPass", pass_args(encoder, view)),
    "pass",
  )
  ok(
    state,
    gpu,
    "passCommands",
    "{\"target\":\"render\",\"encoder\":\{encoder},\"pass\":\{pass}}",
    bytes=stream([op(OP_EXECUTE_BUNDLES), 1, bundle.to_double(), op(OP_END)]),
  )
  |> ignore
  handle_of(state, gpu, "encoderFinish", "{\"encoder\":\{encoder}}") |> ignore
  assert_eq(gpu.commands.map(command_label), [
    "pushDebugGroup(tri)", "setPipeline(1)", "draw(3)", "popDebugGroup",
  ])
  assert_eq(
    get(ok(state, gpu, "lastEncoderSummary", "{}"), "summary"),
    Some(Json::string("render[colors=1 depth=false executeBundle(1) ] ")),
  )
  let unbalanced = handle_of(state, gpu, "createRenderBundleEncoder", "{}")
  assert_eq(
    error_of(
      state,
      gpu,
      "passCommands",
      "{\"target\":\"bundle\",\"bundle\":\{unbalanced},\"debugMarkers\":[\"open\"]}",
      bytes=stream([op(OP_PUSH_DEBUG_GROUP), 0, op(OP_END)]),
    ),
    "gpu.passCommands: command 1 (end): 1 pushDebugGroup has no matching popDebugGroup",
  )
}

///|
test "a compute pass resolves its entry point and checks dispatch sizes" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  let shader = handle_of(
    state,
    gpu,
    "createShader",
    "{\"code\":\{Json::string(COMPUTE_WGSL).stringify()}}",
  )
  let group_layout = handle_of(
    state, gpu, "createBindGroupLayout", "{\"label\":null,\"entries\":[{\"binding\":0,\"visibility\":4,\"buffer\":{\"type\":\"storage\",\"hasDynamicOffset\":false,\"minBindingSize\":null},\"hasDynamicOffset\":false,\"minBindingSize\":null}]}",
  )
  let layout = handle_of(
    state,
    gpu,
    "createPipelineLayout",
    "{\"label\":null,\"bindGroupLayouts\":[\{group_layout}]}",
  )
  let pipeline = handle_of(
    state,
    gpu,
    "createComputePipeline",
    "{\"label\":null,\"layout\":\{layout},\"compute\":{\"module\":\{shader},\"entryPoint\":null}}",
  )
  assert_eq(
    gpu.compute_pipelines.get(pipeline).map(fn(p) { p.entry_point }),
    Some("main"),
  )
  assert_eq(
    ok(
      state,
      gpu,
      "pipelineBindGroupLayout",
      "{\"target\":\"compute\",\"pipeline\":\{pipeline},\"index\":0}",
    ),
    @json.parse("{\"handle\":\{group_layout}}"),
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "pipelineBindGroupLayout",
      "{\"target\":\"compute\",\"pipeline\":\{pipeline},\"index\":1}",
    ),
    "gpu.pipelineBindGroupLayout: pipeline layout 1 has no bind group at index 1",
  )
  let storage = handle_of(
    state, gpu, "createBuffer", "{\"size\":32,\"usage\":140}",
  )
  let group = handle_of(
    state,
    gpu,
    "createBindGroup",
    "{\"label\":null,\"layout\":\{group_layout},\"entries\":[{\"binding\":0,\"resource\":{\"buffer\":\{storage},\"offset\":0,\"size\":null}}]}",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "createBindGroup",
      "{\"layout\":\{group_layout},\"entries\":[{\"binding\":0,\"resource\":{\"buffer\":\{storage},\"offset\":2}}]}",
    ),
    "gpu.createBindGroup: bind group buffer offset 2 must be a multiple of 4",
  )
  let encoder = handle_of(state, gpu, "createEncoder", "{}")
  let pass = number_of(
    ok(
      state,
      gpu,
      "beginComputePass",
      "{\"encoder\":\{encoder},\"label\":null,\"timestampWrites\":null}",
    ),
    "pass",
  )
  let args = "{\"target\":\"compute\",\"encoder\":\{encoder},\"pass\":\{pass}}"
  assert_eq(
    error_of(
      state,
      gpu,
      "passCommands",
      args,
      bytes=stream([op(OP_DISPATCH), 0, 1, 1]),
    ),
    "gpu.passCommands: command 0 (dispatchWorkgroups): dispatchWorkgroups needs at least one workgroup on every axis",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "passCommands",
      args,
      bytes=stream([op(OP_DISPATCH), 70000, 1, 1]),
    ),
    "gpu.passCommands: command 0 (dispatchWorkgroups): dispatchWorkgroups(70000, 1, 1) exceeds the device limit (65535 per dimension)",
  )
  ok(
    state,
    gpu,
    "passCommands",
    args,
    bytes=stream([
      op(OP_SET_PIPELINE),
      pipeline.to_double(),
      op(OP_SET_BIND_GROUP),
      0,
      group.to_double(),
      0,
      op(OP_DISPATCH),
      1,
      1,
      1,
      op(OP_END),
    ]),
  )
  |> ignore
  // copyBufferToBuffer recorded after the pass, as the encoder orders them.
  let staging = handle_of(
    state, gpu, "createBuffer", "{\"size\":32,\"usage\":9}",
  )
  ok(
    state,
    gpu,
    "copyBufferToBuffer",
    "{\"encoder\":\{encoder},\"source\":\{storage},\"sourceOffset\":0,\"destination\":\{staging},\"destinationOffset\":0,\"size\":32}",
  )
  |> ignore
  handle_of(state, gpu, "encoderFinish", "{\"encoder\":\{encoder}}") |> ignore
  assert_eq(
    get(ok(state, gpu, "lastEncoderSummary", "{}"), "summary"),
    Some(
      Json::string(
        "compute[pipeline1 bind0:1 dispatch(1,1,1) ] copyBufferToBuffer(32) ",
      ),
    ),
  )
  assert_eq(gpu.copies.length(), 1)
}

///|
test "textures, views, copies and destroy ordering" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  // COPY_SRC | COPY_DST | TEXTURE_BINDING, as offscreen-canvas.ts creates it.
  let texture = handle_of(
    state, gpu, "createTexture", "{\"label\":null,\"size\":{\"width\":4,\"height\":4,\"depthOrArrayLayers\":1},\"mipLevelCount\":1,\"sampleCount\":1,\"dimension\":\"2d\",\"format\":\"rgba8unorm\",\"usage\":7,\"viewFormats\":[]}",
  )
  let view = handle_of(state, gpu, "textureView", "{\"texture\":\{texture}}")
  assert_eq(
    handle_of(state, gpu, "textureView", "{\"texture\":\{texture}}"),
    view,
  )
  assert_true(
    handle_of(
      state,
      gpu,
      "textureView",
      "{\"texture\":\{texture},\"descriptor\":{\"baseMipLevel\":0}}",
    ) !=
    view,
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "textureView",
      "{\"texture\":\{texture},\"descriptor\":{\"format\":\"bgra8unorm\"}}",
    ),
    "gpu.textureView: texture view format bgra8unorm was not listed in the texture's viewFormats",
  )
  assert_eq(
    error_of(
      state, gpu, "createTexture", "{\"size\":{\"width\":9000,\"height\":4},\"format\":\"rgba8unorm\",\"usage\":4}",
    ),
    "gpu.createTexture: GPU texture 9000x4x1 exceeds the device limit (8192)",
  )
  // queue.writeTexture with TypeGPU's tight 16-byte rows.
  assert_eq(
    ok(
      state,
      gpu,
      "writeTexture",
      "{\"texture\":\{texture},\"mipLevel\":0,\"x\":0,\"y\":0,\"bytesPerRow\":16,\"width\":4,\"height\":4}",
      bytes=Bytes::make(64, b'\x10'),
    ),
    @json.parse("{\"written\":64}"),
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "writeTexture",
      "{\"texture\":\{texture},\"x\":2,\"bytesPerRow\":16,\"width\":4,\"height\":4}",
      bytes=Bytes::make(64, b'\x10'),
    ),
    "gpu.writeTexture: writeTexture 4x4 at (2, 0) exceeds texture 1 (4, 4)",
  )
  let source = handle_of(
    state, gpu, "createBuffer", "{\"size\":1024,\"usage\":4}",
  )
  let encoder = handle_of(state, gpu, "createEncoder", "{}")
  ok(
    state,
    gpu,
    "copyBufferToTexture",
    "{\"encoder\":\{encoder},\"buffer\":\{source},\"bufferOffset\":0,\"bytesPerRow\":256,\"rowsPerImage\":null,\"texture\":\{texture},\"mipLevel\":0,\"origin\":{\"x\":1,\"y\":1},\"width\":2,\"height\":2}",
  )
  |> ignore
  assert_eq(
    error_of(
      state,
      gpu,
      "copyBufferToTexture",
      "{\"encoder\":\{encoder},\"buffer\":\{source},\"bytesPerRow\":null,\"texture\":\{texture},\"width\":2,\"height\":2}",
    ),
    "gpu.copyBufferToTexture: copyBufferToTexture: a 2-row copy needs bytesPerRow",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "copyBufferToTexture",
      "{\"encoder\":\{encoder},\"buffer\":\{source},\"bytesPerRow\":256,\"texture\":\{texture},\"origin\":{\"x\":3,\"y\":3},\"width\":2,\"height\":2}",
    ),
    "gpu.copyBufferToTexture: copyBufferToTexture: 2x2 at (3, 3) exceeds texture 1 (4, 4)",
  )
  let command_buffer = handle_of(
    state,
    gpu,
    "encoderFinish",
    "{\"encoder\":\{encoder}}",
  )
  assert_eq(gpu.copies.length(), 1)
  match gpu.copies[0] {
    BufferToTexture(origin~, ..) => assert_eq(origin, (1U, 1U))
    _ => fail("not a buffer-to-texture copy")
  }
  ok(state, gpu, "submit", "{\"commandBuffers\":[\{command_buffer}]}") |> ignore
  // Destroying a texture a deferred buffer names submits that buffer first.
  ok(state, gpu, "destroyTexture", "{\"texture\":\{texture}}") |> ignore
  let submit_at = gpu.calls.search("queue_submit [1] serial=1").unwrap()
  let destroy_at = gpu.calls.search("destroy_texture 1").unwrap()
  assert_true(submit_at < destroy_at)
  assert_true(gpu.calls.contains("release_view \{view}"))
  assert_eq(
    ok(state, gpu, "deferredCount", "{}"),
    @json.parse("{\"deferred\":0}"),
  )
  assert_eq(
    error_of(state, gpu, "textureView", "{\"texture\":\{texture}}"),
    "gpu.textureView: unknown GPU texture handle 1",
  )
}

///|
test "depth and stencil ops for an aspect the format lacks are dropped" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  let depth = handle_of(
    state, gpu, "createTexture", "{\"size\":{\"width\":8,\"height\":8},\"format\":\"depth24plus\",\"usage\":16}",
  )
  let depth_view = handle_of(
    state,
    gpu,
    "textureView",
    "{\"texture\":\{depth}}",
  )
  let region = handle_of(
    state, gpu, "createRegion", "{\"width\":8,\"height\":8}",
  )
  let view = handle_of(state, gpu, "regionView", "{\"region\":\{region}}")
  let encoder = handle_of(state, gpu, "createEncoder", "{}")
  // three.js sends a stencil clear for depth24plus.
  ok(
    state,
    gpu,
    "beginPass",
    "{\"encoder\":\{encoder},\"colorAttachments\":[{\"view\":\{view},\"load\":\"clear\",\"store\":\"store\",\"clear\":[0,0,0,1]}],\"depthStencilAttachment\":{\"view\":\{depth_view},\"depthLoad\":\"clear\",\"depthStore\":\"store\",\"depthClearValue\":1,\"depthReadOnly\":false,\"stencilLoad\":\"clear\",\"stencilStore\":\"store\",\"stencilClearValue\":0,\"stencilReadOnly\":false}}",
  )
  |> ignore
  ok(
    state,
    gpu,
    "passCommands",
    "{\"target\":\"render\",\"encoder\":\{encoder},\"pass\":0}",
    bytes=stream([op(OP_END)]),
  )
  |> ignore
  handle_of(state, gpu, "encoderFinish", "{\"encoder\":\{encoder}}") |> ignore
  let attachment = gpu.render_passes[0].depth_stencil_attachment.unwrap()
  assert_eq(
    attachment.depth,
    Some({ load: Clear, store: Store, clear_value: 1, }),
  )
  assert_eq(attachment.stencil, None)
}

///|
test "encoder debug markers must balance at finish" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  let encoder = handle_of(state, gpu, "createEncoder", "{}")
  // sendEncoderMarker: one stream per call, markers indexed from 0.
  ok(
    state,
    gpu,
    "passCommands",
    "{\"target\":\"encoder\",\"encoder\":\{encoder},\"debugMarkers\":[\"upload\"]}",
    bytes=stream([op(OP_PUSH_DEBUG_GROUP), 0]),
  )
  |> ignore
  assert_eq(
    error_of(state, gpu, "encoderFinish", "{\"encoder\":\{encoder}}"),
    "gpu.encoderFinish: 1 pushDebugGroup has no matching popDebugGroup",
  )
  ok(
    state,
    gpu,
    "passCommands",
    "{\"target\":\"encoder\",\"encoder\":\{encoder},\"debugMarkers\":[]}",
    bytes=stream([op(OP_POP_DEBUG_GROUP)]),
  )
  |> ignore
  handle_of(state, gpu, "encoderFinish", "{\"encoder\":\{encoder}}") |> ignore
  assert_true(
    gpu.calls.contains("encoder_debug_marker 1 pushDebugGroup(upload)"),
  )
  assert_eq(
    get(ok(state, gpu, "lastEncoderSummary", "{}"), "summary"),
    Some(Json::string("debug debug ")),
  )
}

///|
test "query sets: occlusion ranges, timestamp feature, resolve checks" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new()
  assert_eq(
    error_of(
      state, gpu, "createQuerySet", "{\"type\":\"timestamp\",\"count\":2}",
    ),
    "gpu.createQuerySet: timestamp queries need the timestamp-query device feature, which this adapter does not advertise",
  )
  let occlusion = handle_of(
    state, gpu, "createQuerySet", "{\"label\":null,\"type\":\"occlusion\",\"count\":2}",
  )
  let region = handle_of(
    state, gpu, "createRegion", "{\"width\":8,\"height\":8}",
  )
  let view = handle_of(state, gpu, "regionView", "{\"region\":\{region}}")
  let encoder = handle_of(state, gpu, "createEncoder", "{}")
  ok(
    state,
    gpu,
    "beginPass",
    "{\"encoder\":\{encoder},\"colorAttachments\":[{\"view\":\{view}}],\"occlusionQuerySet\":\{occlusion}}",
  )
  |> ignore
  let args = "{\"target\":\"render\",\"encoder\":\{encoder},\"pass\":0}"
  assert_eq(
    error_of(
      state,
      gpu,
      "passCommands",
      args,
      bytes=stream([op(OP_BEGIN_OCCLUSION_QUERY), 5]),
    ),
    "gpu.passCommands: command 0 (beginOcclusionQuery): occlusion query 5 is outside query set 1 (2 queries)",
  )
  ok(
    state,
    gpu,
    "passCommands",
    args,
    bytes=stream([
      op(OP_BEGIN_OCCLUSION_QUERY),
      1,
      op(OP_END_OCCLUSION_QUERY),
      op(OP_END),
    ]),
  )
  |> ignore
  let resolve = handle_of(
    state, gpu, "createBuffer", "{\"size\":16,\"usage\":516}",
  )
  assert_eq(
    error_of(
      state,
      gpu,
      "resolveQuerySet",
      "{\"encoder\":\{encoder},\"querySet\":\{occlusion},\"firstQuery\":1,\"queryCount\":2,\"destination\":\{resolve}}",
    ),
    "gpu.resolveQuerySet: resolveQuerySet range 1+2 exceeds query set 1 (2)",
  )
  ok(
    state,
    gpu,
    "resolveQuerySet",
    "{\"encoder\":\{encoder},\"querySet\":\{occlusion},\"firstQuery\":0,\"queryCount\":2,\"destination\":\{resolve},\"destinationOffset\":0}",
  )
  |> ignore
  handle_of(state, gpu, "encoderFinish", "{\"encoder\":\{encoder}}") |> ignore
  assert_true(gpu.calls.contains("resolve_query_set 1 set=1 0+2 -> 1@0"))
  let timed = FakeExecutor::new(features=["timestamp-query"])
  let timed_state = GpuState::new()
  assert_eq(
    ok(
      timed_state, timed, "createQuerySet", "{\"type\":\"timestamp\",\"count\":2}",
    ),
    @json.parse("{\"handle\":1}"),
  )
}

///|
test "probe reports facts only when asked" {
  let state = GpuState::new()
  let gpu = FakeExecutor::new(features=["timestamp-query"])
  assert_eq(ok(state, gpu, "probe", "{}"), @json.parse("{\"available\":true}"))
  let facts = ok(state, gpu, "probe", "{\"facts\":true}")
  assert_eq(get(facts, "format"), Some(Json::string("rgba8unorm")))
  assert_eq(get(facts, "maxBufferSize"), Some(Json::number(268435456)))
  assert_eq(get(facts, "features"), Some(@json.parse("[\"timestamp-query\"]")))
  match get(facts, "limits") {
    Some(limits) => {
      assert_eq(
        get(limits, "maxBindGroupsPlusVertexBuffers"),
        Some(Json::number(12)),
      )
      assert_eq(
        get(limits, "maxInterStageShaderComponents"),
        Some(Json::number(64)),
      )
    }
    None => fail("no limits")
  }
  assert_eq(
    get(facts, "adapterInfo"),
    Some(
      @json.parse(
        "{\"vendor\":\"0\",\"architecture\":\"\",\"device\":\"0\",\"description\":\"fake\",\"subgroupMinSize\":4,\"subgroupMaxSize\":64}",
      ),
    ),
  )
}
