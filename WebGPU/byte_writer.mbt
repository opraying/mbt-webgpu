///|
/// - **Overlay**: builder-values
/// Reusable little-endian binary writer backed by `FixedArray[Byte]` for
/// zero-allocation uniform, vertex, and storage buffer uploads.
pub struct ByteWriter {
  priv mut buf : FixedArray[Byte]
  priv mut len : Int32
}

///|
/// Allocate a new `ByteWriter` with at least `capacity` initial bytes.
pub fn ByteWriter::new(capacity~ : Int32 = 64) -> ByteWriter {
  let cap = if capacity < 16 { 16 } else { capacity }
  { buf: FixedArray::make(cap, b'\x00'), len: 0, }
}

///|
/// Reset the written length to 0 while keeping the backing capacity for reuse.
pub fn ByteWriter::clear(self : ByteWriter) -> Unit {
  self.len = 0
}

///|
/// Return the number of bytes currently written.
pub fn ByteWriter::length(self : ByteWriter) -> Int32 {
  self.len
}

///|
/// Ensure capacity for at least `additional` more bytes without shrinking.
pub fn ByteWriter::reserve(self : ByteWriter, additional : Int32) -> Unit {
  if additional <= 0 {
    return
  }
  let needed = self.len + additional
  if needed <= self.buf.length() {
    return
  }
  let mut next_cap = self.buf.length() * 2
  if next_cap < 16 {
    next_cap = 16
  }
  while next_cap < needed {
    next_cap = next_cap * 2
  }
  let next = FixedArray::make(next_cap, b'\x00')
  for i = 0; i < self.len; i = i + 1 {
    next[i] = self.buf[i]
  }
  self.buf = next
}

///|
/// Append a single byte.
pub fn ByteWriter::put_u8(self : ByteWriter, v : Byte) -> Unit {
  self.reserve(1)
  self.buf[self.len] = v
  self.len += 1
}

///|
/// Append an unsigned 32-bit integer in little-endian order.
pub fn ByteWriter::put_u32(self : ByteWriter, v : UInt32) -> Unit {
  self.reserve(4)
  let p = self.len
  self.buf[p] = (v & 0xFFU).to_byte()
  self.buf[p + 1] = ((v >> 8) & 0xFFU).to_byte()
  self.buf[p + 2] = ((v >> 16) & 0xFFU).to_byte()
  self.buf[p + 3] = ((v >> 24) & 0xFFU).to_byte()
  self.len = p + 4
}

///|
/// Append a signed 32-bit integer in little-endian order.
pub fn ByteWriter::put_i32(self : ByteWriter, v : Int32) -> Unit {
  self.put_u32(v.reinterpret_as_uint())
}

///|
/// Append a 32-bit IEEE 754 float in little-endian order.
pub fn ByteWriter::put_f32(self : ByteWriter, v : Float) -> Unit {
  self.put_u32(v.reinterpret_as_uint())
}

///|
/// Convert a `Double` to `Float` and append it as 4 little-endian bytes.
pub fn ByteWriter::put_f32_double(self : ByteWriter, v : Double) -> Unit {
  self.put_f32(Float::from_double(v))
}

///|
/// Append a 2-component `vec2f` (`x`, `y`) as 8 little-endian bytes.
pub fn ByteWriter::put_f32x2(self : ByteWriter, x : Float, y : Float) -> Unit {
  self.reserve(8)
  self.put_f32(x)
  self.put_f32(y)
}

///|
/// Append a 4-component `vec4f` (`x`, `y`, `z`, `w`) as 16 little-endian bytes.
pub fn ByteWriter::put_f32x4(
  self : ByteWriter,
  x : Float,
  y : Float,
  z : Float,
  w : Float,
) -> Unit {
  self.reserve(16)
  self.put_f32(x)
  self.put_f32(y)
  self.put_f32(z)
  self.put_f32(w)
}

///|
/// Append a contiguous slice of 32-bit floats in little-endian order.
pub fn ByteWriter::put_f32_slice(
  self : ByteWriter,
  values : ArrayView[Float],
) -> Unit {
  let n = values.length()
  if n == 0 {
    return
  }
  self.reserve(n * 4)
  for v in values {
    let u = v.reinterpret_as_uint()
    let p = self.len
    self.buf[p] = (u & 0xFFU).to_byte()
    self.buf[p + 1] = ((u >> 8) & 0xFFU).to_byte()
    self.buf[p + 2] = ((u >> 16) & 0xFFU).to_byte()
    self.buf[p + 3] = ((u >> 24) & 0xFFU).to_byte()
    self.len = p + 4
  }
}

///|
/// Zero-copy `BytesView` over `[0, length)` of this writer's backing storage.
pub fn ByteWriter::bytes_view(self : ByteWriter) -> BytesView {
  self.buf.unsafe_reinterpret_as_bytes()[0:self.len]
}
