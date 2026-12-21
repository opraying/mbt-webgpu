///|
/// - **Overlay**: builder-values
/// Canonical `"HGP1"` little-endian binary WebGPU frame pass batching codec & executor
/// (`supported_targets = "native+js"`, zero FFI).

///|
pub const HGP1_MAGIC_0 : Byte = b'H'

///|
pub const HGP1_MAGIC_1 : Byte = b'G'

///|
pub const HGP1_MAGIC_2 : Byte = b'P'

///|
pub const HGP1_MAGIC_3 : Byte = b'1'

///|
pub const HGP1_VERSION : UInt32 = 1U

///|
/// Frame operation tag bytes.
pub const HGP1_TAG_WRITE_BUFFER : Byte = b'\x01'

///|
pub const HGP1_TAG_ACQUIRE_REGION_VIEW : Byte = b'\x02'

///|
pub const HGP1_TAG_BEGIN_RENDER_PASS : Byte = b'\x03'

///|
pub const HGP1_TAG_PASS_COMMANDS : Byte = b'\x04'

///|
pub const HGP1_TAG_BEGIN_COMPUTE_PASS : Byte = b'\x05'

///|
pub const HGP1_TAG_END_PASS_AND_FINISH : Byte = b'\x06'

///|
pub const HGP1_TAG_QUEUE_SUBMIT : Byte = b'\x07'

///|
const HGP1_MAX_COLOR_ATTACHMENTS : Int32 = 8

///|
const HGP1_MAX_BATCH_OPS : Int32 = 65536

///|
const HGP1_MAX_DYNAMIC_OFFSETS : Int32 = 64

///|
/// Structured errors raised on malformed `"HGP1"` payloads.
#derive(Eq, Debug)
pub(all) suberror FrameBatchError {
  InvalidMagic
  UnsupportedVersion(UInt32)
  TruncatedPayload(String)
  UnknownOpTag(Int32)
  InvalidEnumValue(String)
  InvalidUtf8(String)
  InvalidPassCommand(String)
  LimitExceeded(String)
  TrailingBytes(Int32)
}

///|
pub impl Show for FrameBatchError with fn output(self, logger) {
  let msg = match self {
    InvalidMagic => "InvalidMagic"
    UnsupportedVersion(v) => "UnsupportedVersion(\{v})"
    TruncatedPayload(s) => "TruncatedPayload(\{s})"
    UnknownOpTag(tag) => "UnknownOpTag(\{tag})"
    InvalidEnumValue(s) => "InvalidEnumValue(\{s})"
    InvalidUtf8(s) => "InvalidUtf8(\{s})"
    InvalidPassCommand(s) => "InvalidPassCommand(\{s})"
    LimitExceeded(s) => "LimitExceeded(\{s})"
    TrailingBytes(n) => "TrailingBytes(\{n})"
  }
  logger.write_string(msg)
}

///|
/// Reference to either an explicit `GPUTextureView` ID or a surface swapchain
/// slot acquired for the current frame.
#derive(Eq, Debug)
pub(all) enum BatchViewRef {
  TextureView(UInt32)
  SurfaceViewSlot(UInt32)
}

///|
#derive(Eq, Debug)
pub(all) enum BatchDepthStencilLoadOp {
  Clear
  Load
  Undefined
}

///|
#derive(Eq, Debug)
pub(all) enum BatchDepthStencilStoreOp {
  Store
  Discard
  Undefined
}

///|
#derive(Eq, Debug)
pub(all) struct BatchColorAttachment {
  view : BatchViewRef
  resolve_target : UInt32?
  load_op : LoadOp
  store_op : StoreOp
  clear_r : Double
  clear_g : Double
  clear_b : Double
  clear_a : Double
}

///|
#derive(Eq, Debug)
pub(all) struct BatchDepthStencilAttachment {
  view : BatchViewRef
  depth_load_op : BatchDepthStencilLoadOp
  depth_store_op : BatchDepthStencilStoreOp
  depth_clear_value : Float
  depth_read_only : Bool
  stencil_load_op : BatchDepthStencilLoadOp
  stencil_store_op : BatchDepthStencilStoreOp
  stencil_clear_value : UInt32
  stencil_read_only : Bool
}

///|
/// Pass command inside `PassCommands` using `gpu/commands.mbt` opcodes.
#derive(Eq, Debug)
pub(all) enum BatchPassCommand {
  SetPipeline(pipeline_id~ : UInt32)
  SetBindGroup(
    slot~ : UInt32,
    group_id~ : UInt32,
    dynamic_offsets~ : Array[UInt32],
  )
  SetVertexBuffer(
    slot~ : UInt32,
    buf_id~ : UInt32,
    offset~ : Double,
    size~ : Double,
  )
  SetIndexBuffer(
    buf_id~ : UInt32,
    format~ : IndexFormat,
    offset~ : Double,
    size~ : Double,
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
  SetViewport(
    x~ : Double,
    y~ : Double,
    width~ : Double,
    height~ : Double,
    min_depth~ : Double,
    max_depth~ : Double,
  )
  SetScissorRect(x~ : UInt32, y~ : UInt32, width~ : UInt32, height~ : UInt32)
  Dispatch(x~ : UInt32, y~ : UInt32, z~ : UInt32)
  End
}

///|
/// Single operation inside an `"HGP1"` batched frame.
#derive(Eq, Debug)
pub(all) enum FrameOp {
  WriteBuffer(buf_id~ : UInt32, offset~ : UInt64, payload~ : Bytes)
  AcquireRegionView(
    view_slot_id~ : UInt32,
    region_id~ : UInt32,
    label~ : String,
  )
  BeginRenderPass(
    encoder_id~ : UInt32,
    pass_id~ : UInt32,
    color_attachments~ : Array[BatchColorAttachment],
    depth_stencil~ : BatchDepthStencilAttachment?,
  )
  PassCommands(pass_id~ : UInt32, words~ : FixedArray[Double])
  BeginComputePass(encoder_id~ : UInt32, pass_id~ : UInt32, label~ : String)
  EndPassAndFinish(
    encoder_id~ : UInt32,
    pass_id~ : UInt32,
    command_buffer_id~ : UInt32,
  )
  QueueSubmit(
    command_buffer_ids~ : Array[UInt32],
    present_region_ids~ : Array[UInt32],
  )
}

///|
/// Complete batched frame payload (`"HGP1"`).
#derive(Eq, Debug)
pub(all) struct FrameBatch {
  version : UInt32
  ops : Array[FrameOp]
}

// ============================================================================
// Pass Command Float64 Stream Codec (aligned with gpu/commands.mbt opcodes)
// ============================================================================

///|
fn check_uint_word(w : Double, name : String) -> UInt32 raise FrameBatchError {
  if w.is_nan() || w.is_inf() || w < 0.0 || w > 4294967295.0 {
    raise InvalidPassCommand("\{name} out of UInt32 range: \{w}")
  }
  let v = w.to_uint64()
  if v.to_double() != w {
    raise InvalidPassCommand("\{name} must be an integer: \{w}")
  }
  v.to_uint()
}

///|
fn check_int_word(w : Double, name : String) -> Int32 raise FrameBatchError {
  if w.is_nan() || w.is_inf() || w < -2147483648.0 || w > 2147483647.0 {
    raise InvalidPassCommand("\{name} out of Int32 range: \{w}")
  }
  let v = w.to_int()
  if v.to_double() != w {
    raise InvalidPassCommand("\{name} must be an integer: \{w}")
  }
  v
}

///|
fn check_finite_double(
  w : Double,
  name : String,
) -> Double raise FrameBatchError {
  if w.is_nan() || w.is_inf() {
    raise InvalidPassCommand("\{name} must be finite: \{w}")
  }
  w
}

///|
fn check_nonneg_finite_double(
  w : Double,
  name : String,
) -> Double raise FrameBatchError {
  if w.is_nan() || w.is_inf() || w < 0.0 {
    raise InvalidPassCommand("\{name} must be non-negative finite: \{w}")
  }
  w
}

///|
fn check_opt_size_double(
  w : Double,
  name : String,
) -> Double raise FrameBatchError {
  if w.is_nan() || w.is_inf() {
    raise InvalidPassCommand("\{name} must be finite: \{w}")
  }
  if w < 0.0 && w != -1.0 {
    raise InvalidPassCommand("\{name} must be non-negative or -1: \{w}")
  }
  w
}

///|
/// Encodes a sequence of `BatchPassCommand` values into the IEEE-754 `Double`
/// stream expected by `gpu/commands.mbt`.
pub fn encode_batch_pass_commands(
  cmds : Array[BatchPassCommand],
) -> FixedArray[Double] {
  let words : Array[Double] = []
  for cmd in cmds {
    match cmd {
      SetPipeline(pipeline_id~) => {
        words.push(OP_SET_PIPELINE.to_double())
        words.push(pipeline_id.to_double())
      }
      SetBindGroup(slot~, group_id~, dynamic_offsets~) => {
        words.push(OP_SET_BIND_GROUP.to_double())
        words.push(slot.to_double())
        words.push(group_id.to_double())
        words.push(dynamic_offsets.length().to_double())
        for off in dynamic_offsets {
          words.push(off.to_double())
        }
      }
      SetVertexBuffer(slot~, buf_id~, offset~, size~) => {
        words.push(OP_SET_VERTEX_BUFFER.to_double())
        words.push(slot.to_double())
        words.push(buf_id.to_double())
        words.push(offset)
        words.push(size)
      }
      SetIndexBuffer(buf_id~, format~, offset~, size~) => {
        words.push(OP_SET_INDEX_BUFFER.to_double())
        words.push(buf_id.to_double())
        words.push(
          match format {
            Uint16 => 0.0
            Uint32 => 1.0
          },
        )
        words.push(offset)
        words.push(size)
      }
      Draw(vertex_count~, instance_count~, first_vertex~, first_instance~) => {
        words.push(OP_DRAW.to_double())
        words.push(vertex_count.to_double())
        words.push(instance_count.to_double())
        words.push(first_vertex.to_double())
        words.push(first_instance.to_double())
      }
      DrawIndexed(
        index_count~,
        instance_count~,
        first_index~,
        base_vertex~,
        first_instance~,
      ) => {
        words.push(OP_DRAW_INDEXED.to_double())
        words.push(index_count.to_double())
        words.push(instance_count.to_double())
        words.push(first_index.to_double())
        words.push(base_vertex.to_double())
        words.push(first_instance.to_double())
      }
      SetViewport(x~, y~, width~, height~, min_depth~, max_depth~) => {
        words.push(OP_SET_VIEWPORT.to_double())
        words.push(x)
        words.push(y)
        words.push(width)
        words.push(height)
        words.push(min_depth)
        words.push(max_depth)
      }
      SetScissorRect(x~, y~, width~, height~) => {
        words.push(OP_SET_SCISSOR.to_double())
        words.push(x.to_double())
        words.push(y.to_double())
        words.push(width.to_double())
        words.push(height.to_double())
      }
      Dispatch(x~, y~, z~) => {
        words.push(OP_DISPATCH.to_double())
        words.push(x.to_double())
        words.push(y.to_double())
        words.push(z.to_double())
      }
      End => words.push(OP_END.to_double())
    }
  }
  FixedArray::makei(words.length(), fn(i) { words[i] })
}

///|
/// Validates and decodes an `"HGP1"` `Float64` pass command stream.
pub fn decode_batch_pass_commands(
  words : FixedArray[Double],
) -> Array[BatchPassCommand] raise FrameBatchError {
  let out : Array[BatchPassCommand] = []
  let len = words.length()
  let mut i = 0
  while i < len {
    let op_raw = words[i]
    i += 1
    let op = op_code(op_raw)
    if op == OP_SET_PIPELINE {
      if len - i < 1 {
        raise InvalidPassCommand("Truncated OP_SET_PIPELINE")
      }
      let pipeline_id = check_uint_word(words[i], "pipeline_id")
      i += 1
      out.push(SetPipeline(pipeline_id~))
    } else if op == OP_SET_BIND_GROUP {
      if len - i < 3 {
        raise InvalidPassCommand("Truncated OP_SET_BIND_GROUP")
      }
      let slot = check_uint_word(words[i], "bind_group_slot")
      let group_id = check_uint_word(words[i + 1], "bind_group_id")
      let dyn_count = check_uint_word(words[i + 2], "dynamic_offset_count").reinterpret_as_int()
      i += 3
      if dyn_count < 0 || dyn_count > HGP1_MAX_DYNAMIC_OFFSETS {
        raise LimitExceeded("dynamic_offset_count out of bounds: \{dyn_count}")
      }
      if len - i < dyn_count {
        raise InvalidPassCommand("Truncated OP_SET_BIND_GROUP dynamic offsets")
      }
      let dynamic_offsets : Array[UInt32] = []
      for j = 0; j < dyn_count; j = j + 1 {
        dynamic_offsets.push(check_uint_word(words[i + j], "dynamic_offset"))
      }
      i += dyn_count
      out.push(SetBindGroup(slot~, group_id~, dynamic_offsets~))
    } else if op == OP_SET_VERTEX_BUFFER {
      if len - i < 4 {
        raise InvalidPassCommand("Truncated OP_SET_VERTEX_BUFFER")
      }
      let slot = check_uint_word(words[i], "vertex_slot")
      let buf_id = check_uint_word(words[i + 1], "vertex_buf_id")
      let offset = check_nonneg_finite_double(words[i + 2], "vertex_offset")
      let size = check_opt_size_double(words[i + 3], "vertex_size")
      i += 4
      out.push(SetVertexBuffer(slot~, buf_id~, offset~, size~))
    } else if op == OP_SET_INDEX_BUFFER {
      if len - i < 4 {
        raise InvalidPassCommand("Truncated OP_SET_INDEX_BUFFER")
      }
      let buf_id = check_uint_word(words[i], "index_buf_id")
      let fmt_code = check_uint_word(words[i + 1], "index_format")
      let format = match fmt_code {
        0U => IndexFormat::Uint16
        1U => IndexFormat::Uint32
        _ => raise InvalidEnumValue("Invalid IndexFormat code \{fmt_code}")
      }
      let offset = check_nonneg_finite_double(words[i + 2], "index_offset")
      let size = check_opt_size_double(words[i + 3], "index_size")
      i += 4
      out.push(SetIndexBuffer(buf_id~, format~, offset~, size~))
    } else if op == OP_DRAW {
      if len - i < 4 {
        raise InvalidPassCommand("Truncated OP_DRAW")
      }
      let vertex_count = check_uint_word(words[i], "vertex_count")
      let instance_count = check_uint_word(words[i + 1], "instance_count")
      let first_vertex = check_uint_word(words[i + 2], "first_vertex")
      let first_instance = check_uint_word(words[i + 3], "first_instance")
      i += 4
      out.push(
        Draw(vertex_count~, instance_count~, first_vertex~, first_instance~),
      )
    } else if op == OP_DRAW_INDEXED {
      if len - i < 5 {
        raise InvalidPassCommand("Truncated OP_DRAW_INDEXED")
      }
      let index_count = check_uint_word(words[i], "index_count")
      let instance_count = check_uint_word(words[i + 1], "instance_count")
      let first_index = check_uint_word(words[i + 2], "first_index")
      let base_vertex = check_int_word(words[i + 3], "base_vertex")
      let first_instance = check_uint_word(words[i + 4], "first_instance")
      i += 5
      out.push(
        DrawIndexed(
          index_count~,
          instance_count~,
          first_index~,
          base_vertex~,
          first_instance~,
        ),
      )
    } else if op == OP_SET_VIEWPORT {
      if len - i < 6 {
        raise InvalidPassCommand("Truncated OP_SET_VIEWPORT")
      }
      let x = check_finite_double(words[i], "viewport_x")
      let y = check_finite_double(words[i + 1], "viewport_y")
      let width = check_finite_double(words[i + 2], "viewport_width")
      let height = check_finite_double(words[i + 3], "viewport_height")
      let min_depth = check_finite_double(words[i + 4], "viewport_min_depth")
      let max_depth = check_finite_double(words[i + 5], "viewport_max_depth")
      i += 6
      out.push(SetViewport(x~, y~, width~, height~, min_depth~, max_depth~))
    } else if op == OP_SET_SCISSOR {
      if len - i < 4 {
        raise InvalidPassCommand("Truncated OP_SET_SCISSOR")
      }
      let x = check_uint_word(words[i], "scissor_x")
      let y = check_uint_word(words[i + 1], "scissor_y")
      let width = check_uint_word(words[i + 2], "scissor_width")
      let height = check_uint_word(words[i + 3], "scissor_height")
      i += 4
      out.push(SetScissorRect(x~, y~, width~, height~))
    } else if op == OP_DISPATCH {
      if len - i < 3 {
        raise InvalidPassCommand("Truncated OP_DISPATCH")
      }
      let x = check_uint_word(words[i], "dispatch_x")
      let y = check_uint_word(words[i + 1], "dispatch_y")
      let z = check_uint_word(words[i + 2], "dispatch_z")
      i += 3
      out.push(Dispatch(x~, y~, z~))
    } else if op == OP_END {
      out.push(End)
    } else {
      raise InvalidPassCommand("Unknown pass command opcode \{op_raw}")
    }
  }
  out
}

// ============================================================================
// Low-Level LE Binary Writer / Reader + Strict UTF-8 Codec
// ============================================================================

///|
/// Growable LE writer over `@buffer.Buffer` (amortized bulk growth and a
/// single memcpy in `to_bytes`, instead of per-byte `Array[Byte]` pushes and a
/// closure-driven `Bytes::makei` copy).
priv struct BatchByteWriter {
  buf : @buffer.Buffer
}

///|
fn BatchByteWriter::new() -> BatchByteWriter {
  { buf: @buffer.Buffer(capacity=256), }
}

///|
fn BatchByteWriter::write_u8(self : BatchByteWriter, v : Byte) -> Unit {
  self.buf.write_byte(v)
}

///|
fn BatchByteWriter::write_bool(self : BatchByteWriter, b : Bool) -> Unit {
  self.buf.write_byte(if b { b'\x01' } else { b'\x00' })
}

///|
fn BatchByteWriter::write_u32_le(self : BatchByteWriter, v : UInt32) -> Unit {
  self.buf.write_uint_le(v)
}

///|
fn BatchByteWriter::write_u64_le(self : BatchByteWriter, v : UInt64) -> Unit {
  self.buf.write_uint64_le(v)
}

///|
fn BatchByteWriter::write_f32_le(self : BatchByteWriter, v : Float) -> Unit {
  self.buf.write_uint_le(v.reinterpret_as_uint())
}

///|
fn BatchByteWriter::write_f64_le(self : BatchByteWriter, v : Double) -> Unit {
  self.buf.write_uint64_le(v.reinterpret_as_uint64())
}

///|
fn BatchByteWriter::write_bytes(self : BatchByteWriter, b : Bytes) -> Unit {
  self.buf.write_bytesview(b)
}

///|
/// UTF-8 byte length of `s` with the same per-`Char` mapping as
/// `write_utf8_str` (lone surrogates take 3 bytes and are rejected on decode).
fn utf8_encoded_len(s : String) -> Int32 {
  let mut n = 0
  for c in s {
    let cp = c.to_int()
    n += if cp <= 0x7F {
      1
    } else if cp <= 0x7FF {
      2
    } else if cp <= 0xFFFF {
      3
    } else {
      4
    }
  }
  n
}

///|
fn BatchByteWriter::write_utf8_str(self : BatchByteWriter, s : String) -> Unit {
  self.write_u32_le(utf8_encoded_len(s).reinterpret_as_uint())
  let out = self.buf
  for c in s {
    let cp = c.to_int()
    if cp <= 0x7F {
      out.write_byte(cp.to_byte())
    } else if cp <= 0x7FF {
      out.write_byte((0xC0 | (cp >> 6)).to_byte())
      out.write_byte((0x80 | (cp & 0x3F)).to_byte())
    } else if cp <= 0xFFFF {
      out.write_byte((0xE0 | (cp >> 12)).to_byte())
      out.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.write_byte((0x80 | (cp & 0x3F)).to_byte())
    } else {
      out.write_byte((0xF0 | (cp >> 18)).to_byte())
      out.write_byte((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      out.write_byte((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.write_byte((0x80 | (cp & 0x3F)).to_byte())
    }
  }
}

///|
fn BatchByteWriter::to_bytes(self : BatchByteWriter) -> Bytes {
  self.buf.to_bytes()
}

///|
priv struct BatchByteReader {
  bytes : BytesView
  mut pos : Int32
}

///|
fn BatchByteReader::new(bytes : BytesView) -> BatchByteReader {
  { bytes, pos: 0, }
}

///|
fn BatchByteReader::remaining(self : BatchByteReader) -> Int32 {
  self.bytes.length() - self.pos
}

///|
fn BatchByteReader::require(
  self : BatchByteReader,
  needed : Int32,
  ctx : String,
) -> Unit raise FrameBatchError {
  if needed < 0 || self.remaining() < needed {
    raise TruncatedPayload(
      "Need \{needed} bytes for \{ctx}, remaining \{self.remaining()}",
    )
  }
}

///|
fn BatchByteReader::read_u8(
  self : BatchByteReader,
  ctx : String,
) -> Byte raise FrameBatchError {
  self.require(1, ctx)
  let b = self.bytes[self.pos]
  self.pos += 1
  b
}

///|
fn BatchByteReader::read_bool(
  self : BatchByteReader,
  ctx : String,
) -> Bool raise FrameBatchError {
  match self.read_u8(ctx).to_int() {
    0 => false
    1 => true
    v => raise InvalidEnumValue("Invalid boolean byte \{v} in \{ctx}")
  }
}

///|
fn BatchByteReader::read_u32_le(
  self : BatchByteReader,
  ctx : String,
) -> UInt32 raise FrameBatchError {
  self.require(4, ctx)
  let p = self.pos
  let b0 = self.bytes[p].to_uint()
  let b1 = self.bytes[p + 1].to_uint()
  let b2 = self.bytes[p + 2].to_uint()
  let b3 = self.bytes[p + 3].to_uint()
  self.pos = p + 4
  b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
}

///|
fn BatchByteReader::read_u64_le(
  self : BatchByteReader,
  ctx : String,
) -> UInt64 raise FrameBatchError {
  self.require(8, ctx)
  let p = self.pos
  let mut acc = 0UL
  for i = 0; i < 8; i = i + 1 {
    acc = acc | (self.bytes[p + i].to_uint().to_uint64() << (i * 8))
  }
  self.pos = p + 8
  acc
}

///|
fn BatchByteReader::read_f32_le(
  self : BatchByteReader,
  ctx : String,
) -> Float raise FrameBatchError {
  Float::reinterpret_from_uint(self.read_u32_le(ctx))
}

///|
fn BatchByteReader::read_f64_le(
  self : BatchByteReader,
  ctx : String,
) -> Double raise FrameBatchError {
  self.read_u64_le(ctx).reinterpret_as_double()
}

///|
fn BatchByteReader::read_bytes(
  self : BatchByteReader,
  len : Int32,
  ctx : String,
) -> Bytes raise FrameBatchError {
  self.require(len, ctx)
  let start = self.pos
  self.pos += len
  self.bytes[start:self.pos].to_owned()
}

///|
fn BatchByteReader::read_utf8_str(
  self : BatchByteReader,
  ctx : String,
) -> String raise FrameBatchError {
  // Length prefix read inline: the "\{ctx} length" context string is only
  // built on the error path, not for every label/string field.
  if self.remaining() < 4 {
    self.require(4, "\{ctx} length")
  }
  let p = self.pos
  let len_u = self.bytes[p].to_uint() |
    (self.bytes[p + 1].to_uint() << 8) |
    (self.bytes[p + 2].to_uint() << 16) |
    (self.bytes[p + 3].to_uint() << 24)
  self.pos = p + 4
  let len = len_u.reinterpret_as_int()
  if len < 0 {
    raise LimitExceeded("\{ctx} length exceeds Int32 range")
  }
  self.require(len, ctx)
  if len == 0 {
    return ""
  }
  let end = self.pos + len
  let sb = StringBuilder(capacity=len)
  let mut i = self.pos
  while i < end {
    let b0 = self.bytes[i].to_int()
    if b0 <= 0x7F {
      sb.write_char(Int32::unsafe_to_char(b0))
      i += 1
    } else if (b0 & 0xE0) == 0xC0 {
      if end - i < 2 {
        raise InvalidUtf8("Truncated 2-byte UTF-8 in \{ctx}")
      }
      let b1 = self.bytes[i + 1].to_int()
      if (b1 & 0xC0) != 0x80 {
        raise InvalidUtf8("Invalid UTF-8 continuation byte in \{ctx}")
      }
      let cp = ((b0 & 0x1F) << 6) | (b1 & 0x3F)
      if cp < 0x80 {
        raise InvalidUtf8("Overlong 2-byte UTF-8 in \{ctx}")
      }
      sb.write_char(Int32::unsafe_to_char(cp))
      i += 2
    } else if (b0 & 0xF0) == 0xE0 {
      if end - i < 3 {
        raise InvalidUtf8("Truncated 3-byte UTF-8 in \{ctx}")
      }
      let b1 = self.bytes[i + 1].to_int()
      let b2 = self.bytes[i + 2].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 {
        raise InvalidUtf8("Invalid UTF-8 continuation byte in \{ctx}")
      }
      let cp = ((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F)
      if cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF) {
        raise InvalidUtf8("Invalid 3-byte UTF-8 codepoint in \{ctx}")
      }
      sb.write_char(Int32::unsafe_to_char(cp))
      i += 3
    } else if (b0 & 0xF8) == 0xF0 {
      if end - i < 4 {
        raise InvalidUtf8("Truncated 4-byte UTF-8 in \{ctx}")
      }
      let b1 = self.bytes[i + 1].to_int()
      let b2 = self.bytes[i + 2].to_int()
      let b3 = self.bytes[i + 3].to_int()
      if (b1 & 0xC0) != 0x80 || (b2 & 0xC0) != 0x80 || (b3 & 0xC0) != 0x80 {
        raise InvalidUtf8("Invalid UTF-8 continuation byte in \{ctx}")
      }
      let cp = ((b0 & 0x07) << 18) |
        ((b1 & 0x3F) << 12) |
        ((b2 & 0x3F) << 6) |
        (b3 & 0x3F)
      if cp < 0x10000 || cp > 0x10FFFF {
        raise InvalidUtf8("Invalid 4-byte UTF-8 codepoint in \{ctx}")
      }
      sb.write_char(Int32::unsafe_to_char(cp))
      i += 4
    } else {
      raise InvalidUtf8("Invalid UTF-8 leading byte \{b0} in \{ctx}")
    }
  }
  self.pos = end
  sb.to_string()
}

// ============================================================================
// FrameBatch Encoder & Decoder
// ============================================================================

///|
fn write_view_ref(w : BatchByteWriter, v : BatchViewRef) -> Unit {
  match v {
    TextureView(id) => {
      w.write_u8(b'\x00')
      w.write_u32_le(id)
    }
    SurfaceViewSlot(slot) => {
      w.write_u8(b'\x01')
      w.write_u32_le(slot)
    }
  }
}

///|
fn read_view_ref(
  r : BatchByteReader,
  ctx : String,
) -> BatchViewRef raise FrameBatchError {
  let kind = r.read_u8("\{ctx}.kind").to_int()
  let id = r.read_u32_le("\{ctx}.id")
  match kind {
    0 => TextureView(id)
    1 => SurfaceViewSlot(id)
    _ => raise InvalidEnumValue("Invalid BatchViewRef kind \{kind} in \{ctx}")
  }
}

///|
fn write_ds_load(w : BatchByteWriter, op : BatchDepthStencilLoadOp) -> Unit {
  match op {
    Clear => w.write_u8(b'\x00')
    Load => w.write_u8(b'\x01')
    Undefined => w.write_u8(b'\x02')
  }
}

///|
fn read_ds_load(
  r : BatchByteReader,
  ctx : String,
) -> BatchDepthStencilLoadOp raise FrameBatchError {
  match r.read_u8(ctx).to_int() {
    0 => Clear
    1 => Load
    2 => Undefined
    v =>
      raise InvalidEnumValue("Invalid BatchDepthStencilLoadOp \{v} in \{ctx}")
  }
}

///|
fn write_ds_store(w : BatchByteWriter, op : BatchDepthStencilStoreOp) -> Unit {
  match op {
    Store => w.write_u8(b'\x00')
    Discard => w.write_u8(b'\x01')
    Undefined => w.write_u8(b'\x02')
  }
}

///|
fn read_ds_store(
  r : BatchByteReader,
  ctx : String,
) -> BatchDepthStencilStoreOp raise FrameBatchError {
  match r.read_u8(ctx).to_int() {
    0 => Store
    1 => Discard
    2 => Undefined
    v =>
      raise InvalidEnumValue("Invalid BatchDepthStencilStoreOp \{v} in \{ctx}")
  }
}

///|
/// Encodes a `FrameBatch` into canonical little-endian `"HGP1"` wire bytes.
pub fn encode_frame_batch(batch : FrameBatch) -> Bytes raise FrameBatchError {
  if batch.version != HGP1_VERSION {
    raise UnsupportedVersion(batch.version)
  }
  if batch.ops.length() > HGP1_MAX_BATCH_OPS {
    raise LimitExceeded("op_count exceeds HGP1_MAX_BATCH_OPS")
  }
  let w = BatchByteWriter::new()
  w.write_u8(HGP1_MAGIC_0)
  w.write_u8(HGP1_MAGIC_1)
  w.write_u8(HGP1_MAGIC_2)
  w.write_u8(HGP1_MAGIC_3)
  w.write_u32_le(batch.version)
  w.write_u32_le(batch.ops.length().reinterpret_as_uint())
  for op in batch.ops {
    match op {
      WriteBuffer(buf_id~, offset~, payload~) => {
        w.write_u8(HGP1_TAG_WRITE_BUFFER)
        w.write_u32_le(buf_id)
        w.write_u64_le(offset)
        w.write_u32_le(payload.length().reinterpret_as_uint())
        w.write_bytes(payload)
      }
      AcquireRegionView(view_slot_id~, region_id~, label~) => {
        w.write_u8(HGP1_TAG_ACQUIRE_REGION_VIEW)
        w.write_u32_le(view_slot_id)
        w.write_u32_le(region_id)
        w.write_utf8_str(label)
      }
      BeginRenderPass(encoder_id~, pass_id~, color_attachments~, depth_stencil~) => {
        if color_attachments.length() > HGP1_MAX_COLOR_ATTACHMENTS {
          raise LimitExceeded(
            "color_attachments count \{color_attachments.length()} > \{HGP1_MAX_COLOR_ATTACHMENTS}",
          )
        }
        w.write_u8(HGP1_TAG_BEGIN_RENDER_PASS)
        w.write_u32_le(encoder_id)
        w.write_u32_le(pass_id)
        w.write_u32_le(color_attachments.length().reinterpret_as_uint())
        for att in color_attachments {
          write_view_ref(w, att.view)
          match att.resolve_target {
            Some(rt) => {
              w.write_u8(b'\x01')
              w.write_u32_le(rt)
            }
            None => w.write_u8(b'\x00')
          }
          w.write_u8(
            match att.load_op {
              LoadOp::Clear => b'\x00'
              LoadOp::Load => b'\x01'
            },
          )
          w.write_u8(
            match att.store_op {
              StoreOp::Store => b'\x00'
              StoreOp::Discard => b'\x01'
            },
          )
          w.write_f64_le(att.clear_r)
          w.write_f64_le(att.clear_g)
          w.write_f64_le(att.clear_b)
          w.write_f64_le(att.clear_a)
        }
        match depth_stencil {
          Some(ds) => {
            w.write_u8(b'\x01')
            write_view_ref(w, ds.view)
            write_ds_load(w, ds.depth_load_op)
            write_ds_store(w, ds.depth_store_op)
            w.write_f32_le(ds.depth_clear_value)
            w.write_bool(ds.depth_read_only)
            write_ds_load(w, ds.stencil_load_op)
            write_ds_store(w, ds.stencil_store_op)
            w.write_u32_le(ds.stencil_clear_value)
            w.write_bool(ds.stencil_read_only)
          }
          None => w.write_u8(b'\x00')
        }
      }
      PassCommands(pass_id~, words~) => {
        ignore(decode_batch_pass_commands(words))
        w.write_u8(HGP1_TAG_PASS_COMMANDS)
        w.write_u32_le(pass_id)
        w.write_u32_le(words.length().reinterpret_as_uint())
        for i = 0; i < words.length(); i = i + 1 {
          w.write_f64_le(words[i])
        }
      }
      BeginComputePass(encoder_id~, pass_id~, label~) => {
        w.write_u8(HGP1_TAG_BEGIN_COMPUTE_PASS)
        w.write_u32_le(encoder_id)
        w.write_u32_le(pass_id)
        w.write_utf8_str(label)
      }
      EndPassAndFinish(encoder_id~, pass_id~, command_buffer_id~) => {
        w.write_u8(HGP1_TAG_END_PASS_AND_FINISH)
        w.write_u32_le(encoder_id)
        w.write_u32_le(pass_id)
        w.write_u32_le(command_buffer_id)
      }
      QueueSubmit(command_buffer_ids~, present_region_ids~) => {
        w.write_u8(HGP1_TAG_QUEUE_SUBMIT)
        w.write_u32_le(command_buffer_ids.length().reinterpret_as_uint())
        for cid in command_buffer_ids {
          w.write_u32_le(cid)
        }
        w.write_u32_le(present_region_ids.length().reinterpret_as_uint())
        for rid in present_region_ids {
          w.write_u32_le(rid)
        }
      }
    }
  }
  w.to_bytes()
}

///|
/// Decodes and validates `"HGP1"` wire bytes into a `FrameBatch`.
pub fn decode_frame_batch(
  bytes : BytesView,
) -> FrameBatch raise FrameBatchError {
  let r = BatchByteReader::new(bytes)
  r.require(12, "HGP1 header")
  if r.read_u8("magic[0]") != HGP1_MAGIC_0 ||
    r.read_u8("magic[1]") != HGP1_MAGIC_1 ||
    r.read_u8("magic[2]") != HGP1_MAGIC_2 ||
    r.read_u8("magic[3]") != HGP1_MAGIC_3 {
    raise InvalidMagic
  }
  let version = r.read_u32_le("version")
  if version != HGP1_VERSION {
    raise UnsupportedVersion(version)
  }
  let op_count_u = r.read_u32_le("op_count")
  let op_count = op_count_u.reinterpret_as_int()
  if op_count < 0 || op_count > HGP1_MAX_BATCH_OPS {
    raise LimitExceeded("op_count \{op_count_u} exceeds HGP1_MAX_BATCH_OPS")
  }
  let ops : Array[FrameOp] = []
  for _idx = 0; _idx < op_count; _idx = _idx + 1 {
    let tag = r.read_u8("op_tag")
    if tag == HGP1_TAG_WRITE_BUFFER {
      let buf_id = r.read_u32_le("write_buffer.buf_id")
      let offset = r.read_u64_le("write_buffer.offset")
      let plen_u = r.read_u32_le("write_buffer.payload_len")
      let plen = plen_u.reinterpret_as_int()
      if plen < 0 {
        raise LimitExceeded("write_buffer.payload_len exceeds Int32 range")
      }
      let payload = r.read_bytes(plen, "write_buffer.payload")
      ops.push(WriteBuffer(buf_id~, offset~, payload~))
    } else if tag == HGP1_TAG_ACQUIRE_REGION_VIEW {
      let view_slot_id = r.read_u32_le("acquire_region_view.view_slot_id")
      let region_id = r.read_u32_le("acquire_region_view.region_id")
      let label = r.read_utf8_str("acquire_region_view.label")
      ops.push(AcquireRegionView(view_slot_id~, region_id~, label~))
    } else if tag == HGP1_TAG_BEGIN_RENDER_PASS {
      let encoder_id = r.read_u32_le("begin_render_pass.encoder_id")
      let pass_id = r.read_u32_le("begin_render_pass.pass_id")
      let color_count_u = r.read_u32_le("begin_render_pass.color_count")
      let color_count = color_count_u.reinterpret_as_int()
      if color_count < 0 || color_count > HGP1_MAX_COLOR_ATTACHMENTS {
        raise LimitExceeded(
          "color_count \{color_count_u} exceeds HGP1_MAX_COLOR_ATTACHMENTS",
        )
      }
      let color_attachments : Array[BatchColorAttachment] = []
      for _c = 0; _c < color_count; _c = _c + 1 {
        let view = read_view_ref(r, "color_attachment.view")
        let has_resolve = r.read_bool("color_attachment.has_resolve")
        let resolve_target = if has_resolve {
          Some(r.read_u32_le("color_attachment.resolve_target"))
        } else {
          None
        }
        let load_op = match r.read_u8("color_attachment.load_op").to_int() {
          0 => LoadOp::Clear
          1 => LoadOp::Load
          v => raise InvalidEnumValue("Invalid LoadOp \{v}")
        }
        let store_op = match r.read_u8("color_attachment.store_op").to_int() {
          0 => StoreOp::Store
          1 => StoreOp::Discard
          v => raise InvalidEnumValue("Invalid StoreOp \{v}")
        }
        let clear_r = r.read_f64_le("color_attachment.clear_r")
        let clear_g = r.read_f64_le("color_attachment.clear_g")
        let clear_b = r.read_f64_le("color_attachment.clear_b")
        let clear_a = r.read_f64_le("color_attachment.clear_a")
        color_attachments.push({
          view,
          resolve_target,
          load_op,
          store_op,
          clear_r,
          clear_g,
          clear_b,
          clear_a,
        })
      }
      let has_ds = r.read_bool("begin_render_pass.has_depth_stencil")
      let depth_stencil : BatchDepthStencilAttachment? = if has_ds {
        let view = read_view_ref(r, "depth_stencil.view")
        let depth_load_op = read_ds_load(r, "depth_stencil.depth_load_op")
        let depth_store_op = read_ds_store(r, "depth_stencil.depth_store_op")
        let depth_clear_value = r.read_f32_le("depth_stencil.depth_clear_value")
        let depth_read_only = r.read_bool("depth_stencil.depth_read_only")
        let stencil_load_op = read_ds_load(r, "depth_stencil.stencil_load_op")
        let stencil_store_op = read_ds_store(
          r, "depth_stencil.stencil_store_op",
        )
        let stencil_clear_value = r.read_u32_le(
          "depth_stencil.stencil_clear_value",
        )
        let stencil_read_only = r.read_bool("depth_stencil.stencil_read_only")
        Some({
          view,
          depth_load_op,
          depth_store_op,
          depth_clear_value,
          depth_read_only,
          stencil_load_op,
          stencil_store_op,
          stencil_clear_value,
          stencil_read_only,
        })
      } else {
        None
      }
      ops.push(
        BeginRenderPass(
          encoder_id~,
          pass_id~,
          color_attachments~,
          depth_stencil~,
        ),
      )
    } else if tag == HGP1_TAG_PASS_COMMANDS {
      let pass_id = r.read_u32_le("pass_commands.pass_id")
      let word_count_u = r.read_u32_le("pass_commands.word_count")
      let word_count = word_count_u.reinterpret_as_int()
      if word_count < 0 {
        raise LimitExceeded("word_count exceeds Int32 range")
      }
      if r.remaining() < word_count * 8 {
        raise TruncatedPayload("pass_commands.words")
      }
      let words = FixedArray::make(word_count, 0.0)
      for i = 0; i < word_count; i = i + 1 {
        words[i] = r.read_f64_le("pass_commands.word")
      }
      ignore(decode_batch_pass_commands(words))
      ops.push(PassCommands(pass_id~, words~))
    } else if tag == HGP1_TAG_BEGIN_COMPUTE_PASS {
      let encoder_id = r.read_u32_le("begin_compute_pass.encoder_id")
      let pass_id = r.read_u32_le("begin_compute_pass.pass_id")
      let label = r.read_utf8_str("begin_compute_pass.label")
      ops.push(BeginComputePass(encoder_id~, pass_id~, label~))
    } else if tag == HGP1_TAG_END_PASS_AND_FINISH {
      let encoder_id = r.read_u32_le("end_pass_and_finish.encoder_id")
      let pass_id = r.read_u32_le("end_pass_and_finish.pass_id")
      let command_buffer_id = r.read_u32_le(
        "end_pass_and_finish.command_buffer_id",
      )
      ops.push(EndPassAndFinish(encoder_id~, pass_id~, command_buffer_id~))
    } else if tag == HGP1_TAG_QUEUE_SUBMIT {
      let cb_count_u = r.read_u32_le("queue_submit.cmd_buf_count")
      let cb_count = cb_count_u.reinterpret_as_int()
      if cb_count < 0 || r.remaining() < cb_count * 4 {
        raise TruncatedPayload("queue_submit.command_buffer_ids")
      }
      let command_buffer_ids : Array[UInt32] = []
      for _i = 0; _i < cb_count; _i = _i + 1 {
        command_buffer_ids.push(r.read_u32_le("queue_submit.cmd_buf_id"))
      }
      let pr_count_u = r.read_u32_le("queue_submit.present_region_count")
      let pr_count = pr_count_u.reinterpret_as_int()
      if pr_count < 0 || r.remaining() < pr_count * 4 {
        raise TruncatedPayload("queue_submit.present_region_ids")
      }
      let present_region_ids : Array[UInt32] = []
      for _i = 0; _i < pr_count; _i = _i + 1 {
        present_region_ids.push(r.read_u32_le("queue_submit.present_region_id"))
      }
      ops.push(QueueSubmit(command_buffer_ids~, present_region_ids~))
    } else {
      raise UnknownOpTag(tag.to_int())
    }
  }
  if r.remaining() != 0 {
    raise TrailingBytes(r.remaining())
  }
  { version, ops, }
}

// ============================================================================
// FrameBatch Executor (1-FFI-Hop Execution on GpuState + GpuExecutor)
// ============================================================================

///|
fn resolve_view_ref(
  v : BatchViewRef,
  view_slots : Map[UInt32, UInt32],
) -> UInt32 raise GpuError {
  match v {
    TextureView(id) => id
    SurfaceViewSlot(slot) =>
      match view_slots.get(slot) {
        Some(view_handle) => view_handle
        None => fail("unknown surface view slot \{slot}")
      }
  }
}

///|
fn convert_ds_load(op : BatchDepthStencilLoadOp) -> LoadOp? {
  match op {
    Clear => Some(LoadOp::Clear)
    Load => Some(LoadOp::Load)
    Undefined => None
  }
}

///|
fn convert_ds_store(op : BatchDepthStencilStoreOp) -> StoreOp? {
  match op {
    Store => Some(StoreOp::Store)
    Discard => Some(StoreOp::Discard)
    Undefined => None
  }
}

///|
/// One `OP_END` command word, shared by every batch that auto-ends a pass.
let hgp1_end_word_bytes : Bytes = words_to_le_bytes([OP_END.to_double()])

///|
fn words_to_le_bytes(words : FixedArray[Double]) -> Bytes {
  let w = BatchByteWriter::new()
  for i = 0; i < words.length(); i = i + 1 {
    w.write_f64_le(words[i])
  }
  w.to_bytes()
}

///|
fn batch_ensure_encoder(
  state : GpuState,
  encoders : Map[UInt32, UInt32],
  encoder_id : UInt32,
) -> UInt32 raise GpuError {
  match encoders.get(encoder_id) {
    Some(h) => h
    None => {
      let h = state.encoders.insert({ label: None, ops: [], })
      encoders[encoder_id] = h
      h
    }
  }
}

///|
fn BatchByteReader::read_slice_view(
  self : BatchByteReader,
  len : Int32,
  ctx : String,
) -> BytesView raise FrameBatchError {
  self.require(len, ctx)
  let start = self.pos
  self.pos += len
  self.bytes[start:self.pos]
}

///|
fn last_f64_is_end(words_view : BytesView) -> Bool {
  let len = words_view.length()
  if len < 8 || len % 8 != 0 {
    return false
  }
  let base = len - 8
  let mut bits = 0UL
  for i = 0; i < 8; i = i + 1 {
    bits = bits | (words_view[base + i].to_uint().to_uint64() << (i * 8))
  }
  op_code(bits.reinterpret_as_double()) == OP_END
}

///|
/// Decodes `"HGP1"` wire bytes in a single zero-copy streaming pass and executes
/// all batched operations in 1 FFI hop.
pub fn[E : GpuExecutor] execute_frame_batch(
  state : GpuState,
  executor : E,
  bytes : BytesView,
) -> Json raise GpuError {
  try {
    let r = BatchByteReader::new(bytes)
    r.require(12, "HGP1 header")
    if r.read_u8("magic[0]") != HGP1_MAGIC_0 ||
      r.read_u8("magic[1]") != HGP1_MAGIC_1 ||
      r.read_u8("magic[2]") != HGP1_MAGIC_2 ||
      r.read_u8("magic[3]") != HGP1_MAGIC_3 {
      raise InvalidMagic
    }
    let version = r.read_u32_le("version")
    if version != HGP1_VERSION {
      raise UnsupportedVersion(version)
    }
    let op_count_u = r.read_u32_le("op_count")
    let op_count = op_count_u.reinterpret_as_int()
    if op_count < 0 || op_count > HGP1_MAX_BATCH_OPS {
      raise LimitExceeded("op_count \{op_count_u} exceeds HGP1_MAX_BATCH_OPS")
    }
    let view_slots : Map[UInt32, UInt32] = Map([])
    let encoders : Map[UInt32, UInt32] = Map([])
    let passes : Map[UInt32, StreamTarget] = Map([])
    let ended_passes : Map[UInt32, Bool] = Map([])
    let cmd_bufs : Map[UInt32, UInt32] = Map([])
    for _idx = 0; _idx < op_count; _idx = _idx + 1 {
      let tag = r.read_u8("op_tag")
      if tag == HGP1_TAG_WRITE_BUFFER {
        let buf_id = r.read_u32_le("write_buffer.buf_id")
        let offset = r.read_u64_le("write_buffer.offset")
        let plen_u = r.read_u32_le("write_buffer.payload_len")
        let plen = plen_u.reinterpret_as_int()
        if plen < 0 {
          raise LimitExceeded("write_buffer.payload_len exceeds Int32 range")
        }
        let payload_view = r.read_slice_view(plen, "write_buffer.payload")
        state.write_buffer(executor, buf_id, offset, payload_view)
      } else if tag == HGP1_TAG_ACQUIRE_REGION_VIEW {
        let view_slot_id = r.read_u32_le("acquire_region_view.view_slot_id")
        let region_id = r.read_u32_le("acquire_region_view.region_id")
        let label = r.read_utf8_str("acquire_region_view.label")
        let desc : TextureViewDescriptor? = if label.is_empty() {
          None
        } else {
          Some({
            label: Some(label),
            format: None,
            dimension: None,
            aspect: All,
            base_mip_level: 0,
            mip_level_count: None,
            base_array_layer: 0,
            array_layer_count: None,
          })
        }
        let view_handle = state.region_view(executor, region_id, desc)
        view_slots[view_slot_id] = view_handle
      } else if tag == HGP1_TAG_BEGIN_RENDER_PASS {
        let encoder_id = r.read_u32_le("begin_render_pass.encoder_id")
        let pass_id = r.read_u32_le("begin_render_pass.pass_id")
        let color_count_u = r.read_u32_le("begin_render_pass.color_count")
        let color_count = color_count_u.reinterpret_as_int()
        if color_count < 0 || color_count > HGP1_MAX_COLOR_ATTACHMENTS {
          raise LimitExceeded(
            "color_count \{color_count_u} exceeds HGP1_MAX_COLOR_ATTACHMENTS",
          )
        }
        let host_enc = batch_ensure_encoder(state, encoders, encoder_id)
        let colors : Array[ColorAttachment?] = []
        for _c = 0; _c < color_count; _c = _c + 1 {
          let view = resolve_view_ref(
            read_view_ref(r, "color_attachment.view"),
            view_slots,
          )
          let has_resolve = r.read_bool("color_attachment.has_resolve")
          let resolve_target = if has_resolve {
            Some(r.read_u32_le("color_attachment.resolve_target"))
          } else {
            None
          }
          let load = match r.read_u8("color_attachment.load_op").to_int() {
            0 => LoadOp::Clear
            1 => LoadOp::Load
            v => raise InvalidEnumValue("Invalid LoadOp \{v}")
          }
          let store = match r.read_u8("color_attachment.store_op").to_int() {
            0 => StoreOp::Store
            1 => StoreOp::Discard
            v => raise InvalidEnumValue("Invalid StoreOp \{v}")
          }
          let clear_r = r.read_f64_le("color_attachment.clear_r")
          let clear_g = r.read_f64_le("color_attachment.clear_g")
          let clear_b = r.read_f64_le("color_attachment.clear_b")
          let clear_a = r.read_f64_le("color_attachment.clear_a")
          colors.push(
            Some({
              view,
              resolve_target,
              load,
              store,
              clear: { r: clear_r, g: clear_g, b: clear_b, a: clear_a, },
            }),
          )
        }
        let has_ds = r.read_bool("begin_render_pass.has_depth_stencil")
        let ds : DepthStencilAttachment? = if has_ds {
          let view = resolve_view_ref(
            read_view_ref(r, "depth_stencil.view"),
            view_slots,
          )
          let d_load = read_ds_load(r, "depth_stencil.depth_load_op")
          let d_store = read_ds_store(r, "depth_stencil.depth_store_op")
          let d_clear = r.read_f32_le("depth_stencil.depth_clear_value")
          let d_ro = r.read_bool("depth_stencil.depth_read_only")
          let s_load = read_ds_load(r, "depth_stencil.stencil_load_op")
          let s_store = read_ds_store(r, "depth_stencil.stencil_store_op")
          let s_clear = r.read_u32_le("depth_stencil.stencil_clear_value")
          let s_ro = r.read_bool("depth_stencil.stencil_read_only")
          let depth : DepthOps? = match
            (convert_ds_load(d_load), convert_ds_store(d_store)) {
            (Some(load), Some(store)) if !d_ro =>
              Some({ load, store, clear_value: d_clear, })
            _ => None
          }
          let stencil : StencilOps? = match
            (convert_ds_load(s_load), convert_ds_store(s_store)) {
            (Some(load), Some(store)) if !s_ro =>
              Some({ load, store, clear_value: s_clear, })
            _ => None
          }
          Some({ view, depth, stencil, })
        } else {
          None
        }
        let host_pass = state.begin_render_pass({
          encoder: host_enc,
          label: None,
          color_attachments: colors,
          depth_stencil_attachment: ds,
          timestamp_writes: None,
          occlusion_query_set: None,
        })
        passes[pass_id] = StreamTarget::Render(encoder=host_enc, pass=host_pass)
        ended_passes[pass_id] = false
      } else if tag == HGP1_TAG_BEGIN_COMPUTE_PASS {
        let encoder_id = r.read_u32_le("begin_compute_pass.encoder_id")
        let pass_id = r.read_u32_le("begin_compute_pass.pass_id")
        let label = r.read_utf8_str("begin_compute_pass.label")
        let host_enc = batch_ensure_encoder(state, encoders, encoder_id)
        let host_pass = state.begin_compute_pass({
          encoder: host_enc,
          label: if label.is_empty() {
            None
          } else {
            Some(label)
          },
          timestamp_writes: None,
        })
        passes[pass_id] = StreamTarget::Compute(
          encoder=host_enc,
          pass=host_pass,
        )
        ended_passes[pass_id] = false
      } else if tag == HGP1_TAG_PASS_COMMANDS {
        let pass_id = r.read_u32_le("pass_commands.pass_id")
        let word_count_u = r.read_u32_le("pass_commands.word_count")
        let word_count = word_count_u.reinterpret_as_int()
        if word_count < 0 {
          raise LimitExceeded("word_count exceeds Int32 range")
        }
        let raw_view = r.read_slice_view(word_count * 8, "pass_commands.words")
        let target = match passes.get(pass_id) {
          Some(t) => t
          None => fail("unknown batch pass \{pass_id}")
        }
        ignore(state.pass_commands(executor, target, None, raw_view))
        if last_f64_is_end(raw_view) {
          ended_passes[pass_id] = true
        }
      } else if tag == HGP1_TAG_END_PASS_AND_FINISH {
        let encoder_id = r.read_u32_le("end_pass_and_finish.encoder_id")
        let pass_id = r.read_u32_le("end_pass_and_finish.pass_id")
        let command_buffer_id = r.read_u32_le(
          "end_pass_and_finish.command_buffer_id",
        )
        if !ended_passes.get(pass_id).unwrap_or(true) {
          if passes.get(pass_id) is Some(target) {
            ignore(
              state.pass_commands(
                executor,
                target,
                None,
                hgp1_end_word_bytes[:],
              ),
            )
            ended_passes[pass_id] = true
          }
        }
        if command_buffer_id != 0U {
          match encoders.get(encoder_id) {
            Some(host_enc) => {
              let cb = state.encoder_finish(executor, host_enc)
              encoders.remove(encoder_id)
              cmd_bufs[command_buffer_id] = cb
            }
            None => fail("unknown batch encoder \{encoder_id}")
          }
        }
      } else if tag == HGP1_TAG_QUEUE_SUBMIT {
        let cb_count_u = r.read_u32_le("queue_submit.cmd_buf_count")
        let cb_count = cb_count_u.reinterpret_as_int()
        if cb_count < 0 || r.remaining() < cb_count * 4 {
          raise TruncatedPayload("queue_submit.command_buffer_ids")
        }
        let resolved : Array[UInt32] = []
        for _i = 0; _i < cb_count; _i = _i + 1 {
          let cid = r.read_u32_le("queue_submit.cmd_buf_id")
          resolved.push(cmd_bufs.get(cid).unwrap_or(cid))
        }
        let pr_count_u = r.read_u32_le("queue_submit.present_region_count")
        let pr_count = pr_count_u.reinterpret_as_int()
        if pr_count < 0 || r.remaining() < pr_count * 4 {
          raise TruncatedPayload("queue_submit.present_region_ids")
        }
        for _i = 0; _i < pr_count; _i = _i + 1 {
          ignore(r.read_u32_le("queue_submit.present_region_id"))
        }
        state.submit(resolved)
      } else {
        raise UnknownOpTag(tag.to_int())
      }
    }
    if r.remaining() != 0 {
      raise TrailingBytes(r.remaining())
    }
    {
      "ops": Json::number(op_count.to_double()),
      "deferred": Json::number(state.deferred.length().to_double()),
      "serial": num64(state.submit_serial),
    }
  } catch {
    GpuError(_) as err => raise err
    err => fail("invalid HGP1 frame batch: \{err}")
  }
}

// ============================================================================
// JS ESM Bridge Functions (0 JS FFI)
// ============================================================================

///|
let batch_last_err_ref : Ref[String] = Ref("")

///|
pub fn bridge_last_error() -> String {
  batch_last_err_ref.val
}

///|
/// Validates `"HGP1"` payload bytes and returns decoded `op_count`, or `-1`.
pub fn bridge_validate_frame_batch(bytes : Bytes) -> Int32 {
  try {
    let batch = decode_frame_batch(bytes[:])
    batch_last_err_ref.val = ""
    batch.ops.length()
  } catch {
    err => {
      batch_last_err_ref.val = "\{err}"
      -1
    }
  }
}

///|
/// Decodes and re-encodes `"HGP1"` bytes for bit-exact cross-runtime tests.
pub fn bridge_roundtrip_frame_batch(bytes : Bytes) -> Bytes {
  try {
    let batch = decode_frame_batch(bytes[:])
    let out = encode_frame_batch(batch)
    batch_last_err_ref.val = ""
    out
  } catch {
    err => {
      batch_last_err_ref.val = "\{err}"
      b""
    }
  }
}

///|
/// Returns the op count encoded in valid `"HGP1"` bytes, or `-1`.
pub fn bridge_frame_batch_op_count(bytes : Bytes) -> Int32 {
  bridge_validate_frame_batch(bytes)
}

///|
/// Returns a concise JSON summary of a validated `"HGP1"` payload, or `""`.
pub fn bridge_frame_batch_summary_json(bytes : Bytes) -> String {
  try {
    let batch = decode_frame_batch(bytes[:])
    let sb = StringBuilder()
    sb.write_string("{\"version\":")
    sb.write_string(batch.version.to_string())
    sb.write_string(",\"opCount\":")
    sb.write_string(batch.ops.length().to_string())
    sb.write_string(",\"ops\":[")
    for i = 0; i < batch.ops.length(); i = i + 1 {
      if i > 0 {
        sb.write_char(',')
      }
      let tag_name = match batch.ops[i] {
        WriteBuffer(payload~, ..) => "WriteBuffer(\{payload.length()})"
        AcquireRegionView(view_slot_id~, region_id~, ..) =>
          "AcquireRegionView(\{view_slot_id},\{region_id})"
        BeginRenderPass(pass_id~, color_attachments~, depth_stencil~, ..) => {
          let ds_flag = if depth_stencil is None { 0 } else { 1 }
          "BeginRenderPass(\{pass_id},c=\{color_attachments.length()},ds=\{ds_flag})"
        }
        PassCommands(pass_id~, words~) => {
          let cmds = decode_batch_pass_commands(words)
          "PassCommands(\{pass_id},cmds=\{cmds.length()})"
        }
        BeginComputePass(pass_id~, ..) => "BeginComputePass(\{pass_id})"
        EndPassAndFinish(pass_id~, command_buffer_id~, ..) =>
          "EndPassAndFinish(\{pass_id},cb=\{command_buffer_id})"
        QueueSubmit(command_buffer_ids~, present_region_ids~) =>
          "QueueSubmit(cbs=\{command_buffer_ids.length()},present=\{present_region_ids.length()})"
      }
      sb.write_char('"')
      sb.write_string(tag_name)
      sb.write_char('"')
    }
    sb.write_string("]}")
    batch_last_err_ref.val = ""
    sb.to_string()
  } catch {
    err => {
      batch_last_err_ref.val = "\{err}"
      ""
    }
  }
}
