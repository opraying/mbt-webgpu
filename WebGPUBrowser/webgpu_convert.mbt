///|
/// Enum and descriptor conversion helpers between `@gpu` and `@WebGPU` (`supported_targets = "js"`).

///|
fn js_err(e : @JsRuntime.JsError) -> @gpu.GpuError {
  @gpu.GpuError::GpuError("\{e}")
}

///|
extern "js" fn js_new_obj() -> @JsRuntime.Any =
  #| () => ({})

///|
extern "js" fn js_new_arr() -> @JsRuntime.Any =
  #| () => []

///|
extern "js" fn js_arr_push(arr : @JsRuntime.Any, v : @JsRuntime.Any) -> Unit =
  #| (a, v) => { a.push(v); }

///|
extern "js" fn js_u32(v : UInt32) -> @JsRuntime.Any =
  #| (v) => (v >>> 0)

///|
extern "js" fn js_set(
  obj : @JsRuntime.Any,
  key : String,
  val : @JsRuntime.Any,
) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_str(
  obj : @JsRuntime.Any,
  key : String,
  val : String,
) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_bool(
  obj : @JsRuntime.Any,
  key : String,
  val : Bool,
) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_int(
  obj : @JsRuntime.Any,
  key : String,
  val : Int32,
) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_set_u32(
  obj : @JsRuntime.Any,
  key : String,
  val : UInt32,
) -> Unit =
  #| (o, k, v) => { o[k] = (v >>> 0); }

///|
extern "js" fn js_set_f64(
  obj : @JsRuntime.Any,
  key : String,
  val : Double,
) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
extern "js" fn js_bytes_subarray(
  bytes : Bytes,
  start : Int32,
  end : Int32,
) -> @JsRuntime.Any =
  #| (b, s, e) => b.subarray(s, e)

///|
fn bytes_view_to_uint8array(data : BytesView) -> @JsRuntime.Any {
  let start = data.start_offset()
  js_bytes_subarray(data.data(), start, start + data.length())
}

///|
extern "js" fn js_gpu_error_kind_code(err : @JsRuntime.Any) -> Int32 =
  #| (e) => {
  #|   const name = e && e.constructor && e.constructor.name ? String(e.constructor.name) : '';
  #|   if (name === 'GPUOutOfMemoryError') return 1;
  #|   if (name === 'GPUInternalError') return 2;
  #|   return 0;
  #| }

///|
extern "js" fn js_gpu_error_message(err : @JsRuntime.Any) -> String =
  #| (e) => (e && typeof e.message === 'string') ? e.message : String(e)

///|
fn gpu_error_kind_from_js(err : @JsRuntime.Any) -> @gpu.GpuErrorKind {
  match js_gpu_error_kind_code(err) {
    1 => @gpu.GpuErrorKind::OutOfMemory
    2 => @gpu.GpuErrorKind::Internal
    _ => @gpu.GpuErrorKind::Validation
  }
}

///|
fn to_web_compare_str(fn_ : @gpu.CompareFunction) -> String {
  match fn_ {
    Never => "never"
    Less => "less"
    Equal => "equal"
    LessEqual => "less-equal"
    Greater => "greater"
    NotEqual => "not-equal"
    GreaterEqual => "greater-equal"
    Always => "always"
  }
}

///|
fn to_web_stencil_op_str(op : @gpu.StencilOperation) -> String {
  match op {
    Keep => "keep"
    Zero => "zero"
    Replace => "replace"
    Invert => "invert"
    IncrementClamp => "increment-clamp"
    DecrementClamp => "decrement-clamp"
    IncrementWrap => "increment-wrap"
    DecrementWrap => "decrement-wrap"
  }
}

///|
fn to_web_stencil_face_obj(face : @gpu.StencilFaceState) -> @JsRuntime.Any {
  let o = js_new_obj()
  js_set_str(o, "compare", to_web_compare_str(face.compare))
  js_set_str(o, "failOp", to_web_stencil_op_str(face.fail_op))
  js_set_str(o, "depthFailOp", to_web_stencil_op_str(face.depth_fail_op))
  js_set_str(o, "passOp", to_web_stencil_op_str(face.pass_op))
  o
}

///|
fn to_web_load_op_str(op : @gpu.LoadOp) -> String {
  match op {
    Load => "load"
    Clear => "clear"
  }
}

///|
fn to_web_store_op_str(op : @gpu.StoreOp) -> String {
  match op {
    Store => "store"
    Discard => "discard"
  }
}

///|
fn to_web_topology_str(t : @gpu.PrimitiveTopology) -> String {
  match t {
    PointList => "point-list"
    LineList => "line-list"
    LineStrip => "line-strip"
    TriangleList => "triangle-list"
    TriangleStrip => "triangle-strip"
  }
}

///|
fn to_web_index_format_str(fmt : @gpu.IndexFormat) -> String {
  match fmt {
    Uint16 => "uint16"
    Uint32 => "uint32"
  }
}

///|
fn to_web_aspect_str(aspect : @gpu.TextureAspect) -> String {
  match aspect {
    All => "all"
    StencilOnly => "stencil-only"
    DepthOnly => "depth-only"
  }
}

///|
fn to_web_view_desc_obj(
  d : @gpu.TextureViewDescriptor,
) -> @JsRuntime.Any raise @gpu.GpuError {
  let o = js_new_obj()
  match d.label {
    Some(l) => js_set_str(o, "label", l)
    None => ()
  }
  match d.format {
    Some(f) => {
      let _ = to_web_texture_format(f)
      js_set_str(o, "format", f.name())
    }
    None => ()
  }
  match d.dimension {
    Some(dim) => js_set_str(o, "dimension", to_web_view_dim_str(dim))
    None => ()
  }
  js_set_str(o, "aspect", to_web_aspect_str(d.aspect))
  js_set_u32(o, "baseMipLevel", d.base_mip_level)
  match d.mip_level_count {
    Some(c) => js_set_u32(o, "mipLevelCount", c)
    None => ()
  }
  js_set_u32(o, "baseArrayLayer", d.base_array_layer)
  match d.array_layer_count {
    Some(c) => js_set_u32(o, "arrayLayerCount", c)
    None => ()
  }
  o
}

///|
fn to_web_texture_format(
  fmt : @gpu.TextureFormat,
) -> @WebGPU.GPUTextureFormat raise @gpu.GpuError {
  match @WebGPU.GPUTextureFormat::from_string(fmt.name()) {
    Some(f) => f
    None =>
      raise @gpu.GpuError::GpuError("unsupported WebGPU format \{fmt.name()}")
  }
}

///|
fn to_web_address_mode(mode : @gpu.AddressMode) -> @WebGPU.GPUAddressMode {
  match mode {
    ClampToEdge => @WebGPU.GPUAddressMode::ClampToEdge
    Repeat => @WebGPU.GPUAddressMode::Repeat
    MirrorRepeat => @WebGPU.GPUAddressMode::MirrorRepeat
  }
}

///|
fn to_web_filter_mode(mode : @gpu.FilterMode) -> @WebGPU.GPUFilterMode {
  match mode {
    Nearest => @WebGPU.GPUFilterMode::Nearest
    Linear => @WebGPU.GPUFilterMode::Linear
  }
}

///|
fn to_web_mipmap_filter(
  mode : @gpu.MipmapFilterMode,
) -> @WebGPU.GPUMipmapFilterMode {
  match mode {
    Nearest => @WebGPU.GPUMipmapFilterMode::Nearest
    Linear => @WebGPU.GPUMipmapFilterMode::Linear
  }
}

///|
fn to_web_compare(fn_ : @gpu.CompareFunction) -> @WebGPU.GPUCompareFunction {
  match fn_ {
    Never => @WebGPU.GPUCompareFunction::Never
    Less => @WebGPU.GPUCompareFunction::Less
    Equal => @WebGPU.GPUCompareFunction::Equal
    LessEqual => @WebGPU.GPUCompareFunction::LessEqual
    Greater => @WebGPU.GPUCompareFunction::Greater
    NotEqual => @WebGPU.GPUCompareFunction::NotEqual
    GreaterEqual => @WebGPU.GPUCompareFunction::GreaterEqual
    Always => @WebGPU.GPUCompareFunction::Always
  }
}

///|
fn to_web_blend_factor(f : @gpu.BlendFactor) -> String {
  match f {
    Zero => "zero"
    One => "one"
    Src => "src"
    OneMinusSrc => "one-minus-src"
    SrcAlpha => "src-alpha"
    OneMinusSrcAlpha => "one-minus-src-alpha"
    Dst => "dst"
    OneMinusDst => "one-minus-dst"
    DstAlpha => "dst-alpha"
    OneMinusDstAlpha => "one-minus-dst-alpha"
    SrcAlphaSaturated => "src-alpha-saturated"
    Constant => "constant"
    OneMinusConstant => "one-minus-constant"
  }
}

///|
fn to_web_blend_op(op : @gpu.BlendOperation) -> String {
  match op {
    Add => "add"
    Subtract => "subtract"
    ReverseSubtract => "reverse-subtract"
    Min => "min"
    Max => "max"
  }
}

///|
fn to_web_index_format(fmt : @gpu.IndexFormat) -> @WebGPU.GPUIndexFormat {
  match fmt {
    Uint16 => @WebGPU.GPUIndexFormat::Uint16
    Uint32 => @WebGPU.GPUIndexFormat::Uint32
  }
}

///|
fn to_web_view_dim_str(dim : @gpu.TextureViewDimension) -> String {
  match dim {
    D1 => "1d"
    D2 => "2d"
    D2Array => "2d-array"
    Cube => "cube"
    CubeArray => "cube-array"
    D3 => "3d"
  }
}

///|
fn to_web_texture_dim(
  dim : @gpu.TextureDimension,
) -> @WebGPU.GPUTextureDimension {
  match dim {
    D1 => @WebGPU.GPUTextureDimension::V1d
    D2 => @WebGPU.GPUTextureDimension::V2d
    D3 => @WebGPU.GPUTextureDimension::V3d
  }
}
