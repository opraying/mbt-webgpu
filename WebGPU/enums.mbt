///|
/// - **Overlay**: sum-view
/// WebGPU string enums. Constructor names are the webgpu.h enumerator suffixes
/// (`WGPUTextureFormat_RGBA8Unorm` -> `RGBA8Unorm`); a suffix that starts with
/// a digit gets a `D` prefix (`WGPUTextureViewDimension_2DArray` -> `D2Array`).
/// `parse` takes the WebGPU IDL string, `name` gives it back.

///|
/// The `GPUTextureFormat`s webgpu.rs accepts (`parse_format`).
#derive(Eq, Debug)
pub(all) enum TextureFormat {
  R8Unorm
  RG8Unorm
  R16Float
  RG16Float
  RGBA16Float
  R32Float
  RGBA32Float
  R32Uint
  R32Sint
  RGBA8Unorm
  RGBA8UnormSrgb
  RGBA8Uint
  RGBA8Sint
  BGRA8Unorm
  BGRA8UnormSrgb
  RGB10A2Unorm
  Depth16Unorm
  Depth24Plus
  Depth24PlusStencil8
  Depth32Float
  Stencil8
}

///|
pub fn TextureFormat::parse(name : String) -> TextureFormat? {
  match name {
    "rgba8unorm" => Some(RGBA8Unorm)
    "rgba8unorm-srgb" => Some(RGBA8UnormSrgb)
    "bgra8unorm" => Some(BGRA8Unorm)
    "bgra8unorm-srgb" => Some(BGRA8UnormSrgb)
    "r8unorm" => Some(R8Unorm)
    "rg8unorm" => Some(RG8Unorm)
    "r16float" => Some(R16Float)
    "rg16float" => Some(RG16Float)
    "rgba16float" => Some(RGBA16Float)
    "r32float" => Some(R32Float)
    "rgba32float" => Some(RGBA32Float)
    "r32uint" => Some(R32Uint)
    "r32sint" => Some(R32Sint)
    "rgba8uint" => Some(RGBA8Uint)
    "rgba8sint" => Some(RGBA8Sint)
    "rgb10a2unorm" => Some(RGB10A2Unorm)
    "depth16unorm" => Some(Depth16Unorm)
    "depth24plus" => Some(Depth24Plus)
    "depth24plus-stencil8" => Some(Depth24PlusStencil8)
    "depth32float" => Some(Depth32Float)
    "stencil8" => Some(Stencil8)
    _ => None
  }
}

///|
pub fn TextureFormat::name(self : TextureFormat) -> String {
  match self {
    R8Unorm => "r8unorm"
    RG8Unorm => "rg8unorm"
    R16Float => "r16float"
    RG16Float => "rg16float"
    RGBA16Float => "rgba16float"
    R32Float => "r32float"
    RGBA32Float => "rgba32float"
    R32Uint => "r32uint"
    R32Sint => "r32sint"
    RGBA8Unorm => "rgba8unorm"
    RGBA8UnormSrgb => "rgba8unorm-srgb"
    RGBA8Uint => "rgba8uint"
    RGBA8Sint => "rgba8sint"
    BGRA8Unorm => "bgra8unorm"
    BGRA8UnormSrgb => "bgra8unorm-srgb"
    RGB10A2Unorm => "rgb10a2unorm"
    Depth16Unorm => "depth16unorm"
    Depth24Plus => "depth24plus"
    Depth24PlusStencil8 => "depth24plus-stencil8"
    Depth32Float => "depth32float"
    Stencil8 => "stencil8"
  }
}

///|
pub fn TextureFormat::has_depth_aspect(self : TextureFormat) -> Bool {
  self is (Depth16Unorm | Depth24Plus | Depth24PlusStencil8 | Depth32Float)
}

///|
pub fn TextureFormat::has_stencil_aspect(self : TextureFormat) -> Bool {
  self is (Depth24PlusStencil8 | Stencil8)
}

///|
/// The formats a canvas (region) can be configured with (`parse_canvas_format`).
pub fn TextureFormat::is_canvas_format(self : TextureFormat) -> Bool {
  self
  is (RGBA8Unorm | RGBA8UnormSrgb | BGRA8Unorm | BGRA8UnormSrgb | RGBA16Float)
}

///|
fn parse_format(name : String) -> TextureFormat raise GpuError {
  match TextureFormat::parse(name) {
    Some(format) => format
    None => fail("unsupported texture format \{name}")
  }
}

///|
fn parse_canvas_format(name : String) -> TextureFormat raise GpuError {
  match TextureFormat::parse(name) {
    Some(format) if format.is_canvas_format() => format
    _ =>
      fail(
        "canvas format \{name} is not supported (rgba8unorm, bgra8unorm, rgba16float and their srgb variants)",
      )
  }
}

///|
#derive(Eq, Debug)
pub(all) enum VertexFormat {
  Uint8x2
  Uint8x4
  Sint8x2
  Sint8x4
  Unorm8x2
  Unorm8x4
  Snorm8x2
  Snorm8x4
  Uint16x2
  Uint16x4
  Sint16x2
  Sint16x4
  Unorm16x2
  Unorm16x4
  Snorm16x2
  Snorm16x4
  Float16x2
  Float16x4
  Float32
  Float32x2
  Float32x3
  Float32x4
  Uint32
  Uint32x2
  Uint32x3
  Uint32x4
  Sint32
  Sint32x2
  Sint32x3
  Sint32x4
}

///|
let vertex_formats : Array[(String, VertexFormat)] = [
  ("uint8x2", Uint8x2),
  ("uint8x4", Uint8x4),
  ("sint8x2", Sint8x2),
  ("sint8x4", Sint8x4),
  ("unorm8x2", Unorm8x2),
  ("unorm8x4", Unorm8x4),
  ("snorm8x2", Snorm8x2),
  ("snorm8x4", Snorm8x4),
  ("uint16x2", Uint16x2),
  ("uint16x4", Uint16x4),
  ("sint16x2", Sint16x2),
  ("sint16x4", Sint16x4),
  ("unorm16x2", Unorm16x2),
  ("unorm16x4", Unorm16x4),
  ("snorm16x2", Snorm16x2),
  ("snorm16x4", Snorm16x4),
  ("float16x2", Float16x2),
  ("float16x4", Float16x4),
  ("float32", Float32),
  ("float32x2", Float32x2),
  ("float32x3", Float32x3),
  ("float32x4", Float32x4),
  ("uint32", Uint32),
  ("uint32x2", Uint32x2),
  ("uint32x3", Uint32x3),
  ("uint32x4", Uint32x4),
  ("sint32", Sint32),
  ("sint32x2", Sint32x2),
  ("sint32x3", Sint32x3),
  ("sint32x4", Sint32x4),
]

///|
pub fn VertexFormat::parse(name : String) -> VertexFormat? {
  for entry in vertex_formats {
    if entry.0 == name {
      return Some(entry.1)
    }
  }
  None
}

///|
pub fn VertexFormat::name(self : VertexFormat) -> String {
  for entry in vertex_formats {
    if entry.1 == self {
      return entry.0
    }
  }
  abort("unreachable vertex format")
}

///|
#derive(Eq, Debug)
pub(all) enum PrimitiveTopology {
  PointList
  LineList
  LineStrip
  TriangleList
  TriangleStrip
}

///|
pub fn PrimitiveTopology::parse(name : String) -> PrimitiveTopology? {
  match name {
    "point-list" => Some(PointList)
    "line-list" => Some(LineList)
    "line-strip" => Some(LineStrip)
    "triangle-list" => Some(TriangleList)
    "triangle-strip" => Some(TriangleStrip)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum IndexFormat {
  Uint16
  Uint32
}

///|
pub fn IndexFormat::parse(name : String) -> IndexFormat? {
  match name {
    "uint16" => Some(Uint16)
    "uint32" => Some(Uint32)
    _ => None
  }
}

///|
pub fn IndexFormat::name(self : IndexFormat) -> String {
  match self {
    Uint16 => "uint16"
    Uint32 => "uint32"
  }
}

///|
#derive(Eq, Debug)
pub(all) enum FrontFace {
  CCW
  CW
}

///|
/// `WGPUCullMode_None` is `NoCull`: `None` would shadow `Option::None`.
#derive(Eq, Debug)
pub(all) enum CullMode {
  NoCull
  Front
  Back
}

///|
#derive(Eq, Debug)
pub(all) enum CompareFunction {
  Never
  Less
  Equal
  LessEqual
  Greater
  NotEqual
  GreaterEqual
  Always
}

///|
pub fn CompareFunction::parse(name : String) -> CompareFunction? {
  match name {
    "never" => Some(Never)
    "less" => Some(Less)
    "equal" => Some(Equal)
    "less-equal" => Some(LessEqual)
    "greater" => Some(Greater)
    "not-equal" => Some(NotEqual)
    "greater-equal" => Some(GreaterEqual)
    "always" => Some(Always)
    _ => None
  }
}

///|
fn parse_compare(name : String) -> CompareFunction raise GpuError {
  match CompareFunction::parse(name) {
    Some(compare) => compare
    None => fail("unsupported compare function \{name}")
  }
}

///|
#derive(Eq, Debug)
pub(all) enum BlendFactor {
  Zero
  One
  Src
  OneMinusSrc
  SrcAlpha
  OneMinusSrcAlpha
  Dst
  OneMinusDst
  DstAlpha
  OneMinusDstAlpha
  SrcAlphaSaturated
  Constant
  OneMinusConstant
}

///|
pub fn BlendFactor::parse(name : String) -> BlendFactor? {
  match name {
    "zero" => Some(Zero)
    "one" => Some(One)
    "src" => Some(Src)
    "one-minus-src" => Some(OneMinusSrc)
    "src-alpha" => Some(SrcAlpha)
    "one-minus-src-alpha" => Some(OneMinusSrcAlpha)
    "dst" => Some(Dst)
    "one-minus-dst" => Some(OneMinusDst)
    "dst-alpha" => Some(DstAlpha)
    "one-minus-dst-alpha" => Some(OneMinusDstAlpha)
    "src-alpha-saturated" => Some(SrcAlphaSaturated)
    "constant" => Some(Constant)
    "one-minus-constant" => Some(OneMinusConstant)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum BlendOperation {
  Add
  Subtract
  ReverseSubtract
  Min
  Max
}

///|
pub fn BlendOperation::parse(name : String) -> BlendOperation? {
  match name {
    "add" => Some(Add)
    "subtract" => Some(Subtract)
    "reverse-subtract" => Some(ReverseSubtract)
    "min" => Some(Min)
    "max" => Some(Max)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum StencilOperation {
  Keep
  Zero
  Replace
  Invert
  IncrementClamp
  DecrementClamp
  IncrementWrap
  DecrementWrap
}

///|
pub fn StencilOperation::parse(name : String) -> StencilOperation? {
  match name {
    "keep" => Some(Keep)
    "zero" => Some(Zero)
    "replace" => Some(Replace)
    "invert" => Some(Invert)
    "increment-clamp" => Some(IncrementClamp)
    "decrement-clamp" => Some(DecrementClamp)
    "increment-wrap" => Some(IncrementWrap)
    "decrement-wrap" => Some(DecrementWrap)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum LoadOp {
  Load
  Clear
}

///|
/// webgpu.rs: anything but `"load"` clears.
fn load_op_of(name : String?) -> LoadOp {
  if name == Some("load") {
    Load
  } else {
    Clear
  }
}

///|
#derive(Eq, Debug)
pub(all) enum StoreOp {
  Store
  Discard
}

///|
/// webgpu.rs: anything but `"discard"` stores.
fn store_op_of(name : String?) -> StoreOp {
  if name == Some("discard") {
    Discard
  } else {
    Store
  }
}

///|
#derive(Eq, Debug)
pub(all) enum TextureViewDimension {
  D1
  D2
  D2Array
  Cube
  CubeArray
  D3
}

///|
pub fn TextureViewDimension::parse(name : String) -> TextureViewDimension? {
  match name {
    "1d" => Some(D1)
    "2d" => Some(D2)
    "2d-array" => Some(D2Array)
    "cube" => Some(Cube)
    "cube-array" => Some(CubeArray)
    "3d" => Some(D3)
    _ => None
  }
}

///|
fn parse_view_dimension(name : String) -> TextureViewDimension raise GpuError {
  match TextureViewDimension::parse(name) {
    Some(dimension) => dimension
    None => fail("unsupported texture view dimension \{name}")
  }
}

///|
#derive(Eq, Debug)
pub(all) enum TextureDimension {
  D1
  D2
  D3
}

///|
pub fn TextureDimension::parse(name : String) -> TextureDimension? {
  match name {
    "1d" => Some(D1)
    "2d" => Some(D2)
    "3d" => Some(D3)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum TextureAspect {
  All
  StencilOnly
  DepthOnly
}

///|
#derive(Eq, Debug)
pub(all) enum BufferBindingType {
  Uniform
  Storage
  ReadOnlyStorage
}

///|
#derive(Eq, Debug)
pub(all) enum SamplerBindingType {
  Filtering
  NonFiltering
  Comparison
}

///|
#derive(Eq, Debug)
pub(all) enum TextureSampleType {
  Float
  UnfilterableFloat
  Depth
  Sint
  Uint
}

///|
#derive(Eq, Debug)
pub(all) enum StorageTextureAccess {
  WriteOnly
  ReadOnly
  ReadWrite
}

///|
#derive(Eq, Debug)
pub(all) enum AddressMode {
  ClampToEdge
  Repeat
  MirrorRepeat
}

///|
#derive(Eq, Debug)
pub(all) enum FilterMode {
  Nearest
  Linear
}

///|
#derive(Eq, Debug)
pub(all) enum MipmapFilterMode {
  Nearest
  Linear
}

///|
#derive(Eq, Debug)
pub(all) enum VertexStepMode {
  Vertex
  Instance
}

///|
#derive(Eq, Debug)
pub(all) enum QueryType {
  Occlusion
  Timestamp
}

///|
pub fn QueryType::parse(name : String) -> QueryType? {
  match name {
    "occlusion" => Some(Occlusion)
    "timestamp" => Some(Timestamp)
    _ => None
  }
}

///|
#derive(Eq, Debug)
pub(all) enum ShaderStage {
  Vertex
  Fragment
  Compute
}

///|
pub fn ShaderStage::attribute(self : ShaderStage) -> String {
  match self {
    Vertex => "@vertex"
    Fragment => "@fragment"
    Compute => "@compute"
  }
}

///|
/// `GPUBufferUsage` bits (same values in webgpu.h `WGPUBufferUsage_*`).
pub const BUFFER_MAP_READ : UInt32 = 0x0001

///|
pub const BUFFER_MAP_WRITE : UInt32 = 0x0002

///|
pub const BUFFER_COPY_SRC : UInt32 = 0x0004

///|
pub const BUFFER_COPY_DST : UInt32 = 0x0008

///|
pub const BUFFER_INDEX : UInt32 = 0x0010

///|
pub const BUFFER_VERTEX : UInt32 = 0x0020

///|
pub const BUFFER_UNIFORM : UInt32 = 0x0040

///|
pub const BUFFER_STORAGE : UInt32 = 0x0080

///|
pub const BUFFER_INDIRECT : UInt32 = 0x0100

///|
pub const BUFFER_QUERY_RESOLVE : UInt32 = 0x0200

///|
const BUFFER_KNOWN_BITS : UInt32 = 0x03ff

///|
/// `GPUTextureUsage` bits.
pub const TEXTURE_COPY_SRC : UInt32 = 0x01

///|
pub const TEXTURE_COPY_DST : UInt32 = 0x02

///|
pub const TEXTURE_BINDING : UInt32 = 0x04

///|
pub const TEXTURE_STORAGE_BINDING : UInt32 = 0x08

///|
pub const TEXTURE_RENDER_ATTACHMENT : UInt32 = 0x10

///|
const TEXTURE_KNOWN_BITS : UInt32 = 0x1f

///|
/// `GPUShaderStage` bits.
pub const STAGE_VERTEX : UInt32 = 0x1

///|
pub const STAGE_FRAGMENT : UInt32 = 0x2

///|
pub const STAGE_COMPUTE : UInt32 = 0x4

///|
/// `GPUColorWrite.ALL`.
pub const COLOR_WRITE_ALL : UInt32 = 0xf

///|
/// Swapchain presentation synchronization mode for a `GpuCanvasContext`.
#derive(Eq, Debug)
pub(all) enum PresentMode {
  AutoVsync
  Fifo
  FifoRelaxed
  Mailbox
  Immediate
}

///|
/// Parse a WebGPU-style presentation mode string (`"auto-vsync"`, `"fifo"`,
/// `"fifo-relaxed"`, `"mailbox"`, or `"immediate"`).
pub fn PresentMode::parse(name : String) -> PresentMode? {
  match name.to_lower() {
    "auto-vsync" | "auto" => Some(AutoVsync)
    "fifo" => Some(Fifo)
    "fifo-relaxed" => Some(FifoRelaxed)
    "mailbox" => Some(Mailbox)
    "immediate" => Some(Immediate)
    _ => None
  }
}

///|
/// Return the canonical lowercase name of this presentation mode.
pub fn PresentMode::name(self : PresentMode) -> String {
  match self {
    AutoVsync => "auto-vsync"
    Fifo => "fifo"
    FifoRelaxed => "fifo-relaxed"
    Mailbox => "mailbox"
    Immediate => "immediate"
  }
}
