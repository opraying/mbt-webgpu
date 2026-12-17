///|
/// - **Overlay**: builder-values
/// gpu's protocol enums and records as webgpu.h values. Usage, stage and
/// color-write bits have the same values on both sides.

///|
fn texture_format(format : @gpu.TextureFormat) -> @webgpu.TextureFormat {
  match format {
    R8Unorm => R8Unorm
    RG8Unorm => RG8Unorm
    R16Float => R16Float
    RG16Float => RG16Float
    RGBA16Float => RGBA16Float
    R32Float => R32Float
    RGBA32Float => RGBA32Float
    R32Uint => R32Uint
    R32Sint => R32Sint
    RGBA8Unorm => RGBA8Unorm
    RGBA8UnormSrgb => RGBA8UnormSrgb
    RGBA8Uint => RGBA8Uint
    RGBA8Sint => RGBA8Sint
    BGRA8Unorm => BGRA8Unorm
    BGRA8UnormSrgb => BGRA8UnormSrgb
    RGB10A2Unorm => RGB10A2Unorm
    Depth16Unorm => Depth16Unorm
    Depth24Plus => Depth24Plus
    Depth24PlusStencil8 => Depth24PlusStencil8
    Depth32Float => Depth32Float
    Stencil8 => Stencil8
  }
}

///|
fn texture_formats(
  formats : Array[@gpu.TextureFormat],
) -> Array[@webgpu.TextureFormat] {
  formats.map(texture_format)
}

///|
fn from_wgpu_format(format : @webgpu.TextureFormat) -> @gpu.TextureFormat? {
  match format {
    BGRA8Unorm => Some(BGRA8Unorm)
    BGRA8UnormSrgb => Some(BGRA8UnormSrgb)
    RGBA8Unorm => Some(RGBA8Unorm)
    RGBA8UnormSrgb => Some(RGBA8UnormSrgb)
    RGBA16Float => Some(RGBA16Float)
    RGB10A2Unorm => Some(RGB10A2Unorm)
    _ => None
  }
}

///|
fn from_wgpu_present_mode(mode : @webgpu.PresentMode) -> @gpu.PresentMode? {
  match mode {
    Fifo => Some(Fifo)
    FifoRelaxed => Some(FifoRelaxed)
    Mailbox => Some(Mailbox)
    Immediate => Some(Immediate)
    _ => None
  }
}

///|
fn negotiate_present_mode(
  requested : @gpu.PresentMode,
  supported : Array[@webgpu.PresentMode],
) -> @webgpu.PresentMode {
  match requested {
    Immediate =>
      if supported.contains(Immediate) {
        Immediate
      } else if supported.contains(Mailbox) {
        Mailbox
      } else if supported.contains(FifoRelaxed) {
        FifoRelaxed
      } else {
        Fifo
      }
    Mailbox =>
      if supported.contains(Mailbox) {
        Mailbox
      } else if supported.contains(Immediate) {
        Immediate
      } else if supported.contains(FifoRelaxed) {
        FifoRelaxed
      } else {
        Fifo
      }
    FifoRelaxed =>
      if supported.contains(FifoRelaxed) {
        FifoRelaxed
      } else {
        Fifo
      }
    AutoVsync =>
      if supported.contains(FifoRelaxed) {
        FifoRelaxed
      } else {
        Fifo
      }
    Fifo => Fifo
  }
}

///|
/// Bytes per texel of the formats a region or a read-back texture can have.
fn bytes_per_texel(format : @gpu.TextureFormat) -> UInt32 {
  match format {
    R8Unorm | Stencil8 => 1
    RG8Unorm | R16Float | Depth16Unorm => 2
    RGBA16Float => 8
    RGBA32Float => 16
    _ => 4
  }
}

///|
/// The unorm format whose bytes an sRGB format shares.
fn unorm_twin(format : @gpu.TextureFormat) -> @gpu.TextureFormat {
  match format {
    RGBA8UnormSrgb => RGBA8Unorm
    BGRA8UnormSrgb => BGRA8Unorm
    other => other
  }
}

///|
/// Order surface formats the way WebGPU's `getPreferredCanvasFormat()`
/// does: the 8-bit non-sRGB canvas formats first (keeping the driver's
/// relative order), then everything else.
///
/// wgpu-core sorts sRGB formats to the front of a surface's capabilities,
/// so without this `formats[0]` — `GpuDevice::preferred_surface_format`
/// and the default `get_canvas_context` format — is `bgra8unorm-srgb` on
/// native while the browser executor hands out `bgra8unorm`. The same
/// guest shaders (which, like the web, write display-encoded values) are
/// then gamma-encoded a second time on native only. sRGB stays available
/// when asked for explicitly or as a view format.
fn canvas_formats_first(
  formats : Array[@gpu.TextureFormat],
) -> Array[@gpu.TextureFormat] {
  let out : Array[@gpu.TextureFormat] = []
  for f in formats {
    if f is (BGRA8Unorm | RGBA8Unorm) {
      out.push(f)
    }
  }
  for f in formats {
    if !(f is (BGRA8Unorm | RGBA8Unorm)) {
      out.push(f)
    }
  }
  out
}

///|
fn texture_usage(bits : UInt32) -> @webgpu.TextureUsage {
  @webgpu.TextureUsage(bits.to_uint64())
}

///|
fn buffer_usage(bits : UInt32) -> @webgpu.BufferUsage {
  @webgpu.BufferUsage(bits.to_uint64())
}

///|
fn label_of(label : String?) -> String {
  label.unwrap_or("")
}

///|
fn view_dimension(
  dimension : @gpu.TextureViewDimension?,
) -> @webgpu.TextureViewDimension {
  match dimension {
    None => Undefined
    Some(D1) => N1D
    Some(D2) => N2D
    Some(D2Array) => N2DArray
    Some(Cube) => Cube
    Some(CubeArray) => CubeArray
    Some(D3) => N3D
  }
}

///|
fn texture_aspect(aspect : @gpu.TextureAspect) -> @webgpu.TextureAspect {
  match aspect {
    All => All
    StencilOnly => StencilOnly
    DepthOnly => DepthOnly
  }
}

///|
fn view_descriptor(
  desc : @gpu.TextureViewDescriptor?,
) -> @webgpu.TextureViewDescriptor? {
  match desc {
    None => None
    Some(desc) =>
      Some(
        @webgpu.TextureViewDescriptor::new(
          label=label_of(desc.label),
          format=match desc.format {
            Some(format) => texture_format(format)
            None => Undefined
          },
          dimension=view_dimension(desc.dimension),
          base_mip_level=desc.base_mip_level,
          mip_level_count=desc.mip_level_count.unwrap_or(
            @webgpu.mip_level_count_undefined,
          ),
          base_array_layer=desc.base_array_layer,
          array_layer_count=desc.array_layer_count.unwrap_or(
            @webgpu.array_layer_count_undefined,
          ),
          aspect=texture_aspect(desc.aspect),
        ),
      )
  }
}

///|
fn compare_function(compare : @gpu.CompareFunction) -> @webgpu.CompareFunction {
  match compare {
    Never => Never
    Less => Less
    Equal => Equal
    LessEqual => LessEqual
    Greater => Greater
    NotEqual => NotEqual
    GreaterEqual => GreaterEqual
    Always => Always
  }
}

///|
fn blend_factor(factor : @gpu.BlendFactor) -> @webgpu.BlendFactor {
  match factor {
    Zero => Zero
    One => One
    Src => Src
    OneMinusSrc => OneMinusSrc
    SrcAlpha => SrcAlpha
    OneMinusSrcAlpha => OneMinusSrcAlpha
    Dst => Dst
    OneMinusDst => OneMinusDst
    DstAlpha => DstAlpha
    OneMinusDstAlpha => OneMinusDstAlpha
    SrcAlphaSaturated => SrcAlphaSaturated
    Constant => Constant
    OneMinusConstant => OneMinusConstant
  }
}

///|
fn blend_operation(operation : @gpu.BlendOperation) -> @webgpu.BlendOperation {
  match operation {
    Add => Add
    Subtract => Subtract
    ReverseSubtract => ReverseSubtract
    Min => Min
    Max => Max
  }
}

///|
fn blend_component(component : @gpu.BlendComponent) -> @webgpu.BlendComponent {
  @webgpu.BlendComponent::new(
    operation=blend_operation(component.operation),
    src_factor=blend_factor(component.src_factor),
    dst_factor=blend_factor(component.dst_factor),
  )
}

///|
fn stencil_operation(
  operation : @gpu.StencilOperation,
) -> @webgpu.StencilOperation {
  match operation {
    Keep => Keep
    Zero => Zero
    Replace => Replace
    Invert => Invert
    IncrementClamp => IncrementClamp
    DecrementClamp => DecrementClamp
    IncrementWrap => IncrementWrap
    DecrementWrap => DecrementWrap
  }
}

///|
fn stencil_face(face : @gpu.StencilFaceState) -> @webgpu.StencilFaceState {
  @webgpu.StencilFaceState::new(
    compare=compare_function(face.compare),
    fail_op=stencil_operation(face.fail_op),
    depth_fail_op=stencil_operation(face.depth_fail_op),
    pass_op=stencil_operation(face.pass_op),
  )
}

///|
fn depth_stencil_state(
  state : @gpu.DepthStencilState,
) -> @webgpu.DepthStencilState {
  @webgpu.DepthStencilState::new(
    format=texture_format(state.format),
    depth_write_enabled=if state.depth_write_enabled { True } else { False },
    depth_compare=compare_function(state.depth_compare),
    stencil_front=stencil_face(state.stencil_front),
    stencil_back=stencil_face(state.stencil_back),
    stencil_read_mask=state.stencil_read_mask,
    stencil_write_mask=state.stencil_write_mask,
    depth_bias=state.depth_bias,
    depth_bias_slope_scale=state.depth_bias_slope_scale,
    depth_bias_clamp=state.depth_bias_clamp,
  )
}

///|
fn primitive_state(state : @gpu.PrimitiveState) -> @webgpu.PrimitiveState {
  @webgpu.PrimitiveState::new(
    topology=match state.topology {
      PointList => PointList
      LineList => LineList
      LineStrip => LineStrip
      TriangleList => TriangleList
      TriangleStrip => TriangleStrip
    },
    strip_index_format=match state.strip_index_format {
      None => Undefined
      Some(format) => index_format(format)
    },
    front_face=match state.front_face {
      CCW => CCW
      CW => CW
    },
    cull_mode=match state.cull_mode {
      NoCull => None
      Front => Front
      Back => Back
    },
    unclipped_depth=state.unclipped_depth,
  )
}

///|
fn index_format(format : @gpu.IndexFormat) -> @webgpu.IndexFormat {
  match format {
    Uint16 => Uint16
    Uint32 => Uint32
  }
}

///|
fn vertex_format(format : @gpu.VertexFormat) -> @webgpu.VertexFormat {
  match format {
    Uint8x2 => Uint8x2
    Uint8x4 => Uint8x4
    Sint8x2 => Sint8x2
    Sint8x4 => Sint8x4
    Unorm8x2 => Unorm8x2
    Unorm8x4 => Unorm8x4
    Snorm8x2 => Snorm8x2
    Snorm8x4 => Snorm8x4
    Uint16x2 => Uint16x2
    Uint16x4 => Uint16x4
    Sint16x2 => Sint16x2
    Sint16x4 => Sint16x4
    Unorm16x2 => Unorm16x2
    Unorm16x4 => Unorm16x4
    Snorm16x2 => Snorm16x2
    Snorm16x4 => Snorm16x4
    Float16x2 => Float16x2
    Float16x4 => Float16x4
    Float32 => Float32
    Float32x2 => Float32x2
    Float32x3 => Float32x3
    Float32x4 => Float32x4
    Uint32 => Uint32
    Uint32x2 => Uint32x2
    Uint32x3 => Uint32x3
    Uint32x4 => Uint32x4
    Sint32 => Sint32
    Sint32x2 => Sint32x2
    Sint32x3 => Sint32x3
    Sint32x4 => Sint32x4
  }
}

///|
fn vertex_buffer_layout(
  layout : @gpu.VertexBufferLayout,
) -> @webgpu.VertexBufferLayout {
  @webgpu.VertexBufferLayout::new(
    step_mode=match layout.step_mode {
      Vertex => Vertex
      Instance => Instance
    },
    array_stride=layout.array_stride,
    attributes=layout.attributes.map(fn(attribute) {
      @webgpu.VertexAttribute::new(
        format=vertex_format(attribute.format),
        offset=attribute.offset,
        shader_location=attribute.shader_location,
      )
    }),
  )
}

///|
/// A `None` target is a sparse slot: webgpu.h marks it with an undefined format.
fn color_target(target : @gpu.ColorTargetState?) -> @webgpu.ColorTargetState {
  match target {
    None =>
      @webgpu.ColorTargetState::new(
        format=Undefined,
        write_mask=@webgpu.ColorWriteMask::none(),
      )
    Some(target) =>
      @webgpu.ColorTargetState::new(
        format=texture_format(target.format),
        blend=target.blend.map(fn(blend) {
          @webgpu.BlendState::new(
            color=blend_component(blend.color),
            alpha=blend_component(blend.alpha),
          )
        }),
        write_mask=@webgpu.ColorWriteMask(target.write_mask.to_uint64()),
      )
  }
}

///|
fn binding_layout_entry(
  entry : @gpu.BindGroupLayoutEntry,
) -> @webgpu.BindGroupLayoutEntry {
  let visibility = @webgpu.ShaderStage(entry.visibility.to_uint64())
  let min_binding_size = entry.min_binding_size.unwrap_or(0)
  match entry.layout {
    Buffer(kind) =>
      @webgpu.BindGroupLayoutEntry::new(
        binding=entry.binding,
        visibility~,
        buffer=@webgpu.BufferBindingLayout::new(
          type_=match kind {
            Uniform => Uniform
            Storage => Storage
            ReadOnlyStorage => ReadOnlyStorage
          },
          has_dynamic_offset=entry.has_dynamic_offset,
          min_binding_size~,
        ),
      )
    Sampler(kind) =>
      @webgpu.BindGroupLayoutEntry::new(
        binding=entry.binding,
        visibility~,
        sampler=@webgpu.SamplerBindingLayout::new(
          type_=match kind {
            Filtering => Filtering
            NonFiltering => NonFiltering
            Comparison => Comparison
          },
        ),
      )
    Texture(sample_type~, view_dimension=dimension, multisampled~) =>
      @webgpu.BindGroupLayoutEntry::new(
        binding=entry.binding,
        visibility~,
        texture=@webgpu.TextureBindingLayout::new(
          sample_type=match sample_type {
            Float => Float
            UnfilterableFloat => UnfilterableFloat
            Depth => Depth
            Sint => Sint
            Uint => Uint
          },
          view_dimension=view_dimension(Some(dimension)),
          multisampled~,
        ),
      )
    StorageTexture(format~, access~, view_dimension=dimension) =>
      @webgpu.BindGroupLayoutEntry::new(
        binding=entry.binding,
        visibility~,
        storage_texture=@webgpu.StorageTextureBindingLayout::new(
          access=match access {
            WriteOnly => WriteOnly
            ReadOnly => ReadOnly
            ReadWrite => ReadWrite
          },
          format=texture_format(format),
          view_dimension=view_dimension(Some(dimension)),
        ),
      )
  }
}

///|
fn sampler_descriptor(
  desc : @gpu.SamplerDescriptor,
) -> @webgpu.SamplerDescriptor {
  let address = fn(mode : @gpu.AddressMode) -> @webgpu.AddressMode {
    match mode {
      ClampToEdge => ClampToEdge
      Repeat => Repeat
      MirrorRepeat => MirrorRepeat
    }
  }
  let filter = fn(mode : @gpu.FilterMode) -> @webgpu.FilterMode {
    match mode {
      Nearest => Nearest
      Linear => Linear
    }
  }
  @webgpu.SamplerDescriptor::new(
    label=label_of(desc.label),
    address_mode_u=address(desc.address_mode_u),
    address_mode_v=address(desc.address_mode_v),
    address_mode_w=address(desc.address_mode_w),
    mag_filter=filter(desc.mag_filter),
    min_filter=filter(desc.min_filter),
    mipmap_filter=match desc.mipmap_filter {
      Nearest => Nearest
      Linear => Linear
    },
    lod_min_clamp=desc.lod_min_clamp,
    lod_max_clamp=desc.lod_max_clamp,
    compare=match desc.compare {
      None => Undefined
      Some(compare) => compare_function(compare)
    },
    max_anisotropy=desc.max_anisotropy,
  )
}

///|
fn load_op(op : @gpu.LoadOp) -> @webgpu.LoadOp {
  match op {
    Load => Load
    Clear => Clear
  }
}

///|
fn store_op(op : @gpu.StoreOp) -> @webgpu.StoreOp {
  match op {
    Store => Store
    Discard => Discard
  }
}

///|
fn error_kind(kind : @webgpu.ErrorType) -> @gpu.GpuErrorKind? {
  match kind {
    NoError => None
    Validation => Some(Validation)
    OutOfMemory => Some(OutOfMemory)
    _ => Some(Internal)
  }
}

///|
fn backend_name(backend : @webgpu.BackendType) -> String {
  match backend {
    Metal => "metal"
    Vulkan => "vulkan"
    D3D12 | D3D11 => "dx12"
    OpenGL | OpenGLES => "gl"
    WebGPU => "webgpu"
    _ => "unknown"
  }
}

///|
/// The WebGPU names of the spec features; native-only bits have none.
fn feature_names(features : Array[@webgpu.FeatureName]) -> Array[String] {
  let names = []
  for feature in features {
    let name = match feature {
      DepthClipControl => "depth-clip-control"
      Depth32FloatStencil8 => "depth32float-stencil8"
      TextureCompressionBC => "texture-compression-bc"
      TextureCompressionBCSliced3D => "texture-compression-bc-sliced-3d"
      TextureCompressionETC2 => "texture-compression-etc2"
      TextureCompressionASTC => "texture-compression-astc"
      TextureCompressionASTCSliced3D => "texture-compression-astc-sliced-3d"
      TimestampQuery => "timestamp-query"
      IndirectFirstInstance => "indirect-first-instance"
      ShaderF16 => "shader-f16"
      RG11B10UfloatRenderable => "rg11b10ufloat-renderable"
      BGRA8UnormStorage => "bgra8unorm-storage"
      Float32Filterable => "float32-filterable"
      Float32Blendable => "float32-blendable"
      ClipDistances => "clip-distances"
      DualSourceBlending => "dual-source-blending"
      Subgroups => "subgroups"
      _ => ""
    }
    if !name.is_empty() {
      names.push(name)
    }
  }
  names
}

///|
/// WGSL spelling of each language extension the instance reports.
fn wgsl_language_feature_names(
  features : Array[@webgpu.WGSLLanguageFeatureName],
) -> Array[String] {
  let names = []
  for feature in features {
    let name = match feature {
      ReadonlyAndReadwriteStorageTextures =>
        "readonly_and_readwrite_storage_textures"
      Packed4x8IntegerDotProduct => "packed_4x8_integer_dot_product"
      UnrestrictedPointerParameters => "unrestricted_pointer_parameters"
      PointerCompositeAccess => "pointer_composite_access"
      UniformBufferStandardLayout => "uniform_buffer_standard_layout"
      SubgroupId => "subgroup_id"
      TextureAndSamplerLet => "texture_and_sampler_let"
      SubgroupUniformity => "subgroup_uniformity"
      TextureFormatsTier1 => "texture_formats_tier1"
      LinearIndexing => "linear_indexing"
      Raw(_) => ""
    }
    if !name.is_empty() {
      names.push(name)
    }
  }
  names
}

///|
/// The spec features worth requesting on the shared device.
fn spec_features(
  features : Array[@webgpu.FeatureName],
) -> Array[@webgpu.FeatureName] {
  features.filter(fn(feature) { !(feature is (Raw(_) | CoreFeaturesAndLimits)) })
}

///|
fn gpu_limits(limits : @webgpu.Limits) -> @gpu.GpuLimits {
  {
    max_texture_dimension_1d: limits.max_texture_dimension_1d,
    max_texture_dimension_2d: limits.max_texture_dimension_2d,
    max_texture_dimension_3d: limits.max_texture_dimension_3d,
    max_texture_array_layers: limits.max_texture_array_layers,
    max_bind_groups: limits.max_bind_groups,
    max_bindings_per_bind_group: limits.max_bindings_per_bind_group,
    max_dynamic_uniform_buffers_per_pipeline_layout: limits.max_dynamic_uniform_buffers_per_pipeline_layout,
    max_dynamic_storage_buffers_per_pipeline_layout: limits.max_dynamic_storage_buffers_per_pipeline_layout,
    max_sampled_textures_per_shader_stage: limits.max_sampled_textures_per_shader_stage,
    max_samplers_per_shader_stage: limits.max_samplers_per_shader_stage,
    max_storage_buffers_per_shader_stage: limits.max_storage_buffers_per_shader_stage,
    max_storage_textures_per_shader_stage: limits.max_storage_textures_per_shader_stage,
    max_uniform_buffers_per_shader_stage: limits.max_uniform_buffers_per_shader_stage,
    max_uniform_buffer_binding_size: limits.max_uniform_buffer_binding_size,
    max_storage_buffer_binding_size: limits.max_storage_buffer_binding_size,
    min_uniform_buffer_offset_alignment: limits.min_uniform_buffer_offset_alignment,
    min_storage_buffer_offset_alignment: limits.min_storage_buffer_offset_alignment,
    max_vertex_buffers: limits.max_vertex_buffers,
    max_buffer_size: limits.max_buffer_size,
    max_vertex_attributes: limits.max_vertex_attributes,
    max_vertex_buffer_array_stride: limits.max_vertex_buffer_array_stride,
    max_inter_stage_shader_variables: limits.max_inter_stage_shader_variables,
    max_color_attachments: limits.max_color_attachments,
    max_color_attachment_bytes_per_sample: limits.max_color_attachment_bytes_per_sample,
    max_compute_workgroup_storage_size: limits.max_compute_workgroup_storage_size,
    max_compute_invocations_per_workgroup: limits.max_compute_invocations_per_workgroup,
    max_compute_workgroup_size_x: limits.max_compute_workgroup_size_x,
    max_compute_workgroup_size_y: limits.max_compute_workgroup_size_y,
    max_compute_workgroup_size_z: limits.max_compute_workgroup_size_z,
    max_compute_workgroups_per_dimension: limits.max_compute_workgroups_per_dimension,
  }
}

///|
/// Tightly packed RGBA8 rows from texels in `format`, the way the compositor
/// samples them: bgra swizzled, rgba16float clamped to 8 bits, and alpha 1
/// for an opaque canvas.
fn to_rgba8(
  format : @gpu.TextureFormat,
  texels : Bytes,
  width : UInt32,
  height : UInt32,
  alpha_opaque : Bool,
) -> Bytes {
  let count = (width * height).reinterpret_as_int()
  let out_len = count * 4
  if !alpha_opaque && texels.length() == out_len {
    match format {
      RGBA8Unorm | RGBA8UnormSrgb => return texels
      _ => ()
    }
  }
  let out = FixedArray::make(out_len, b'\x00')
  let bpp = bytes_per_texel(format).reinterpret_as_int()
  match format {
    BGRA8Unorm | BGRA8UnormSrgb =>
      for i in 0..<count {
        let at = i * 4
        out[at] = texels[at + 2]
        out[at + 1] = texels[at + 1]
        out[at + 2] = texels[at]
        out[at + 3] = if alpha_opaque { b'\xff' } else { texels[at + 3] }
      }
    RGBA16Float =>
      for i in 0..<count {
        let at = i * 8
        let dst = i * 4
        out[dst] = half_to_byte(texels, at)
        out[dst + 1] = half_to_byte(texels, at + 2)
        out[dst + 2] = half_to_byte(texels, at + 4)
        out[dst + 3] = if alpha_opaque {
          b'\xff'
        } else {
          half_to_byte(texels, at + 6)
        }
      }
    _ if bpp >= 4 =>
      for i in 0..<count {
        let at = i * bpp
        let dst = i * 4
        out[dst] = texels[at]
        out[dst + 1] = texels[at + 1]
        out[dst + 2] = texels[at + 2]
        out[dst + 3] = if alpha_opaque { b'\xff' } else { texels[at + 3] }
      }
    _ =>
      for i in 0..<count {
        let v = texels[i * bpp]
        let dst = i * 4
        out[dst] = v
        out[dst + 1] = v
        out[dst + 2] = v
        out[dst + 3] = b'\xff'
      }
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
/// An IEEE binary16 half at `at` (little-endian), clamped to 0..1 and scaled to
/// 0..255 using pure integer bit operations (zero `libm` calls).
fn half_to_byte(bytes : Bytes, at : Int32) -> Byte {
  let bits = bytes[at].to_int() | (bytes[at + 1].to_int() << 8)
  if (bits & 0x8000) != 0 {
    return b'\x00'
  }
  let exponent = (bits >> 10) & 0x1f
  let mantissa = bits & 0x3ff
  if exponent == 31 {
    return if mantissa != 0 { b'\x00' } else { b'\xff' }
  }
  if exponent >= 15 {
    return b'\xff'
  }
  if exponent <= 5 {
    return b'\x00'
  }
  let sig = 1024 | mantissa
  let shift = 25 - exponent
  ((sig * 255 + (1 << (shift - 1))) >> shift).to_byte()
}
