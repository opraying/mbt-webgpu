///|
/// - **Overlay**: builder-values
/// Field readers with serde_json's semantics, so a descriptor decodes the way
/// webgpu.rs read it: `as_u64` is a non-negative whole number, `as_i64` any
/// whole number, absent and wrong-typed values fall back to the default where
/// the Rust code used `unwrap_or`.

///|
const MAX_SAFE : Double = 9007199254740992.0

///|
fn field(value : Json, key : String) -> Json? {
  match value {
    Object(map) => map.get(key)
    _ => None
  }
}

///|
/// Present and not `null`.
fn present(value : Json, key : String) -> Json? {
  match field(value, key) {
    Some(Null) | None => None
    other => other
  }
}

///|
fn json_u64(value : Json) -> UInt64? {
  match value {
    Number(n, ..) if n >= 0.0 && n == n.floor() && n <= 18446744073709551615.0 =>
      Some(n.to_uint64())
    _ => None
  }
}

///|
fn json_i64(value : Json) -> Int64? {
  match value {
    Number(n, ..) if n == n.floor() && n.abs() <= 9223372036854775807.0 =>
      Some(n.to_int64())
    _ => None
  }
}

///|
fn json_f64(value : Json) -> Double? {
  match value {
    Number(n, ..) => Some(n)
    _ => None
  }
}

///|
fn json_bool(value : Json) -> Bool? {
  match value {
    True => Some(true)
    False => Some(false)
    _ => None
  }
}

///|
fn json_str(value : Json) -> String? {
  match value {
    String(s) => Some(s)
    _ => None
  }
}

///|
fn opt_u64(value : Json, key : String) -> UInt64? {
  field(value, key).bind(json_u64)
}

///|
fn u64_or(value : Json, key : String, default : UInt64) -> UInt64 {
  opt_u64(value, key).unwrap_or(default)
}

///|
/// `as_u64().unwrap_or(default) as u32`.
fn u32_or(value : Json, key : String, default : UInt32) -> UInt32 {
  match opt_u64(value, key) {
    Some(n) => n.to_uint()
    None => default
  }
}

///|
fn opt_u32(value : Json, key : String) -> UInt32? {
  opt_u64(value, key).map(fn(n) { n.to_uint() })
}

///|
fn u32_field(value : Json, key : String) -> UInt32 raise GpuError {
  match opt_u64(value, key) {
    Some(n) => n.to_uint()
    None => fail("missing \{key}")
  }
}

///|
fn i64_or(value : Json, key : String, default : Int64) -> Int64 {
  field(value, key).bind(json_i64).unwrap_or(default)
}

///|
fn f64_or(value : Json, key : String, default : Double) -> Double {
  field(value, key).bind(json_f64).unwrap_or(default)
}

///|
fn bool_or(value : Json, key : String, default : Bool) -> Bool {
  field(value, key).bind(json_bool).unwrap_or(default)
}

///|
fn opt_string(value : Json, key : String) -> String? {
  field(value, key).bind(json_str)
}

///|
fn string_field(value : Json, key : String) -> String raise GpuError {
  match opt_string(value, key) {
    Some(s) => s
    None => fail("missing \{key}")
  }
}

///|
/// An optional u32: `null` and absent are the same, anything else must be a
/// number.
fn optional_u32(value : Json, key : String) -> UInt32? raise GpuError {
  match field(value, key) {
    None | Some(Null) => None
    Some(item) =>
      match json_u64(item) {
        Some(n) => Some(n.to_uint())
        None => fail("\{key} must be a number")
      }
  }
}

///|
/// `GPUOrigin2D` written as `[x, y]` or `{x, y}`; an omitted coordinate is 0.
fn origin_from_json(value : Json) -> (UInt32, UInt32) {
  match value {
    Array(items) => {
      let at = fn(i : Int32) -> UInt32 {
        match items.get(i).bind(json_u64) {
          Some(n) => n.to_uint()
          None => 0
        }
      }
      (at(0), at(1))
    }
    _ => (u32_or(value, "x", 0), u32_or(value, "y", 0))
  }
}

///|
/// A four-channel color written as `[r, g, b, a]`; missing channels are 0.
fn color_from_json(value : Json?) -> Color {
  let out = [0.0, 0.0, 0.0, 0.0]
  match value {
    Some(Array(items)) =>
      for i, item in items {
        if i >= 4 {
          break
        }
        out[i] = json_f64(item).unwrap_or(0.0)
      }
    _ => ()
  }
  { r: out[0], g: out[1], b: out[2], a: out[3], }
}
