///|
/// - **Overlay**: builder-values
/// The entry names a WGSL source declares, per stage.
#derive(Eq, Debug)
pub(all) struct ShaderEntryPoints {
  vertex : Array[String]
  fragment : Array[String]
  compute : Array[String]
}

///|
fn is_token_char(c : Char) -> Bool {
  c.is_ascii_alphabetic() ||
  c.is_numeric() ||
  c == '_' ||
  c == '@' ||
  (c.to_int() > 0x7f && !c.is_whitespace() && !c.is_control())
}

///|
/// A token scan, not a parser (webgpu.rs `scan_entry_points`): the only
/// question is which identifier follows an entry-point attribute and a `fn`
/// keyword, and WGSL requires exactly that sequence. Splitting on every
/// character that cannot appear in an identifier keeps `@vertex` whole and
/// drops punctuation. TypeGPU names entry points only in the WGSL, so a
/// pipeline without `entryPoint` is resolved from this.
pub fn scan_entry_points(source : String) -> ShaderEntryPoints {
  let points = { vertex: [], fragment: [], compute: [], }
  let mut pending : ShaderStage? = None
  let mut expect_name = false
  let token = StringBuilder()
  let flush = fn() {
    let text = token.to_string()
    token.reset()
    if text.is_empty() {
      return
    }
    if expect_name {
      match pending {
        Some(Vertex) => points.vertex.push(text)
        Some(Fragment) => points.fragment.push(text)
        Some(Compute) => points.compute.push(text)
        None => ()
      }
      pending = None
      expect_name = false
      return
    }
    match text {
      "@vertex" => pending = Some(Vertex)
      "@fragment" => pending = Some(Fragment)
      "@compute" => pending = Some(Compute)
      "fn" => expect_name = pending is Some(_)
      _ => ()
    }
  }
  let chars = source.to_array()
  let n = chars.length()
  let mut i = 0
  let mut block_depth = 0
  let mut in_line_comment = false
  while i < n {
    let c = chars[i]
    if in_line_comment {
      if c == '\n' {
        in_line_comment = false
      }
      i += 1
      continue
    }
    if block_depth > 0 {
      if c == '/' && i + 1 < n && chars[i + 1] == '*' {
        block_depth += 1
        i += 2
        continue
      }
      if c == '*' && i + 1 < n && chars[i + 1] == '/' {
        block_depth -= 1
        i += 2
        continue
      }
      i += 1
      continue
    }
    if c == '/' && i + 1 < n && chars[i + 1] == '/' {
      flush()
      in_line_comment = true
      i += 2
      continue
    }
    if c == '/' && i + 1 < n && chars[i + 1] == '*' {
      flush()
      block_depth = 1
      i += 2
      continue
    }
    if is_token_char(c) {
      token.write_char(c)
    } else {
      flush()
    }
    i += 1
  }
  flush()
  points
}

///|
/// The entry point a pipeline stage uses: an explicit non-empty name wins,
/// otherwise the module's single entry for that stage. Several without a
/// name is an error rather than a guess.
pub fn ShaderEntryPoints::select(
  self : ShaderEntryPoints,
  shader : UInt32,
  stage : ShaderStage,
  explicit : String?,
) -> String raise GpuError {
  if explicit is Some(name) && !name.is_empty() {
    return name
  }
  let candidates = match stage {
    Vertex => self.vertex
    Fragment => self.fragment
    Compute => self.compute
  }
  match candidates.length() {
    1 => candidates[0]
    0 =>
      fail(
        "shader module \{shader} declares no \{stage.attribute()} entry point",
      )
    n =>
      fail(
        "shader module \{shader} declares \{n} \{stage.attribute()} entry points; name one",
      )
  }
}
