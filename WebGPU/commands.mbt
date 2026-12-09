///|
/// - **Overlay**: sum-view
/// The `passCommands` stream. A command is its opcode followed by its
/// operands; every value is an f64 in the host's byte order (the guest writes
/// a JS `Float64Array`). Opcodes match `OP_*` in webgpu/src/webgpu.ts and
/// webgpu/src/queries.ts.
pub const OP_SET_PIPELINE : UInt32 = 1

///|
pub const OP_SET_BIND_GROUP : UInt32 = 2

///|
pub const OP_SET_VERTEX_BUFFER : UInt32 = 3

///|
pub const OP_SET_INDEX_BUFFER : UInt32 = 4

///|
pub const OP_DRAW : UInt32 = 5

///|
pub const OP_DRAW_INDEXED : UInt32 = 6

///|
pub const OP_DRAW_INDIRECT : UInt32 = 7

///|
pub const OP_SET_VIEWPORT : UInt32 = 8

///|
pub const OP_SET_SCISSOR : UInt32 = 9

///|
pub const OP_SET_BLEND_CONSTANT : UInt32 = 10

///|
pub const OP_SET_STENCIL_REFERENCE : UInt32 = 11

///|
pub const OP_EXECUTE_BUNDLES : UInt32 = 12

///|
pub const OP_DISPATCH : UInt32 = 13

///|
pub const OP_DISPATCH_INDIRECT : UInt32 = 14

///|
pub const OP_END : UInt32 = 15

///|
pub const OP_PUSH_DEBUG_GROUP : UInt32 = 16

///|
pub const OP_POP_DEBUG_GROUP : UInt32 = 17

///|
pub const OP_INSERT_DEBUG_MARKER : UInt32 = 18

///|
pub const OP_BEGIN_OCCLUSION_QUERY : UInt32 = 19

///|
pub const OP_END_OCCLUSION_QUERY : UInt32 = 20

///|
const NOT_AN_OPCODE : UInt32 = 0xffffffff

///|
/// The WebGPU method an opcode stands for, or `"unknown"`.
pub fn op_name(code : UInt32) -> String {
  match code {
    OP_SET_PIPELINE => "setPipeline"
    OP_SET_BIND_GROUP => "setBindGroup"
    OP_SET_VERTEX_BUFFER => "setVertexBuffer"
    OP_SET_INDEX_BUFFER => "setIndexBuffer"
    OP_DRAW => "draw"
    OP_DRAW_INDEXED => "drawIndexed"
    OP_DRAW_INDIRECT => "drawIndirect"
    OP_SET_VIEWPORT => "setViewport"
    OP_SET_SCISSOR => "setScissorRect"
    OP_SET_BLEND_CONSTANT => "setBlendConstant"
    OP_SET_STENCIL_REFERENCE => "setStencilReference"
    OP_EXECUTE_BUNDLES => "executeBundles"
    OP_DISPATCH => "dispatchWorkgroups"
    OP_DISPATCH_INDIRECT => "dispatchWorkgroupsIndirect"
    OP_END => "end"
    OP_PUSH_DEBUG_GROUP => "pushDebugGroup"
    OP_POP_DEBUG_GROUP => "popDebugGroup"
    OP_INSERT_DEBUG_MARKER => "insertDebugMarker"
    OP_BEGIN_OCCLUSION_QUERY => "beginOcclusionQuery"
    OP_END_OCCLUSION_QUERY => "endOcclusionQuery"
    _ => "unknown"
  }
}

///|
/// The opcode an f64 names, or `NOT_AN_OPCODE`.
fn op_code(value : Double) -> UInt32 {
  if value == value.floor() && value >= 0.0 && value <= 255.0 {
    value.to_uint()
  } else {
    NOT_AN_OPCODE
  }
}

///|
/// Which recorder a stream feeds.
#derive(Eq, Debug)
pub(all) enum StreamTarget {
  Render(encoder~ : UInt32, pass~ : UInt32)
  Compute(encoder~ : UInt32, pass~ : UInt32)
  Bundle(UInt32)
  /// Debug markers recorded on the command encoder, outside a pass.
  Encoder(UInt32)
}

///|
fn StreamTarget::kind(self : StreamTarget) -> String {
  match self {
    Render(..) => "render pass"
    Compute(..) => "compute pass"
    Bundle(_) => "render bundle"
    Encoder(_) => "command encoder"
  }
}

///|
fn StreamTarget::refuses(self : StreamTarget, code : UInt32) -> GpuError {
  GpuError("\{op_name(code)} is not a \{self.kind()} command")
}

///|
fn decode_stream_target(args : Json) -> StreamTarget raise GpuError {
  match string_field(args, "target") {
    "render" => {
      let encoder = u32_field(args, "encoder")
      Render(encoder~, pass=u32_field(args, "pass"))
    }
    "compute" => {
      let encoder = u32_field(args, "encoder")
      Compute(encoder~, pass=u32_field(args, "pass"))
    }
    "bundle" => Bundle(u32_field(args, "bundle"))
    "encoder" => Encoder(u32_field(args, "encoder"))
    other => fail("unknown command stream target \{other}")
  }
}

///|
/// One decoded command. Marker text is resolved from `debugMarkers`.
#derive(Eq, Debug)
pub(all) enum PassCommand {
  SetPipeline(UInt32)
  SetBindGroup(
    index~ : UInt32,
    group~ : UInt32,
    dynamic_offsets~ : Array[UInt32],
  )
  /// `size: None` binds to the end of the buffer (the guest writes -1).
  SetVertexBuffer(
    slot~ : UInt32,
    buffer~ : UInt32,
    offset~ : UInt64,
    size~ : UInt64?,
  )
  SetIndexBuffer(
    buffer~ : UInt32,
    format~ : IndexFormat,
    offset~ : UInt64,
    size~ : UInt64?,
  )
  Draw(
    vertex_count~ : UInt32,
    instance_count~ : UInt32,
    first_vertex~ : UInt32,
    first_instance~ : UInt32,
  )
  DrawIndexed(
    index_count~ : UInt32,
    instance_count~ : UInt32,
    first_index~ : UInt32,
    base_vertex~ : Int32,
    first_instance~ : UInt32,
  )
  DrawIndirect(buffer~ : UInt32, offset~ : UInt64, indexed~ : Bool)
  SetViewport(
    x~ : Float,
    y~ : Float,
    width~ : Float,
    height~ : Float,
    min_depth~ : Float,
    max_depth~ : Float,
  )
  SetScissorRect(x~ : UInt32, y~ : UInt32, width~ : UInt32, height~ : UInt32)
  SetBlendConstant(Color)
  SetStencilReference(UInt32)
  ExecuteBundles(Array[UInt32])
  DispatchWorkgroups(x~ : UInt32, y~ : UInt32, z~ : UInt32)
  DispatchWorkgroupsIndirect(buffer~ : UInt32, offset~ : UInt64)
  PushDebugGroup(String)
  PopDebugGroup
  InsertDebugMarker(String)
  BeginOcclusionQuery(UInt32)
  EndOcclusionQuery
  End
}

///|
/// Reads a stream word by word. The strict readers match webgpu.rs
/// `u32_field` / `number_field` (missing or non-integral is an error); the
/// `_or` readers match the JSON ops' `as_u64().unwrap_or(default)`.
pub struct CommandReader {
  bytes : BytesView
  mut at : Int32
  markers : Array[String]?
}

///|
pub fn CommandReader::new(
  bytes : BytesView,
  markers~ : Array[String]? = None,
) -> CommandReader raise GpuError {
  if !(bytes.length() % 8 == 0) {
    raise GpuError("command stream is \{bytes.length()} bytes, not whole f64s")
  }
  { bytes, at: 0, markers, }
}

///|
fn CommandReader::remaining(self : CommandReader) -> Int32 {
  (self.bytes.length() - self.at) / 8
}

///|
fn CommandReader::next(self : CommandReader) -> Double? {
  if self.at + 8 > self.bytes.length() {
    return None
  }
  let value = read_f64_le(self.bytes, self.at)
  self.at += 8
  Some(value)
}

///|
fn read_f64_le(bytes : BytesView, at : Int32) -> Double {
  let mut bits = 0UL
  for i in 0..<8 {
    bits = bits | (bytes[at + i].to_uint64() << (8 * i))
  }
  bits.reinterpret_as_double()
}

///|
fn whole(value : Double) -> UInt64? {
  if value == value.floor() && value >= 0.0 && value <= MAX_SAFE {
    Some(value.to_uint64())
  } else {
    None
  }
}

///|
fn CommandReader::value(
  self : CommandReader,
  what : String,
) -> Double raise GpuError {
  match self.next() {
    Some(value) => value
    None => fail("missing \{what} (stream truncated)")
  }
}

///|
fn CommandReader::u32(
  self : CommandReader,
  what : String,
) -> UInt32 raise GpuError {
  match whole(self.value(what)) {
    Some(n) => n.to_uint()
    None => fail("missing \{what}")
  }
}

///|
fn CommandReader::u32_or(self : CommandReader, default : UInt32) -> UInt32 {
  match self.next().bind(whole) {
    Some(n) => n.to_uint()
    None => default
  }
}

///|
fn CommandReader::i32_or(self : CommandReader, default : Int32) -> Int32 {
  match self.next() {
    Some(value) if value == value.floor() && value.abs() <= MAX_SAFE =>
      value.to_int64().to_int()
    _ => default
  }
}

///|
fn CommandReader::u64_or(self : CommandReader, default : UInt64) -> UInt64 {
  self.next().bind(whole).unwrap_or(default)
}

///|
/// `null` in the JSON form; the guest writes -1.
fn CommandReader::optional_u64(self : CommandReader) -> UInt64? {
  self.next().bind(whole)
}

///|
fn CommandReader::f32(
  self : CommandReader,
  what : String,
) -> Float raise GpuError {
  let value = self.value(what)
  if value.is_nan() || value.is_inf() {
    fail("missing \{what}")
  } else {
    Float::from_double(value)
  }
}

///|
fn CommandReader::f64_or(self : CommandReader, default : Double) -> Double {
  match self.next() {
    Some(value) if !(value.is_nan() || value.is_inf()) => value
    _ => default
  }
}

///|
/// A count followed by that many u32s.
fn CommandReader::u32_list(
  self : CommandReader,
  what : String,
) -> Array[UInt32] raise GpuError {
  let count = self.u32(what)
  if !(count.reinterpret_as_int() >= 0 &&
    count.reinterpret_as_int() <= self.remaining()) {
    raise GpuError("\{what} has \{count} entries but the stream ends first")
  }
  let out = []
  for _ in 0..<count.reinterpret_as_int() {
    match whole(self.value(what)) {
      Some(n) => out.push(n.to_uint())
      None => fail("\{what} entries must be numbers")
    }
  }
  out
}

///|
fn CommandReader::marker_text(
  self : CommandReader,
  index : UInt32,
) -> String raise GpuError {
  match self.markers {
    None => fail("debug marker command without a marker table")
    Some(markers) =>
      match markers.get(index.reinterpret_as_int()) {
        Some(text) if index.reinterpret_as_int() >= 0 => text
        _ => fail("debug marker \{index} is missing from the command stream")
      }
  }
}

///|
/// The next command: `None` at the end of the stream, otherwise the opcode
/// (for error context) and the decoded command, or the error that decoding
/// raised. Operands are read in the order the guest writes them, then the
/// target is checked, as webgpu.rs `pass_command` did.
pub fn CommandReader::next_command(
  self : CommandReader,
  target : StreamTarget,
) -> (UInt32, Result[PassCommand, GpuError])? {
  guard self.next() is Some(word) else { return None }
  let code = op_code(word)
  Some((code, Ok(decode_one(self, target, code)) catch { e => Err(e) }))
}

///|
fn decode_one(
  r : CommandReader,
  target : StreamTarget,
  code : UInt32,
) -> PassCommand raise GpuError {
  match code {
    OP_SET_PIPELINE => {
      let pipeline = r.u32("pipeline")
      if target is Encoder(_) {
        raise target.refuses(code)
      }
      SetPipeline(pipeline)
    }
    OP_SET_BIND_GROUP => {
      let index = r.u32("index")
      let group = r.u32("group")
      let dynamic_offsets = r.u32_list("dynamicOffsets")
      if target is Encoder(_) {
        raise target.refuses(code)
      }
      SetBindGroup(index~, group~, dynamic_offsets~)
    }
    OP_SET_VERTEX_BUFFER => {
      let slot = r.u32("slot")
      let buffer = r.u32("buffer")
      let offset = r.u64_or(0)
      let size = r.optional_u64()
      if target is (Compute(..) | Encoder(_)) {
        raise target.refuses(code)
      }
      SetVertexBuffer(slot~, buffer~, offset~, size~)
    }
    OP_SET_INDEX_BUFFER => {
      let buffer = r.u32("buffer")
      let format_code = r.value("format")
      let format : IndexFormat = if format_code == 0.0 {
        Uint16
      } else if format_code == 1.0 {
        Uint32
      } else {
        fail("unsupported index format code \{format_code}")
      }
      let offset = r.u64_or(0)
      let size = r.optional_u64()
      if target is (Compute(..) | Encoder(_)) {
        raise target.refuses(code)
      }
      SetIndexBuffer(buffer~, format~, offset~, size~)
    }
    OP_DRAW => {
      let vertex_count = r.u32("vertexCount")
      let instance_count = r.u32_or(1)
      let first_vertex = r.u32_or(0)
      let first_instance = r.u32_or(0)
      if target is (Compute(..) | Encoder(_)) {
        raise target.refuses(code)
      }
      Draw(vertex_count~, instance_count~, first_vertex~, first_instance~)
    }
    OP_DRAW_INDEXED => {
      let index_count = r.u32("indexCount")
      let instance_count = r.u32_or(1)
      let first_index = r.u32_or(0)
      let base_vertex = r.i32_or(0)
      let first_instance = r.u32_or(0)
      if target is (Compute(..) | Encoder(_)) {
        raise target.refuses(code)
      }
      DrawIndexed(
        index_count~,
        instance_count~,
        first_index~,
        base_vertex~,
        first_instance~,
      )
    }
    OP_DRAW_INDIRECT => {
      let buffer = r.u32("buffer")
      let offset = r.u64_or(0)
      let indexed = r.value("indexed") != 0.0
      if target is (Compute(..) | Encoder(_)) {
        raise target.refuses(code)
      }
      DrawIndirect(buffer~, offset~, indexed~)
    }
    OP_SET_VIEWPORT => {
      let x = r.f32("x")
      let y = r.f32("y")
      let width = r.f32("width")
      let height = r.f32("height")
      let min_depth = r.f32("minDepth")
      let max_depth = r.f32("maxDepth")
      if !(target is Render(..)) {
        raise target.refuses(code)
      }
      SetViewport(x~, y~, width~, height~, min_depth~, max_depth~)
    }
    OP_SET_SCISSOR => {
      let x = r.u32("x")
      let y = r.u32("y")
      let width = r.u32("width")
      let height = r.u32("height")
      if !(target is Render(..)) {
        raise target.refuses(code)
      }
      SetScissorRect(x~, y~, width~, height~)
    }
    OP_SET_BLEND_CONSTANT => {
      let red = r.f64_or(0.0)
      let green = r.f64_or(0.0)
      let blue = r.f64_or(0.0)
      let alpha = r.f64_or(0.0)
      if !(target is Render(..)) {
        raise target.refuses(code)
      }
      SetBlendConstant({ r: red, g: green, b: blue, a: alpha, })
    }
    OP_SET_STENCIL_REFERENCE => {
      let reference = r.u32("reference")
      if !(target is Render(..)) {
        raise target.refuses(code)
      }
      SetStencilReference(reference)
    }
    OP_EXECUTE_BUNDLES => {
      let bundles = r.u32_list("bundles")
      if !(target is Render(..)) {
        raise target.refuses(code)
      }
      ExecuteBundles(bundles)
    }
    OP_DISPATCH => {
      let x = r.u32("workgroupsX")
      let y = r.u32("workgroupsY")
      let z = r.u32("workgroupsZ")
      if !(target is Compute(..)) {
        raise target.refuses(code)
      }
      DispatchWorkgroups(x~, y~, z~)
    }
    OP_DISPATCH_INDIRECT => {
      let buffer = r.u32("buffer")
      let offset = r.u64_or(0)
      if !(target is Compute(..)) {
        raise target.refuses(code)
      }
      DispatchWorkgroupsIndirect(buffer~, offset~)
    }
    OP_END => {
      if target is Encoder(_) {
        raise target.refuses(code)
      }
      End
    }
    OP_PUSH_DEBUG_GROUP => {
      let index = r.u32("marker")
      PushDebugGroup(r.marker_text(index))
    }
    OP_POP_DEBUG_GROUP => PopDebugGroup
    OP_INSERT_DEBUG_MARKER => {
      let index = r.u32("marker")
      InsertDebugMarker(r.marker_text(index))
    }
    OP_BEGIN_OCCLUSION_QUERY => {
      let index = r.u32("queryIndex")
      if !(target is Render(..)) {
        fail("occlusion queries belong to a render pass")
      }
      BeginOcclusionQuery(index)
    }
    OP_END_OCCLUSION_QUERY => {
      if !(target is Render(..)) {
        fail("occlusion queries belong to a render pass")
      }
      EndOcclusionQuery
    }
    _ => fail("unknown opcode")
  }
}

///|
/// webgpu.rs error context for command `index`: `command 3 (draw): ...`.
fn command_error(index : Int32, code : UInt32, error : GpuError) -> GpuError {
  GpuError("command \{index} (\{op_name(code)}): \{error.message()}")
}

///|
/// Decode a whole stream without applying it. A command after `End` is an
/// error, as is any command that fails to decode; the message names it.
pub fn decode_pass_commands(
  target : StreamTarget,
  bytes : BytesView,
  markers~ : Array[String]? = None,
) -> Array[PassCommand] raise GpuError {
  let reader = CommandReader::new(bytes, markers~)
  let out = []
  let mut ended = false
  let mut index = 0
  while reader.next_command(target) is Some((code, decoded)) {
    if ended {
      raise GpuError("command \{index} follows the end of the stream")
    }
    match decoded {
      Ok(command) => {
        if command is End {
          ended = true
        }
        out.push(command)
      }
      Err(error) => raise command_error(index, code, error)
    }
    index += 1
  }
  out
}
