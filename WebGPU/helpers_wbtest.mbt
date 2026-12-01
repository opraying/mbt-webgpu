///|
/// A `passCommands` / `writeBuffers` stream as the guest's Float64Array
/// writes it (little-endian f64 words).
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
  state : GpuState,
  gpu : FakeExecutor,
  name : String,
  args : String,
  bytes~ : Bytes = b"",
) -> Json raise {
  match dispatch(state, gpu, name, args, bytes) {
    Str(text) => @json.parse(text)
    Bytes(_) => fail("\{name} answered bytes")
  }
}

///|
/// The reply of an op that must succeed.
fn ok(
  state : GpuState,
  gpu : FakeExecutor,
  name : String,
  args : String,
  bytes~ : Bytes = b"",
) -> Json raise {
  let reply = call(state, gpu, name, args, bytes~)
  if get(reply, "__error") is Some(error) {
    fail("\{name} failed: \{error.stringify()}")
  }
  reply
}

///|
fn handle_of(
  state : GpuState,
  gpu : FakeExecutor,
  name : String,
  args : String,
  bytes~ : Bytes = b"",
) -> UInt32 raise {
  number_of(ok(state, gpu, name, args, bytes~), "handle")
}

///|
fn number_of(reply : Json, key : String) -> UInt32 raise {
  match get(reply, key) {
    Some(Number(n, ..)) => n.to_uint()
    _ => fail("reply has no number \{key}: \{reply.stringify()}")
  }
}

///|
/// The `__error` message of an op that must fail.
fn error_of(
  state : GpuState,
  gpu : FakeExecutor,
  name : String,
  args : String,
  bytes~ : Bytes = b"",
) -> String raise {
  match get(call(state, gpu, name, args, bytes~), "__error") {
    Some(String(message)) => message
    other =>
      fail(
        "\{name} did not fail: \{other.map(fn(j) { j.stringify() }).unwrap_or("")}",
      )
  }
}

///|
fn assert_has(text : String, part : String) -> Unit raise {
  if !text.contains(part) {
    fail("expected \"\{part}\" in \"\{text}\"")
  }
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
/// The `beginPass` args webgpu.ts sends for one cleared color attachment.
fn pass_args(encoder : UInt32, view : UInt32) -> String {
  "{\"encoder\":\{encoder},\"colorAttachments\":[{\"view\":\{view},\"resolveTarget\":null,\"load\":\"clear\",\"store\":\"store\",\"clear\":[0,0,0,0]}],\"depthStencilAttachment\":null,\"label\":null,\"timestampWrites\":null,\"occlusionQuerySet\":null}"
}

///|
/// The `createRenderPipeline` args webgpu.ts builds for TypeGPU's triangle:
/// no entry points named, one rgba8unorm target.
fn triangle_pipeline_args(layout : UInt32, shader : UInt32) -> String {
  "{\"label\":null,\"layout\":\{layout},\"vertexModule\":\{shader},\"vertexEntry\":null,\"fragmentModule\":\{shader},\"fragmentEntry\":null,\"targetFormat\":\"rgba8unorm\",\"targets\":[{\"format\":\"rgba8unorm\",\"blend\":null,\"writeMask\":15}],\"depthStencil\":null,\"multisample\":null,\"topology\":\"triangle-list\",\"stripIndexFormat\":null,\"cullMode\":null,\"frontFace\":null,\"unclippedDepth\":false,\"vertexBuffers\":[]}"
}

///|
fn[T] attempt(f : () -> T raise GpuError) -> Result[T, String] {
  Ok(f()) catch {
    error => Err(error.message())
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
