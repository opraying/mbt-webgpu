///|
/// Enum and descriptor conversion helpers between `@gpu` and `@WebGPU` (`supported_targets = "js"`).

///|
fn js_err(e : @JsRuntime.JsError) -> @gpu.GpuError {
  @gpu.GpuError::GpuError("\{e}")
}

///|
fn bytes_from_view(data : BytesView) -> Bytes {
  Bytes::makei(data.length(), fn(i) { data[i] })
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
fn to_web_load_op(op : @gpu.LoadOp) -> @WebGPU.GPULoadOp {
  match op {
    Load => @WebGPU.GPULoadOp::Load
    Clear => @WebGPU.GPULoadOp::Clear
  }
}

///|
fn to_web_store_op(op : @gpu.StoreOp) -> @WebGPU.GPUStoreOp {
  match op {
    Store => @WebGPU.GPUStoreOp::Store
    Discard => @WebGPU.GPUStoreOp::Discard
  }
}

///|
fn to_web_topology(t : @gpu.PrimitiveTopology) -> @WebGPU.GPUPrimitiveTopology {
  match t {
    PointList => @WebGPU.GPUPrimitiveTopology::PointList
    LineList => @WebGPU.GPUPrimitiveTopology::LineList
    LineStrip => @WebGPU.GPUPrimitiveTopology::LineStrip
    TriangleList => @WebGPU.GPUPrimitiveTopology::TriangleList
    TriangleStrip => @WebGPU.GPUPrimitiveTopology::TriangleStrip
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
fn to_web_view_dimension(
  dim : @gpu.TextureViewDimension,
) -> @WebGPU.GPUTextureViewDimension {
  match dim {
    D1 => @WebGPU.GPUTextureViewDimension::V1d
    D2 => @WebGPU.GPUTextureViewDimension::V2d
    D2Array => @WebGPU.GPUTextureViewDimension::V2dArray
    Cube => @WebGPU.GPUTextureViewDimension::Cube
    CubeArray => @WebGPU.GPUTextureViewDimension::CubeArray
    D3 => @WebGPU.GPUTextureViewDimension::V3d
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

///|
fn to_web_aspect(aspect : @gpu.TextureAspect) -> @WebGPU.GPUTextureAspect {
  match aspect {
    All => @WebGPU.GPUTextureAspect::All
    StencilOnly => @WebGPU.GPUTextureAspect::StencilOnly
    DepthOnly => @WebGPU.GPUTextureAspect::DepthOnly
  }
}
