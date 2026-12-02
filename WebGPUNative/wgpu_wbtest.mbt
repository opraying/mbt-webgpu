///|
/// gpu's dispatcher on the real wgpu executor: the guest's JSON ops,
/// headless (offscreen regions) and on a window-less CAMetalLayer.

///|
/// A host with one `gpuSurface` node (`node`), or none.
priv struct TestHost {
  node : Int32
  source : @gpu.GpuSurfaceSource?
  size : (Int32, Int32)
  presented : Array[(Int32, Int32, Int32, Bytes)]
}

///|
impl @gpu.GpuSurfaceHost for TestHost with fn gpu_surface_source(self, id) {
  if id == self.node {
    self.source
  } else {
    None
  }
}

///|
impl @gpu.GpuSurfaceHost for TestHost with fn gpu_surface_size(self, id) {
  if id == self.node {
    self.size
  } else {
    (0, 0)
  }
}

///|
impl @gpu.GpuSurfaceHost for TestHost with fn present_readback(
  self,
  id,
  width,
  height,
  rgba,
) {
  self.presented.push((id, width, height, rgba))
}

///|
fn headless() -> WgpuRuntime raise {
  WgpuRuntime::new({ node: -1, source: None, size: (0, 0), presented: [], })
}

///|
fn stream(words : Array[Double]) -> Bytes {
  Bytes::makei(words.length() * 8, fn(i) {
    (words[i / 8].reinterpret_as_uint64() >> (8 * (i % 8))).to_byte()
  })
}

///|
fn op(code : UInt32) -> Double {
  code.to_double()
}

///|
fn call(
  gpu : WgpuRuntime,
  name : String,
  args : String,
  bytes~ : Bytes = b"",
) -> Json raise {
  match gpu.dispatch(name, args, bytes) {
    Str(text) => @json.parse(text)
    Bytes(_) => fail("\{name} answered bytes")
  }
}

///|
fn get(json : Json, key : String) -> Json? {
  if json is Object(map) {
    map.get(key)
  } else {
    None
  }
}

///|
/// The reply of an op that must succeed with no device error.
fn ok(
  gpu : WgpuRuntime,
  name : String,
  args : String,
  bytes~ : Bytes = b"",
) -> Json raise {
  let reply = call(gpu, name, args, bytes~)
  if get(reply, "__error") is Some(error) {
    fail("\{name} failed: \{error.stringify()}")
  }
  if get(reply, "__gpuError") is Some(error) {
    fail("\{name} raised a device error: \{error.stringify()}")
  }
  reply
}

///|
fn number_of(reply : Json, key : String) -> UInt32 raise {
  match get(reply, key) {
    Some(Number(n, ..)) => n.to_uint()
    _ => fail("reply has no number \{key}: \{reply.stringify()}")
  }
}

///|
fn handle_of(
  gpu : WgpuRuntime,
  name : String,
  args : String,
  bytes~ : Bytes = b"",
) -> UInt32 raise {
  number_of(ok(gpu, name, args, bytes~), "handle")
}

///|
fn bytes_of(gpu : WgpuRuntime, name : String, args : String) -> Bytes raise {
  match gpu.dispatch(name, args, b"") {
    Bytes(data) => data
    Str(text) => fail("\{name} answered \{text}")
  }
}

///|
/// Tightly packed RGBA8 texel at (`x`, `y`) in a `readRegionRgba` payload.
fn rgba_texel(rgba : Bytes, width : Int32, x : Int32, y : Int32) -> Bytes {
  let at = 8 + (y * width + x) * 4
  rgba[at:at + 4].to_owned()
}

///|
fn assert_no_errors(gpu : WgpuRuntime) -> Unit raise {
  let errors = ok(gpu, "takeErrors", "{}")
  assert_eq(errors, @json.parse("{\"errors\":[]}"))
}

///|
const TRIANGLE_WGSL : String =
  #|@vertex
  #|fn vs(@builtin(vertex_index) index: u32) -> @builtin(position) vec4f {
  #|  let xy = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  #|  return vec4f(xy[index], 0.0, 1.0);
  #|}
  #|@fragment
  #|fn fs() -> @location(0) vec4f {
  #|  return vec4f(1.0, 0.0, 0.0, 1.0);
  #|}

///|
const COMPUTE_WGSL : String =
  #|struct Data { values: array<u32, 8> }
  #|@group(0) @binding(0) var<storage, read_write> data: Data;
  #|@compute @workgroup_size(8)
  #|fn main(@builtin(global_invocation_id) id: vec3u) {
  #|  data.values[id.x] = id.x * 3u + 1u;
  #|}

///|
fn pass_args(encoder : UInt32, view : UInt32) -> String {
  "{\"encoder\":\{encoder},\"colorAttachments\":[{\"view\":\{view},\"resolveTarget\":null,\"load\":\"clear\",\"store\":\"store\",\"clear\":[0,0,0,0]}],\"depthStencilAttachment\":null,\"label\":null,\"timestampWrites\":null,\"occlusionQuerySet\":null}"
}

///|
fn triangle_pipeline_args(
  layout : UInt32,
  shader : UInt32,
  format : String,
) -> String {
  "{\"label\":null,\"layout\":\{layout},\"vertexModule\":\{shader},\"vertexEntry\":null,\"fragmentModule\":\{shader},\"fragmentEntry\":null,\"targetFormat\":\"\{format}\",\"targets\":[{\"format\":\"\{format}\",\"blend\":null,\"writeMask\":15}],\"depthStencil\":null,\"multisample\":null,\"topology\":\"triangle-list\",\"stripIndexFormat\":null,\"cullMode\":null,\"frontFace\":null,\"unclippedDepth\":false,\"vertexBuffers\":[]}"
}

///|
/// The TypeGPU triangle frame (dispatch_wbtest's fixture) into `region`:
/// returns the pipeline so later frames can reuse it.
fn draw_triangle(
  gpu : WgpuRuntime,
  region : UInt32,
  width : Int32,
  height : Int32,
  format~ : String = "rgba8unorm",
  pipeline? : UInt32,
) -> UInt32 raise {
  let pipeline = match pipeline {
    Some(pipeline) => pipeline
    None => {
      let shader = handle_of(
        gpu,
        "createShader",
        "{\"label\":\"triangle\",\"code\":\{Json::string(TRIANGLE_WGSL).stringify()}}",
      )
      let layout = handle_of(
        gpu, "createPipelineLayout", "{\"label\":null,\"bindGroupLayouts\":[]}",
      )
      handle_of(
        gpu,
        "createRenderPipeline",
        triangle_pipeline_args(layout, shader, format),
      )
    }
  }
  let view = handle_of(gpu, "regionView", "{\"region\":\{region}}")
  let encoder = handle_of(gpu, "createEncoder", "{\"label\":\"frame\"}")
  let pass = number_of(ok(gpu, "beginPass", pass_args(encoder, view)), "pass")
  ok(
    gpu,
    "passCommands",
    "{\"target\":\"render\",\"encoder\":\{encoder},\"pass\":\{pass}}",
    bytes=stream([
      op(@gpu.OP_SET_VIEWPORT),
      0,
      0,
      width.to_double(),
      height.to_double(),
      0,
      1,
      op(@gpu.OP_SET_SCISSOR),
      0,
      0,
      width.to_double(),
      height.to_double(),
      op(@gpu.OP_SET_PIPELINE),
      pipeline.to_double(),
      op(@gpu.OP_DRAW),
      3,
      1,
      0,
      0,
      op(@gpu.OP_END),
    ]),
  )
  |> ignore
  let command_buffer = handle_of(
    gpu,
    "encoderFinish",
    "{\"encoder\":\{encoder}}",
  )
  ok(gpu, "submit", "{\"commandBuffers\":[\{command_buffer}]}") |> ignore
  pipeline
}

///|
test "the TypeGPU triangle frame renders into an offscreen region" {
  let gpu = headless()
  let region = ok(gpu, "createRegion", "{\"width\":64,\"height\":48}")
  assert_eq(
    region,
    @json.parse(
      "{\"handle\":2000000,\"width\":64,\"height\":48,\"pixelWidth\":64,\"pixelHeight\":48,\"format\":\"bgra8unorm\"}",
    ),
  )
  ok(
    gpu, "configureRegion", "{\"handle\":2000000,\"format\":\"rgba8unorm\",\"usage\":16,\"viewFormats\":[],\"alphaMode\":\"opaque\"}",
  )
  |> ignore
  draw_triangle(gpu, 2000000, 64, 48) |> ignore
  // Nothing reaches the queue before the frame boundary.
  assert_eq(ok(gpu, "deferredCount", ""), @json.parse("{\"deferred\":1}"))
  gpu.end_frame()
  assert_eq(ok(gpu, "deferredCount", ""), @json.parse("{\"deferred\":0}"))
  let rgba = bytes_of(gpu, "readRegionRgba", "{\"region\":2000000}")
  assert_eq(rgba.length(), 8 + 64 * 48 * 4)
  assert_eq(rgba[0:8].to_owned(), b"\x40\x00\x00\x00\x30\x00\x00\x00")
  let center = 8 + (24 * 64 + 32) * 4
  assert_eq(rgba[center:center + 4].to_owned(), b"\xff\x00\x00\xff")
  assert_eq(
    ok(gpu, "readRegionPixel", "{\"region\":2000000,\"x\":32,\"y\":24}"),
    @json.parse("{\"rgba\":[255,0,0,255]}"),
  )
  let done = ok(gpu, "submittedWorkDone", "{}")
  assert_eq(get(done, "flushed"), Some(Json::number(1)))
  assert_no_errors(gpu)
  ok(gpu, "destroyRegion", "{\"handle\":2000000}") |> ignore
  gpu.destroy()
}

///|
test "a bgra canvas reads back as rgba" {
  let gpu = headless()
  let region = number_of(
    ok(gpu, "createRegion", "{\"width\":16,\"height\":16}"),
    "handle",
  )
  ok(
    gpu,
    "configureRegion",
    "{\"handle\":\{region},\"format\":\"bgra8unorm\",\"usage\":16,\"viewFormats\":[],\"alphaMode\":\"premultiplied\"}",
  )
  |> ignore
  draw_triangle(gpu, region, 16, 16, format="bgra8unorm") |> ignore
  gpu.end_frame()
  let rgba = bytes_of(gpu, "readRegionRgba", "{\"region\":\{region}}")
  assert_eq(rgba[8:12].to_owned(), b"\xff\x00\x00\xff")
  // A texel comes back in the texture's own byte order.
  assert_eq(
    ok(gpu, "readRegionPixel", "{\"region\":\{region},\"x\":3,\"y\":3}"),
    @json.parse("{\"rgba\":[0,0,255,255]}"),
  )
  assert_no_errors(gpu)
  gpu.destroy()
}

///|
test "a compute pass writes a storage buffer that readBuffer returns" {
  let gpu = headless()
  let shader = handle_of(
    gpu,
    "createShader",
    "{\"code\":\{Json::string(COMPUTE_WGSL).stringify()}}",
  )
  let group_layout = handle_of(
    gpu, "createBindGroupLayout", "{\"label\":null,\"entries\":[{\"binding\":0,\"visibility\":4,\"buffer\":{\"type\":\"storage\",\"hasDynamicOffset\":false,\"minBindingSize\":null},\"hasDynamicOffset\":false,\"minBindingSize\":null}]}",
  )
  let layout = handle_of(
    gpu,
    "createPipelineLayout",
    "{\"label\":null,\"bindGroupLayouts\":[\{group_layout}]}",
  )
  let pipeline = handle_of(
    gpu,
    "createComputePipeline",
    "{\"label\":null,\"layout\":\{layout},\"compute\":{\"module\":\{shader},\"entryPoint\":null}}",
  )
  // STORAGE | COPY_DST | COPY_SRC
  let storage = handle_of(gpu, "createBuffer", "{\"size\":32,\"usage\":140}")
  let group = handle_of(
    gpu,
    "createBindGroup",
    "{\"label\":null,\"layout\":\{group_layout},\"entries\":[{\"binding\":0,\"resource\":{\"buffer\":\{storage},\"offset\":0,\"size\":null}}]}",
  )
  let encoder = handle_of(gpu, "createEncoder", "{}")
  let pass = number_of(
    ok(
      gpu,
      "beginComputePass",
      "{\"encoder\":\{encoder},\"label\":null,\"timestampWrites\":null}",
    ),
    "pass",
  )
  ok(
    gpu,
    "passCommands",
    "{\"target\":\"compute\",\"encoder\":\{encoder},\"pass\":\{pass}}",
    bytes=stream([
      op(@gpu.OP_SET_PIPELINE),
      pipeline.to_double(),
      op(@gpu.OP_SET_BIND_GROUP),
      0,
      group.to_double(),
      0,
      op(@gpu.OP_DISPATCH),
      1,
      1,
      1,
      op(@gpu.OP_END),
    ]),
  )
  |> ignore
  let command_buffer = handle_of(
    gpu,
    "encoderFinish",
    "{\"encoder\":\{encoder}}",
  )
  ok(gpu, "submit", "{\"commandBuffers\":[\{command_buffer}]}") |> ignore
  gpu.end_frame()
  let data = bytes_of(
    gpu,
    "readBuffer",
    "{\"handle\":\{storage},\"offset\":0,\"size\":32}",
  )
  assert_eq(data.length(), 32)
  for i in 0..<8 {
    let value = data[i * 4].to_uint() | (data[i * 4 + 1].to_uint() << 8)
    assert_eq(value, (i * 3 + 1).reinterpret_as_uint())
  }
  // An unaligned range is staged aligned and sliced back.
  assert_eq(
    bytes_of(
      gpu,
      "readBuffer",
      "{\"handle\":\{storage},\"offset\":4,\"size\":5}",
    ),
    b"\x04\x00\x00\x00\x07",
  )
  assert_no_errors(gpu)
  gpu.destroy()
}

///|
test "a WGSL error rides along as __gpuError and in compilation info" {
  let gpu = headless()
  let code = "@compute @workgroup_size(1)\nfn main() {\n  let x : u32 = undefined_symbol;\n}\n"
  let reply = call(
    gpu,
    "createShader",
    "{\"code\":\{Json::string(code).stringify()}}",
  )
  let shader = number_of(reply, "handle")
  match get(reply, "__gpuError") {
    Some(error) => {
      assert_eq(get(error, "type"), Some(Json::string("validation")))
      match get(error, "message") {
        Some(String(message)) => {
          assert_true(message.has_prefix("gpu.createShader: "))
          assert_true(message.contains("undefined_symbol"))
        }
        _ => fail("no message")
      }
    }
    None => fail("no __gpuError: \{reply.stringify()}")
  }
  let info = ok(gpu, "shaderCompilationInfo", "{\"module\":\{shader}}")
  match get(info, "messages") {
    Some(Array([message])) => {
      assert_eq(get(message, "type"), Some(Json::string("error")))
      assert_eq(get(message, "lineNum"), Some(Json::number(3)))
      assert_eq(get(message, "linePos"), Some(Json::number(17)))
      assert_true(get(message, "length") is Some(Number(n, ..)) && n > 0)
    }
    _ => fail("compilation info: \{info.stringify()}")
  }
  // A clean module reports no messages and no error.
  let clean = handle_of(
    gpu,
    "createShader",
    "{\"code\":\{Json::string(COMPUTE_WGSL).stringify()}}",
  )
  assert_eq(
    ok(gpu, "shaderCompilationInfo", "{\"module\":\{clean}}"),
    @json.parse("{\"messages\":[]}"),
  )
  // A device-side validation failure past gpu's own checks: a
  // pipeline whose entry point does not exist in the module.
  let layout = handle_of(
    gpu, "createPipelineLayout", "{\"label\":null,\"bindGroupLayouts\":[]}",
  )
  let bad = call(
    gpu,
    "createComputePipeline",
    "{\"label\":null,\"layout\":\{layout},\"compute\":{\"module\":\{shader},\"entryPoint\":\"main\"}}",
  )
  assert_true(get(bad, "handle") is Some(_))
  assert_true(
    get(bad, "__gpuError") is Some(error) &&
    get(error, "type") == Some(Json::string("validation")),
  )
  gpu.destroy()
}

///|
test "mapReadBegin answers pending until the copy lands, then the bytes" {
  let gpu = headless()
  // MAP_READ | COPY_DST: the native buffer is COPY_SRC | COPY_DST.
  let buffer = handle_of(gpu, "createBuffer", "{\"size\":16,\"usage\":9}")
  ok(
    gpu,
    "writeBuffer",
    "{\"handle\":\{buffer},\"offset\":4}",
    bytes=b"\x01\x02\x03\x04\x05\x06\x07\x08",
  )
  |> ignore
  let id = number_of(
    ok(gpu, "mapReadBegin", "{\"handle\":\{buffer},\"offset\":5,\"size\":6}"),
    "id",
  )
  let mut polls = 0
  let mut pending = 0
  let mut ready : Bytes? = None
  while ready is None && polls < 100000 {
    match gpu.dispatch("mapReadPoll", "{\"id\":\{id}}", b"") {
      Str(text) => {
        assert_eq(text, "{\"pending\":true}")
        pending += 1
      }
      Bytes(data) => ready = Some(data)
    }
    polls += 1
  }
  assert_eq(ready, Some(b"\x02\x03\x04\x05\x06\x07"))
  // The map is consumed by the poll that returned it.
  match gpu.dispatch("mapReadPoll", "{\"id\":\{id}}", b"") {
    Str(text) => assert_true(text.contains("unknown pending map handle"))
    Bytes(_) => fail("a finished map answered twice")
  }
  ignore(pending)
  assert_no_errors(gpu)
  gpu.destroy()
}

///|
test "a Readback node gets its pixels after the frame" {
  let host = {
    node: 3,
    source: Some(@gpu.Readback),
    size: (8, 8),
    presented: [],
  }
  let gpu = WgpuRuntime::new(host)
  let region = number_of(
    ok(gpu, "createRegion", "{\"width\":8,\"height\":8,\"nodeId\":3}"),
    "handle",
  )
  draw_triangle(gpu, region, 8, 8, format="bgra8unorm") |> ignore
  gpu.end_frame()
  assert_no_errors(gpu)
  assert_eq(host.presented.length(), 1)
  let (node, width, height, rgba) = host.presented[0]
  assert_eq((node, width, height, rgba.length()), (3, 8, 8, 256))
  assert_eq(rgba[0:4].to_owned(), b"\xff\x00\x00\xff")
  // An idle frame presents nothing.
  gpu.end_frame()
  assert_eq(host.presented.length(), 1)
  gpu.destroy()
}

///|
test "Metal prefers bgra8unorm: probe facts and new regions report it" {
  let gpu = headless()
  let facts = ok(gpu, "probe", "{\"facts\":true}")
  assert_eq(get(facts, "backend"), Some(Json::string("metal")))
  assert_eq(get(facts, "format"), Some(Json::string("bgra8unorm")))
  let region = ok(gpu, "createRegion", "{\"width\":4,\"height\":4}")
  assert_eq(get(region, "format"), Some(Json::string("bgra8unorm")))
  gpu.destroy()
}

///|
test "probe facts list the WGSL language features the instance reports" {
  let gpu = headless()
  let facts = ok(gpu, "probe", "{\"facts\":true}")
  // naga 30 implements all of them but unrestricted_pointer_parameters.
  assert_eq(
    get(facts, "wgslLanguageFeatures"),
    Some(
      @json.parse(
        "[\"readonly_and_readwrite_storage_textures\",\"packed_4x8_integer_dot_product\",\"pointer_composite_access\"]",
      ),
    ),
  )
  gpu.destroy()
}

///|
test "HGP1 submitFrameBatch renders the exact same triangle pixel as multi-hop Gpu.dispatch" {
  let gpu = headless()
  let region_a = handle_of(gpu, "createRegion", "{\"width\":64,\"height\":48}")
  let region_b = handle_of(gpu, "createRegion", "{\"width\":64,\"height\":48}")
  for reg in [region_a, region_b] {
    ok(
      gpu,
      "configureRegion",
      "{\"handle\":\{reg},\"format\":\"rgba8unorm\",\"usage\":16,\"viewFormats\":[],\"alphaMode\":\"opaque\"}",
    )
    |> ignore
  }
  let pipeline = draw_triangle(gpu, region_a, 64, 48)
  let wire = @gpu.encode_frame_batch({
    version: @gpu.HGP1_VERSION,
    ops: [
      AcquireRegionView(view_slot_id=0U, region_id=region_b, label=""),
      BeginRenderPass(
        encoder_id=1U,
        pass_id=1U,
        color_attachments=[
          {
            view: SurfaceViewSlot(0U),
            resolve_target: None,
            load_op: @gpu.LoadOp::Clear,
            store_op: @gpu.StoreOp::Store,
            clear_r: 0.0,
            clear_g: 0.0,
            clear_b: 0.0,
            clear_a: 0.0,
          },
        ],
        depth_stencil=None,
      ),
      PassCommands(
        pass_id=1U,
        words=@gpu.encode_batch_pass_commands([
          SetViewport(
            x=0.0,
            y=0.0,
            width=64.0,
            height=48.0,
            min_depth=0.0,
            max_depth=1.0,
          ),
          SetScissorRect(x=0U, y=0U, width=64U, height=48U),
          SetPipeline(pipeline_id=pipeline),
          Draw(
            vertex_count=3U,
            instance_count=1U,
            first_vertex=0U,
            first_instance=0U,
          ),
          End,
        ]),
      ),
      EndPassAndFinish(encoder_id=1U, pass_id=1U, command_buffer_id=101U),
      QueueSubmit(command_buffer_ids=[101U], present_region_ids=[region_b]),
    ],
  })
  let reply = ok(gpu, "submitFrameBatch", "{}", bytes=wire)
  assert_eq(get(reply, "ops"), Some(Json::number(5)))
  gpu.end_frame()
  assert_no_errors(gpu)
  let rgba_a = bytes_of(gpu, "readRegionRgba", "{\"region\":\{region_a}}")
  let rgba_b = bytes_of(gpu, "readRegionRgba", "{\"region\":\{region_b}}")
  assert_eq(rgba_texel(rgba_a, 64, 32, 24), b"\xff\x00\x00\xff")
  assert_eq(rgba_b, rgba_a)
  gpu.destroy()
}

///|
test "0.5.0 WgpuRuntime::headless, staging buffer pool reuse, resource release, and fast pixel conversion" {
  let rt = WgpuRuntime::headless()
  defer rt.destroy()
  let exec = rt.executor()
  let ctx = rt.context()
  let dev = ctx.device()

  // Staging pool reuse across repeated read_buffer + read_async_bytes calls.
  let buf = dev.create_buffer_init(
    @gpu.u32_array_to_bytes([10U, 20U, 30U, 40U])[:],
    usage=@gpu.BUFFER_USAGE_STORAGE | @gpu.BUFFER_USAGE_COPY_SRC,
  )
  defer buf.destroy()
  for _i = 0; _i < 10; _i = _i + 1 {
    let bytes = buf.read()
    assert_eq(@gpu.bytes_to_u32_array(bytes[:]), [10U, 20U, 30U, 40U])
  }
  // Pool holds 1 reused 256-byte staging buffer instead of leaking or thrashing 10 buffers.
  assert_eq(exec.staging_pool.length(), 1)

  // Async readback also recycles staging buffer immediately in map_read_poll.
  let pending = buf.read_async()
  let mut got : Bytes? = None
  for _i = 0; _i < 100000 && got is None; _i = _i + 1 {
    match pending.poll() {
      Ready(b) => got = Some(b)
      Failed => fail("async read failed")
      Pending => dev.poll()
    }
  }
  assert_eq(@gpu.bytes_to_u32_array(got.unwrap()[:]), [10U, 20U, 30U, 40U])
  assert_eq(exec.staging_pool.length(), 1)
  pending.cancel()

  // Explicit .release() empties all 7 native resource maps.
  let shader = dev.create_shader_module(
    (
      #|@group(0) @binding(0) var<storage, read_write> data: array<u32, 4>;
      #|@compute @workgroup_size(4)
      #|fn main(@builtin(global_invocation_id) id: vec3u) {
      #|  data[id.x] = data[id.x] + 1u;
      #|}
    ),
  )
  let sampler = dev.create_sampler()
  let cp = dev.create_compute_pipeline(shader, entry_point="main")
  let bgl = cp.get_bind_group_layout(0U)
  let pl = dev.create_pipeline_layout([bgl])
  let bg = dev.create_bind_group(bgl, [
    { binding: 0U, resource: buf.as_binding(), },
  ])
  assert_eq(exec.shaders.length(), 1)
  assert_eq(exec.samplers.length(), 1)
  assert_eq(exec.compute_pipelines.length(), 1)
  assert_eq(exec.bind_group_layouts.length(), 1)
  assert_eq(exec.pipeline_layouts.length(), 1)
  assert_eq(exec.bind_groups.length(), 1)

  bg.release()
  pl.release()
  bgl.release()
  cp.release()
  sampler.release()
  shader.release()
  assert_eq(exec.shaders.length(), 0)
  assert_eq(exec.samplers.length(), 0)
  assert_eq(exec.compute_pipelines.length(), 0)
  assert_eq(exec.bind_group_layouts.length(), 0)
  assert_eq(exec.pipeline_layouts.length(), 0)
  assert_eq(exec.bind_groups.length(), 0)

  // Fast integer binary16 -> unorm8 edge cases + O(1) RGBA8 zero-copy fast path.
  let rgba_src = b"\x11\x22\x33\x44\x55\x66\x77\x88"
  let rgba_out = to_rgba8(
    @gpu.TextureFormat::RGBA8Unorm,
    rgba_src,
    2U,
    1U,
    false,
  )
  assert_eq(rgba_out, rgba_src)

  // binary16 values: 0.0 (0x0000), 0.25 (0x3400), 0.5 (0x3800), 0.75 (0x3A00),
  // 1.0 (0x3C00), 2.0 (0x4000 -> clamped 255), -1.0 (0xBC00 -> 0), NaN (0x7E00 -> 0).
  let f16_texels = b"\x00\x00\x00\x34\x00\x38\x00\x3a\x00\x3c\x00\x40\x00\xbc\x00\x7e"
  let f16_rgba = to_rgba8(
    @gpu.TextureFormat::RGBA16Float,
    f16_texels,
    2U,
    1U,
    false,
  )
  assert_eq(f16_rgba, b"\x00\x40\x80\xbf\xff\xff\x00\x00")
}
