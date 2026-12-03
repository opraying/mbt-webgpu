///|
/// - **Overlay**: builder-values
/// Typed WebGPU descriptors, decoded from the JSON `webgpu/src/webgpu.ts`
/// sends. Field names follow webgpu.h (`WGPU*Descriptor`) in snake case;
/// defaults are the ones webgpu.rs applied.

///|
#derive(Eq, Debug)
pub(all) struct Color {
  r : Double
  g : Double
  b : Double
  a : Double
}

///|
/// `GPUTextureViewDescriptor`. `None` fields take the texture's own values.
#derive(Eq, Debug)
pub(all) struct TextureViewDescriptor {
  label : String?
  format : TextureFormat?
  dimension : TextureViewDimension?
  aspect : TextureAspect
  base_mip_level : UInt32
  mip_level_count : UInt32?
  base_array_layer : UInt32
  array_layer_count : UInt32?
}

///|
/// The resource class of one bind group layout entry.
#derive(Eq, Debug)
pub(all) enum BindingLayout {
  Buffer(BufferBindingType)
  Sampler(SamplerBindingType)
  Texture(
    sample_type~ : TextureSampleType,
    view_dimension~ : TextureViewDimension,
    multisampled~ : Bool,
  )
  StorageTexture(
    format~ : TextureFormat,
    access~ : StorageTextureAccess,
    view_dimension~ : TextureViewDimension,
  )
}

///|
#derive(Eq, Debug)
pub(all) struct BindGroupLayoutEntry {
  binding : UInt32
  /// `GPUShaderStage` bits.
  visibility : UInt32
  layout : BindingLayout
  has_dynamic_offset : Bool
  /// `None` and `Some(0)` both mean "no minimum".
  min_binding_size : UInt64?
}

///|
#derive(Eq, Debug)
pub(all) struct BindGroupLayoutDescriptor {
  label : String?
  entries : Array[BindGroupLayoutEntry]
}

///|
#derive(Eq, Debug)
pub(all) struct PipelineLayoutDescriptor {
  label : String?
  bind_group_layouts : Array[UInt32]
}

///|
#derive(Eq, Debug)
pub(all) enum BindingResource {
  /// `size: None` binds to the end of the buffer.
  Buffer(buffer~ : UInt32, offset~ : UInt64, size~ : UInt64?)
  TextureView(UInt32)
  StorageTextureView(UInt32)
  Sampler(UInt32)
}

///|
#derive(Eq, Debug)
pub(all) struct BindGroupEntry {
  binding : UInt32
  resource : BindingResource
}

///|
#derive(Eq, Debug)
pub(all) struct BindGroupDescriptor {
  label : String?
  layout : UInt32
  entries : Array[BindGroupEntry]
}

///|
#derive(Eq, Debug)
pub(all) struct BlendComponent {
  src_factor : BlendFactor
  dst_factor : BlendFactor
  operation : BlendOperation
}

///|
#derive(Eq, Debug)
pub(all) struct BlendState {
  color : BlendComponent
  alpha : BlendComponent
}

///|
#derive(Eq, Debug)
pub(all) struct ColorTargetState {
  format : TextureFormat
  blend : BlendState?
  /// `GPUColorWrite` bits.
  write_mask : UInt32
}

///|
#derive(Eq, Debug)
pub(all) struct StencilFaceState {
  compare : CompareFunction
  fail_op : StencilOperation
  depth_fail_op : StencilOperation
  pass_op : StencilOperation
}

///|
let stencil_face_ignore : StencilFaceState = {
  compare: Always,
  fail_op: Keep,
  depth_fail_op: Keep,
  pass_op: Keep,
}

///|
#derive(Eq, Debug)
pub(all) struct DepthStencilState {
  format : TextureFormat
  depth_write_enabled : Bool
  depth_compare : CompareFunction
  stencil_front : StencilFaceState
  stencil_back : StencilFaceState
  /// 0 when the guest sent no stencil state (webgpu.rs used
  /// `wgpu::StencilState::default()`), 0xff by default inside one.
  stencil_read_mask : UInt32
  stencil_write_mask : UInt32
  depth_bias : Int32
  depth_bias_slope_scale : Float
  depth_bias_clamp : Float
}

///|
#derive(Eq, Debug)
pub(all) struct MultisampleState {
  count : UInt32
  mask : UInt32
  alpha_to_coverage_enabled : Bool
}

///|
#derive(Eq, Debug)
pub(all) struct PrimitiveState {
  topology : PrimitiveTopology
  strip_index_format : IndexFormat?
  front_face : FrontFace
  cull_mode : CullMode
  unclipped_depth : Bool
}

///|
#derive(Eq, Debug)
pub(all) struct VertexAttribute {
  format : VertexFormat
  offset : UInt64
  shader_location : UInt32
}

///|
#derive(Eq, Debug)
pub(all) struct VertexBufferLayout {
  array_stride : UInt64
  step_mode : VertexStepMode
  attributes : Array[VertexAttribute]
}

///|
/// `createRenderPipeline` as the guest sends it. Entry points may be `None`;
/// the dispatcher resolves them from the module before the executor sees
/// [RenderPipelineDescriptor].
#derive(Eq, Debug)
pub(all) struct CreateRenderPipelineRequest {
  label : String?
  layout : UInt32
  vertex_module : UInt32
  vertex_entry : String?
  fragment_module : UInt32?
  fragment_entry : String?
  target_format : TextureFormat
  /// `None` entries are sparse slots; they keep later indices aligned.
  targets : Array[ColorTargetState?]
  depth_stencil : DepthStencilState?
  multisample : MultisampleState
  primitive : PrimitiveState
  vertex_buffers : Array[VertexBufferLayout]
}

///|
#derive(Eq, Debug)
pub(all) struct CreateComputePipelineRequest {
  label : String?
  layout : UInt32
  shader : UInt32
  entry_point : String?
}

///|
#derive(Eq, Debug)
pub(all) struct CreateBufferRequest {
  size : UInt64
  /// The guest's usage; with `mappedAtCreation` and no MAP_WRITE, COPY_DST is
  /// added (webgpu.rs: the mapping is published with a queue write).
  usage : UInt32
  label : String?
  mapped_at_creation : Bool
}

///|
#derive(Eq, Debug)
pub(all) struct CreateTextureRequest {
  label : String?
  width : UInt32
  height : UInt32
  depth_or_array_layers : UInt32
  dimension : TextureDimension
  mip_level_count : UInt32
  sample_count : UInt32
  format : TextureFormat
  usage : UInt32
  view_formats : Array[TextureFormat]
}

///|
#derive(Eq, Debug)
pub(all) struct SamplerDescriptor {
  label : String?
  address_mode_u : AddressMode
  address_mode_v : AddressMode
  address_mode_w : AddressMode
  mag_filter : FilterMode
  min_filter : FilterMode
  mipmap_filter : MipmapFilterMode
  lod_min_clamp : Float
  lod_max_clamp : Float
  compare : CompareFunction?
  max_anisotropy : UInt32
}

///|
#derive(Eq, Debug)
pub(all) struct WriteTextureRequest {
  texture : UInt32
  mip_level : UInt32
  x : UInt32
  y : UInt32
  z : UInt32
  bytes_per_row : UInt32
  width : UInt32
  height : UInt32
  depth_or_array_layers : UInt32
}

///|
#derive(Eq, Debug)
pub(all) struct QuerySetDescriptor {
  label : String?
  type_ : QueryType
  count : UInt32
}

///|
#derive(Eq, Debug)
pub(all) struct TimestampWrites {
  query_set : UInt32
  beginning_of_pass_write_index : UInt32?
  end_of_pass_write_index : UInt32?
}

///|
#derive(Eq, Debug)
pub(all) struct ColorAttachment {
  view : UInt32
  resolve_target : UInt32?
  load : LoadOp
  store : StoreOp
  clear : Color
}

///|
#derive(Eq, Debug)
pub(all) struct DepthOps {
  load : LoadOp
  store : StoreOp
  clear_value : Float
}

///|
#derive(Eq, Debug)
pub(all) struct StencilOps {
  load : LoadOp
  store : StoreOp
  clear_value : UInt32
}

///|
/// `None` ops mean the aspect is read-only or absent from the attachment.
#derive(Eq, Debug)
pub(all) struct DepthStencilAttachment {
  view : UInt32
  depth : DepthOps?
  stencil : StencilOps?
}

///|
#derive(Eq, Debug)
pub(all) struct BeginRenderPassRequest {
  encoder : UInt32
  label : String?
  color_attachments : Array[ColorAttachment?]
  depth_stencil_attachment : DepthStencilAttachment?
  timestamp_writes : TimestampWrites?
  occlusion_query_set : UInt32?
}

///|
#derive(Eq, Debug)
pub(all) struct BeginComputePassRequest {
  encoder : UInt32
  label : String?
  timestamp_writes : TimestampWrites?
}

///|
/// An encoder copy. Texture handles may name a guest texture or a region.
#derive(Eq, Debug)
pub(all) enum CopyCommand {
  BufferToBuffer(
    source~ : UInt32,
    source_offset~ : UInt64,
    destination~ : UInt32,
    destination_offset~ : UInt64,
    size~ : UInt64,
  )
  BufferToTexture(
    buffer~ : UInt32,
    buffer_offset~ : UInt64,
    bytes_per_row~ : UInt32?,
    rows_per_image~ : UInt32?,
    texture~ : UInt32,
    mip_level~ : UInt32,
    origin~ : (UInt32, UInt32),
    origin_z~ : UInt32,
    width~ : UInt32,
    height~ : UInt32,
    depth_or_array_layers~ : UInt32,
    aspect~ : TextureAspect,
  )
  TextureToBuffer(
    texture~ : UInt32,
    mip_level~ : UInt32,
    origin~ : (UInt32, UInt32),
    origin_z~ : UInt32,
    width~ : UInt32,
    height~ : UInt32,
    depth_or_array_layers~ : UInt32,
    aspect~ : TextureAspect,
    buffer~ : UInt32,
    buffer_offset~ : UInt64,
    bytes_per_row~ : UInt32?,
    rows_per_image~ : UInt32?,
  )
  TextureToTexture(
    source~ : UInt32,
    source_mip_level~ : UInt32,
    source_origin~ : (UInt32, UInt32),
    source_origin_z~ : UInt32,
    destination~ : UInt32,
    destination_mip_level~ : UInt32,
    destination_origin~ : (UInt32, UInt32),
    destination_origin_z~ : UInt32,
    width~ : UInt32,
    height~ : UInt32,
    depth_or_array_layers~ : UInt32,
    aspect~ : TextureAspect,
  )
  /// `size: None` clears to the end of the buffer.
  ClearBuffer(buffer~ : UInt32, offset~ : UInt64, size~ : UInt64?)
}

///|
#derive(Eq, Debug)
pub(all) struct ResolveQuerySetRequest {
  encoder : UInt32
  query_set : UInt32
  first_query : UInt32
  query_count : UInt32
  destination : UInt32
  destination_offset : UInt64
}

///|
/// `configureRegion`. `alpha_opaque` is every `alphaMode` but `premultiplied`.
#derive(Eq, Debug)
pub(all) struct ConfigureRegionRequest {
  handle : UInt32
  format : TextureFormat
  usage : UInt32
  view_formats : Array[TextureFormat]
  alpha_opaque : Bool
}

///|
/// Hardware swapchain capabilities queried for a bound UI surface node.
#derive(Eq, Debug)
pub(all) struct SurfaceCapabilities {
  formats : Array[TextureFormat]
  present_modes : Array[PresentMode]
  alpha_opaque_supported : Bool
  alpha_premultiplied_supported : Bool
  usages : UInt32
}
