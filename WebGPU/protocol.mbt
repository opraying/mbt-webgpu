///|
/// - **Overlay**: sum-view
/// One `Gpu.dispatch(op, json, bytes?)` call, decoded. Bulk data (`bytes`)
/// stays with the dispatcher; only `createShader` reads its code from it.
#derive(Eq, Debug)
pub(all) enum GpuRequest {
  /// `{"facts": true}` asks for adapter facts; a bare probe only asks
  /// "available?" (gpu_api.rs answers that before a device exists).
  Probe(facts~ : Bool)
  /// `nodeId` names the `gpuSurface` view the region presents into; without
  /// it the region is an offscreen texture (§5).
  CreateRegion(width~ : UInt32, height~ : UInt32, node_id~ : Int32?)
  ResizeRegion(handle~ : UInt32, width~ : UInt32, height~ : UInt32)
  DestroyRegion(handle~ : UInt32)
  RegionView(region~ : UInt32, descriptor~ : TextureViewDescriptor?)
  ConfigureRegion(ConfigureRegionRequest)
  ReadRegionRgba(region~ : UInt32)
  ReadTextureRgba(texture~ : UInt32)
  ReadRegionPixel(region~ : UInt32, x~ : UInt32, y~ : UInt32)
  CreateShader(label~ : String?, code~ : String)
  ShaderEntryPoints(shader~ : UInt32)
  ShaderCompilationInfo(shader~ : UInt32)
  CreateBindGroupLayout(BindGroupLayoutDescriptor)
  CreatePipelineLayout(PipelineLayoutDescriptor)
  PipelineBindGroupLayout(compute~ : Bool, pipeline~ : UInt32, index~ : UInt32)
  CreateBindGroup(BindGroupDescriptor)
  CreateRenderPipeline(CreateRenderPipelineRequest)
  CreateComputePipeline(CreateComputePipelineRequest)
  CreateBuffer(CreateBufferRequest)
  WriteBuffer(handle~ : UInt32, offset~ : UInt64)
  WriteBuffers
  ReadBuffer(handle~ : UInt32, offset~ : UInt64, size~ : UInt64)
  MapReadBegin(handle~ : UInt32, offset~ : UInt64, size~ : UInt64)
  MapReadPoll(id~ : UInt32)
  MapReadCancel(id~ : UInt32)
  DestroyBuffer(handle~ : UInt32)
  CreateTexture(CreateTextureRequest)
  TextureView(texture~ : UInt32, descriptor~ : TextureViewDescriptor?)
  DestroyTexture(texture~ : UInt32)
  CreateSampler(SamplerDescriptor)
  WriteTexture(WriteTextureRequest)
  CreateQuerySet(QuerySetDescriptor)
  CreateEncoder(label~ : String?)
  BeginRenderPass(BeginRenderPassRequest)
  BeginComputePass(BeginComputePassRequest)
  Copy(encoder~ : UInt32, copy~ : CopyCommand)
  ResolveQuerySet(ResolveQuerySetRequest)
  EncoderFinish(encoder~ : UInt32)
  CreateRenderBundleEncoder(label~ : String?)
  PassCommands(target~ : StreamTarget, debug_markers~ : Array[String]?)
  Submit(command_buffers~ : Array[UInt32])
  SubmitFrameBatch
  SubmittedWorkDone
  TakeErrors
  LastEncoderSummary
  DeferredCount
}

///|
/// The ops `webgpu/src` sends, plus the Rust-side diagnostics
/// (`shaderEntryPoints`, `deferredCount`). The per-command JSON ops
/// (`passDraw`, `bundleSetPipeline`, ...) are not ported: the guest only uses
/// `passCommands`.
pub let gpu_ops : Array[String] = [
  "probe", "createRegion", "resizeRegion", "destroyRegion", "regionView", "configureRegion",
  "readRegionRgba", "readTextureRgba", "readRegionPixel", "createShader", "shaderEntryPoints",
  "shaderCompilationInfo", "createBindGroupLayout", "createPipelineLayout", "pipelineBindGroupLayout",
  "createBindGroup", "createRenderPipeline", "createComputePipeline", "createBuffer",
  "writeBuffer", "writeBuffers", "readBuffer", "mapReadBegin", "mapReadPoll", "mapReadCancel",
  "destroyBuffer", "createTexture", "textureView", "destroyTexture", "createSampler",
  "writeTexture", "createQuerySet", "createEncoder", "beginPass", "beginComputePass",
  "copyBufferToBuffer", "copyBufferToTexture", "copyTextureToBuffer", "copyTextureToTexture",
  "clearBuffer", "resolveQuerySet", "encoderFinish", "createRenderBundleEncoder",
  "passCommands", "submit", "submitFrameBatch", "submittedWorkDone", "takeErrors",
  "lastEncoderSummary", "deferredCount",
]

///|
/// Decode one call. `bytes` is only read by `createShader` (WGSL sent as
/// bytes instead of `code`).
pub fn decode_request(
  op : String,
  args : Json,
  bytes : BytesView,
) -> GpuRequest raise GpuError {
  match op {
    "probe" => Probe(facts=bool_or(args, "facts", false))
    "createRegion" =>
      CreateRegion(
        width=u32_field(args, "width"),
        height=u32_field(args, "height"),
        node_id=field(args, "nodeId").bind(json_i64).map(fn(n) { n.to_int() }),
      )
    "resizeRegion" =>
      ResizeRegion(
        handle=u32_field(args, "handle"),
        width=u32_field(args, "width"),
        height=u32_field(args, "height"),
      )
    "destroyRegion" => DestroyRegion(handle=u32_field(args, "handle"))
    "regionView" =>
      RegionView(
        region=u32_field(args, "region"),
        descriptor=decode_view_descriptor_field(args),
      )
    "configureRegion" => ConfigureRegion(decode_configure_region(args))
    "readRegionRgba" => ReadRegionRgba(region=u32_field(args, "region"))
    "readTextureRgba" => ReadTextureRgba(texture=u32_field(args, "texture"))
    "readRegionPixel" =>
      ReadRegionPixel(
        region=u32_field(args, "region"),
        x=u32_or(args, "x", 0),
        y=u32_or(args, "y", 0),
      )
    "createShader" => {
      let code = if bytes.length() == 0 {
        string_field(args, "code")
      } else {
        @utf8.decode(bytes) catch {
          _ => fail("WGSL is not UTF-8")
        }
      }
      CreateShader(label=opt_string(args, "label"), code~)
    }
    "shaderEntryPoints" => ShaderEntryPoints(shader=u32_field(args, "module"))
    "shaderCompilationInfo" =>
      ShaderCompilationInfo(shader=u32_field(args, "module"))
    "createBindGroupLayout" =>
      CreateBindGroupLayout({
        label: opt_string(args, "label"),
        entries: decode_layout_entries(args),
      })
    "createPipelineLayout" =>
      CreatePipelineLayout({
        label: opt_string(args, "label"),
        bind_group_layouts: decode_handle_array(
          args, "bindGroupLayouts", "bind group layout handle is not a number",
        ),
      })
    "pipelineBindGroupLayout" =>
      PipelineBindGroupLayout(
        compute=opt_string(args, "target") == Some("compute"),
        pipeline=u32_field(args, "pipeline"),
        index=u32_field(args, "index"),
      )
    "createBindGroup" => {
      let entries = decode_bind_group_entries(args)
      CreateBindGroup({
        label: opt_string(args, "label"),
        layout: u32_field(args, "layout"),
        entries,
      })
    }
    "createRenderPipeline" => CreateRenderPipeline(decode_render_pipeline(args))
    "createComputePipeline" => {
      let compute = match field(args, "compute") {
        Some(value) => value
        None => fail("createComputePipeline needs compute")
      }
      let label = opt_string(args, "label")
      let layout = u32_field(args, "layout")
      CreateComputePipeline({
        label,
        layout,
        shader: u32_field(compute, "module"),
        entry_point: opt_string(compute, "entryPoint"),
      })
    }
    "createBuffer" => {
      let size = match opt_u64(args, "size") {
        Some(size) => size
        None => fail("missing size")
      }
      let usage = u32_field(args, "usage")
      let mapped = bool_or(args, "mappedAtCreation", false)
      CreateBuffer({
        size,
        usage: if mapped && (usage & BUFFER_MAP_WRITE) == 0 {
          usage | BUFFER_COPY_DST
        } else {
          usage
        },
        label: opt_string(args, "label"),
        mapped_at_creation: mapped,
      })
    }
    "writeBuffer" =>
      WriteBuffer(
        handle=u32_field(args, "handle"),
        offset=u64_or(args, "offset", 0),
      )
    "writeBuffers" => WriteBuffers
    "readBuffer" => {
      let handle = u32_field(args, "handle")
      ReadBuffer(
        handle~,
        offset=u64_or(args, "offset", 0),
        size=required_size(args),
      )
    }
    "mapReadBegin" => {
      let handle = u32_field(args, "handle")
      MapReadBegin(
        handle~,
        offset=u64_or(args, "offset", 0),
        size=required_size(args),
      )
    }
    "mapReadPoll" => MapReadPoll(id=u32_field(args, "id"))
    "mapReadCancel" => MapReadCancel(id=u32_field(args, "id"))
    "destroyBuffer" => DestroyBuffer(handle=u32_field(args, "handle"))
    "createTexture" => CreateTexture(decode_texture(args))
    "textureView" =>
      TextureView(
        texture=u32_field(args, "texture"),
        descriptor=decode_view_descriptor_field(args),
      )
    "destroyTexture" => DestroyTexture(texture=u32_field(args, "texture"))
    "createSampler" => CreateSampler(decode_sampler(args))
    "writeTexture" => {
      let texture = u32_field(args, "texture")
      let mip_level = u32_or(args, "mipLevel", 0)
      let x = u32_or(args, "x", 0)
      let y = u32_or(args, "y", 0)
      let z = u32_or(args, "z", 0)
      let bytes_per_row = u32_field(args, "bytesPerRow")
      let width = u32_field(args, "width")
      let height = u32_field(args, "height")
      let depth_or_array_layers = u32_or(args, "depthOrArrayLayers", 1)
      WriteTexture({
        texture,
        mip_level,
        x,
        y,
        z,
        bytes_per_row,
        width,
        height,
        depth_or_array_layers,
      })
    }
    "createQuerySet" => {
      let name = opt_string(args, "type").unwrap_or("timestamp")
      let type_ = match QueryType::parse(name) {
        Some(kind) => kind
        None => fail("query type \{name} is not implemented in this host build")
      }
      CreateQuerySet({
        label: opt_string(args, "label"),
        type_,
        count: u32_field(args, "count"),
      })
    }
    "createEncoder" => CreateEncoder(label=opt_string(args, "label"))
    "beginPass" => BeginRenderPass(decode_begin_pass(args))
    "beginComputePass" => {
      let encoder = u32_field(args, "encoder")
      BeginComputePass({
        encoder,
        label: opt_string(args, "label"),
        timestamp_writes: decode_timestamp_writes(args),
      })
    }
    "copyBufferToBuffer" => {
      let encoder = u32_field(args, "encoder")
      let source = u32_field(args, "source")
      let source_offset = u64_or(args, "sourceOffset", 0)
      let destination = u32_field(args, "destination")
      let destination_offset = u64_or(args, "destinationOffset", 0)
      let size = required_size(args)
      Copy(
        encoder~,
        copy=BufferToBuffer(
          source~,
          source_offset~,
          destination~,
          destination_offset~,
          size~,
        ),
      )
    }
    "copyBufferToTexture" => {
      let encoder = u32_field(args, "encoder")
      let buffer = u32_field(args, "buffer")
      let buffer_offset = u64_or(args, "bufferOffset", 0)
      let bytes_per_row = optional_u32(args, "bytesPerRow")
      let rows_per_image = optional_u32(args, "rowsPerImage")
      let texture = u32_field(args, "texture")
      let mip_level = u32_or(args, "mipLevel", 0)
      let origin = copy_origin(args)
      let origin_z = u32_or(args, "z", 0)
      let width = u32_field(args, "width")
      let height = u32_field(args, "height")
      let depth_or_array_layers = u32_or(args, "depthOrArrayLayers", 1)
      Copy(
        encoder~,
        copy=BufferToTexture(
          buffer~,
          buffer_offset~,
          bytes_per_row~,
          rows_per_image~,
          texture~,
          mip_level~,
          origin~,
          origin_z~,
          width~,
          height~,
          depth_or_array_layers~,
          aspect=All,
        ),
      )
    }
    "copyTextureToBuffer" => {
      let encoder = u32_field(args, "encoder")
      let texture = u32_field(args, "texture")
      let mip_level = u32_or(args, "mipLevel", 0)
      let origin = copy_origin(args)
      let origin_z = u32_or(args, "z", 0)
      let width = u32_field(args, "width")
      let height = u32_field(args, "height")
      let depth_or_array_layers = u32_or(args, "depthOrArrayLayers", 1)
      let buffer = u32_field(args, "buffer")
      let buffer_offset = u64_or(args, "bufferOffset", 0)
      let bytes_per_row = optional_u32(args, "bytesPerRow")
      let rows_per_image = optional_u32(args, "rowsPerImage")
      Copy(
        encoder~,
        copy=TextureToBuffer(
          texture~,
          mip_level~,
          origin~,
          origin_z~,
          width~,
          height~,
          depth_or_array_layers~,
          aspect=All,
          buffer~,
          buffer_offset~,
          bytes_per_row~,
          rows_per_image~,
        ),
      )
    }
    "copyTextureToTexture" => {
      let encoder = u32_field(args, "encoder")
      let source = u32_field(args, "source")
      let source_mip_level = u32_or(args, "sourceMipLevel", 0)
      let source_origin = origin_from_json(
        field(args, "sourceOrigin").unwrap_or(Json::null()),
      )
      let source_origin_z = u32_or(args, "sourceZ", 0)
      let destination = u32_field(args, "destination")
      let destination_mip_level = u32_or(args, "destinationMipLevel", 0)
      let destination_origin = origin_from_json(
        field(args, "destinationOrigin").unwrap_or(Json::null()),
      )
      let destination_origin_z = u32_or(args, "destinationZ", 0)
      let width = u32_field(args, "width")
      let height = u32_field(args, "height")
      let depth_or_array_layers = u32_or(args, "depthOrArrayLayers", 1)
      Copy(
        encoder~,
        copy=TextureToTexture(
          source~,
          source_mip_level~,
          source_origin~,
          source_origin_z~,
          destination~,
          destination_mip_level~,
          destination_origin~,
          destination_origin_z~,
          width~,
          height~,
          depth_or_array_layers~,
          aspect=All,
        ),
      )
    }
    "clearBuffer" => {
      let encoder = u32_field(args, "encoder")
      let buffer = u32_field(args, "buffer")
      Copy(
        encoder~,
        copy=ClearBuffer(
          buffer~,
          offset=u64_or(args, "offset", 0),
          size=opt_u64(args, "size"),
        ),
      )
    }
    "resolveQuerySet" => {
      let encoder = u32_field(args, "encoder")
      let query_set = u32_field(args, "querySet")
      let first_query = u32_or(args, "firstQuery", 0)
      let query_count = u32_field(args, "queryCount")
      let destination = u32_field(args, "destination")
      ResolveQuerySet({
        encoder,
        query_set,
        first_query,
        query_count,
        destination,
        destination_offset: u64_or(args, "destinationOffset", 0),
      })
    }
    "encoderFinish" => EncoderFinish(encoder=u32_field(args, "encoder"))
    "createRenderBundleEncoder" =>
      CreateRenderBundleEncoder(label=opt_string(args, "label"))
    "passCommands" =>
      PassCommands(
        target=decode_stream_target(args),
        debug_markers=match field(args, "debugMarkers") {
          Some(Array(entries)) =>
            Some(entries.map(fn(entry) { json_str(entry).unwrap_or("") }))
          _ => None
        },
      )
    "submit" =>
      Submit(
        command_buffers=match field(args, "commandBuffers") {
          Some(Array(_)) =>
            decode_handle_array(
              args, "commandBuffers", "command buffer handle is not a number",
            )
          _ => fail("missing commandBuffers")
        },
      )
    "submitFrameBatch" => SubmitFrameBatch
    "submittedWorkDone" => SubmittedWorkDone
    "takeErrors" => TakeErrors
    "lastEncoderSummary" => LastEncoderSummary
    "deferredCount" => DeferredCount
    other => fail("unsupported GPU operation \{other}")
  }
}

///|
fn required_size(args : Json) -> UInt64 raise GpuError {
  match opt_u64(args, "size") {
    Some(size) => size
    None => fail("missing size")
  }
}

///|
/// The copy's texture origin. webgpu.ts sends it nested (`origin: {x, y}`,
/// from `textureCopyFields`); webgpu.rs read top-level `x`/`y`, so a nested
/// origin was dropped there. Both are read; the nested one wins.
fn copy_origin(args : Json) -> (UInt32, UInt32) {
  match present(args, "origin") {
    Some(origin) => origin_from_json(origin)
    None => origin_from_json(args)
  }
}

///|
fn decode_handle_array(
  args : Json,
  key : String,
  message : String,
) -> Array[UInt32] raise GpuError {
  match field(args, key) {
    Some(Array(items)) => {
      let out = []
      for item in items {
        match json_u64(item) {
          Some(n) => out.push(n.to_uint())
          None => fail(message)
        }
      }
      out
    }
    _ => []
  }
}

///|
fn decode_view_descriptor_field(
  args : Json,
) -> TextureViewDescriptor? raise GpuError {
  match present(args, "descriptor") {
    Some(descriptor) => Some(decode_view_descriptor(descriptor))
    None => None
  }
}

///|
pub fn decode_view_descriptor(
  descriptor : Json,
) -> TextureViewDescriptor raise GpuError {
  let format = match opt_string(descriptor, "format") {
    Some(name) => Some(parse_format(name))
    None => None
  }
  let dimension = match opt_string(descriptor, "dimension") {
    Some(name) => Some(parse_view_dimension(name))
    None => None
  }
  let aspect : TextureAspect = match opt_string(descriptor, "aspect") {
    Some("depth-only") => DepthOnly
    Some("stencil-only") => StencilOnly
    _ => All
  }
  {
    label: opt_string(descriptor, "label"),
    format,
    dimension,
    aspect,
    base_mip_level: u32_or(descriptor, "baseMipLevel", 0),
    mip_level_count: opt_u32(descriptor, "mipLevelCount"),
    base_array_layer: u32_or(descriptor, "baseArrayLayer", 0),
    array_layer_count: opt_u32(descriptor, "arrayLayerCount"),
  }
}

///|
fn decode_configure_region(
  args : Json,
) -> ConfigureRegionRequest raise GpuError {
  let handle = u32_field(args, "handle")
  let format = parse_canvas_format(string_field(args, "format"))
  let usage = u32_field(args, "usage")
  let view_formats = match field(args, "viewFormats") {
    Some(Array(values)) => {
      let out = []
      for value in values {
        match json_str(value) {
          Some(name) => out.push(parse_canvas_format(name))
          None => fail("viewFormats entries must be strings")
        }
      }
      out
    }
    _ => []
  }
  let alpha_mode = opt_string(args, "alphaMode").unwrap_or("opaque")
  {
    handle,
    format,
    usage,
    view_formats,
    alpha_opaque: alpha_mode != "premultiplied",
  }
}

///|
fn decode_binding_layout(entry : Json) -> BindingLayout raise GpuError {
  if field(entry, "buffer") is Some(buffer) {
    let name = opt_string(buffer, "type").unwrap_or("uniform")
    return Buffer(
      match name {
        "uniform" => Uniform
        "storage" => Storage
        "read-only-storage" => ReadOnlyStorage
        other => fail("unsupported buffer binding type \{other}")
      },
    )
  }
  if field(entry, "sampler") is Some(sampler) {
    let name = opt_string(sampler, "type").unwrap_or("filtering")
    return Sampler(
      match name {
        "filtering" => Filtering
        "non-filtering" => NonFiltering
        "comparison" => Comparison
        other => fail("unsupported sampler binding type \{other}")
      },
    )
  }
  if field(entry, "storageTexture") is Some(texture) {
    let format = parse_format(string_field(texture, "format"))
    let access : StorageTextureAccess = match
      opt_string(texture, "access").unwrap_or("write-only") {
      "write-only" => WriteOnly
      "read-only" => ReadOnly
      "read-write" => ReadWrite
      other => fail("unsupported storage texture access \{other}")
    }
    let view_dimension = parse_view_dimension(
      opt_string(texture, "viewDimension").unwrap_or("2d"),
    )
    return StorageTexture(format~, access~, view_dimension~)
  }
  if field(entry, "texture") is Some(texture) {
    let sample_type : TextureSampleType = match
      opt_string(texture, "sampleType").unwrap_or("float") {
      "float" => Float
      "unfilterable-float" => UnfilterableFloat
      "depth" => Depth
      "sint" => Sint
      "uint" => Uint
      other => fail("unsupported texture sample type \{other}")
    }
    let view_dimension = parse_view_dimension(
      opt_string(texture, "viewDimension").unwrap_or("2d"),
    )
    return Texture(
      sample_type~,
      view_dimension~,
      multisampled=bool_or(texture, "multisampled", false),
    )
  }
  fail("binding entry names no buffer, texture, storage texture, or sampler")
}

///|
fn decode_layout_entries(
  args : Json,
) -> Array[BindGroupLayoutEntry] raise GpuError {
  let entries = match field(args, "entries") {
    Some(Array(entries)) => entries
    _ => fail("bind group layout needs entries")
  }
  let out = []
  for entry in entries {
    let binding = u32_field(entry, "binding")
    let visibility = u32_field(entry, "visibility")
    let layout = decode_binding_layout(entry)
    out.push({
      binding,
      visibility,
      layout,
      has_dynamic_offset: bool_or(entry, "hasDynamicOffset", false),
      min_binding_size: opt_u64(entry, "minBindingSize"),
    })
  }
  out
}

///|
fn decode_bind_group_entries(
  args : Json,
) -> Array[BindGroupEntry] raise GpuError {
  let entries = match field(args, "entries") {
    Some(Array(entries)) => entries
    _ => fail("bind group needs entries")
  }
  let out = []
  for entry in entries {
    let binding = u32_field(entry, "binding")
    let resource = match field(entry, "resource") {
      Some(resource) => resource
      None => fail("bind group entry \{binding} has no resource")
    }
    let decoded : BindingResource = if opt_u64(resource, "buffer")
      is Some(buffer) {
      Buffer(
        buffer=buffer.to_uint(),
        offset=u64_or(resource, "offset", 0),
        size=opt_u64(resource, "size"),
      )
    } else if opt_u64(resource, "textureView") is Some(view) {
      TextureView(view.to_uint())
    } else if opt_u64(resource, "storageTextureView") is Some(view) {
      StorageTextureView(view.to_uint())
    } else if opt_u64(resource, "sampler") is Some(sampler) {
      Sampler(sampler.to_uint())
    } else {
      fail(
        "bind group entry \{binding} names no buffer, texture view, or sampler",
      )
    }
    out.push({ binding, resource: decoded, })
  }
  out
}

///|
fn decode_blend_component(value : Json) -> BlendComponent raise GpuError {
  let factor = fn(
    key : String,
    fallback : BlendFactor,
  ) -> BlendFactor raise GpuError {
    match opt_string(value, key) {
      Some(name) =>
        match BlendFactor::parse(name) {
          Some(factor) => factor
          None => fail("unsupported blend factor \{name}")
        }
      None => fallback
    }
  }
  let src_factor = factor("srcFactor", One)
  let dst_factor = factor("dstFactor", Zero)
  let operation : BlendOperation = match opt_string(value, "operation") {
    Some(name) =>
      match BlendOperation::parse(name) {
        Some(operation) => operation
        None => fail("unsupported blend operation \{name}")
      }
    None => Add
  }
  { src_factor, dst_factor, operation, }
}

///|
fn decode_color_targets(
  args : Json,
  default_format : TextureFormat,
) -> Array[ColorTargetState?] raise GpuError {
  let targets = match field(args, "targets") {
    Some(Array(targets)) => targets
    _ =>
      return [
        Some({
          format: default_format,
          blend: None,
          write_mask: COLOR_WRITE_ALL,
        }),
      ]
  }
  let out : Array[ColorTargetState?] = []
  for target in targets {
    if target is Null {
      out.push(None)
      continue
    }
    let format = match opt_string(target, "format") {
      Some(name) => parse_format(name)
      None => default_format
    }
    let blend = match present(target, "blend") {
      Some(blend) => {
        let color = decode_blend_component(
          field(blend, "color").unwrap_or(Json::null()),
        )
        let alpha = decode_blend_component(
          field(blend, "alpha").unwrap_or(Json::null()),
        )
        Some({ color, alpha, })
      }
      None => None
    }
    let write_mask = match opt_u64(target, "writeMask") {
      Some(bits) => bits.to_uint() & COLOR_WRITE_ALL
      None => COLOR_WRITE_ALL
    }
    out.push(Some({ format, blend, write_mask, }))
  }
  out
}

///|
fn decode_stencil_face(value : Json) -> StencilFaceState raise GpuError {
  let operation = fn(key : String) -> StencilOperation raise GpuError {
    match opt_string(value, key) {
      Some(name) =>
        match StencilOperation::parse(name) {
          Some(operation) => operation
          None => fail("unsupported stencil operation \{name}")
        }
      None => Keep
    }
  }
  let compare = match opt_string(value, "compare") {
    Some(name) => parse_compare(name)
    None => Always
  }
  let fail_op = operation("failOp")
  let depth_fail_op = operation("depthFailOp")
  let pass_op = operation("passOp")
  { compare, fail_op, depth_fail_op, pass_op, }
}

///|
fn decode_depth_stencil(value : Json) -> DepthStencilState raise GpuError {
  let (front, back, read_mask, write_mask) = match present(value, "stencil") {
    Some(stencil) =>
      (
        decode_stencil_face(field(stencil, "front").unwrap_or(Json::null())),
        decode_stencil_face(field(stencil, "back").unwrap_or(Json::null())),
        u32_or(stencil, "readMask", 0xff),
        u32_or(stencil, "writeMask", 0xff),
      )
    None => (stencil_face_ignore, stencil_face_ignore, 0U, 0U)
  }
  let format = parse_format(string_field(value, "format"))
  let depth_compare = match opt_string(value, "depthCompare") {
    Some(name) => parse_compare(name)
    None => Always
  }
  {
    format,
    depth_write_enabled: bool_or(value, "depthWriteEnabled", false),
    depth_compare,
    stencil_front: front,
    stencil_back: back,
    stencil_read_mask: read_mask,
    stencil_write_mask: write_mask,
    depth_bias: i64_or(value, "depthBias", 0).to_int(),
    depth_bias_slope_scale: Float::from_double(
      f64_or(value, "depthBiasSlopeScale", 0.0),
    ),
    depth_bias_clamp: Float::from_double(f64_or(value, "depthBiasClamp", 0.0)),
  }
}

///|
fn decode_multisample(args : Json) -> MultisampleState raise GpuError {
  guard present(args, "multisample") is Some(multisample) else {
    return { count: 1, mask: 0xffffffff, alpha_to_coverage_enabled: false, }
  }
  let count = u32_or(multisample, "count", 1)
  ensure(
    count == 1 || count == 2 || count == 4 || count == 8,
    "sample count \{count} is not 1, 2, 4, or 8",
  )
  {
    count,
    mask: u32_or(multisample, "mask", 0xffffffff),
    alpha_to_coverage_enabled: bool_or(
      multisample, "alphaToCoverageEnabled", false,
    ),
  }
}

///|
fn decode_primitive(args : Json) -> PrimitiveState raise GpuError {
  let topology = match opt_string(args, "topology") {
    Some(name) =>
      match PrimitiveTopology::parse(name) {
        Some(topology) => topology
        None => fail("unsupported primitive topology \{name}")
      }
    None => TriangleList
  }
  let strip_index_format = match opt_string(args, "stripIndexFormat") {
    Some(name) =>
      match IndexFormat::parse(name) {
        Some(format) => Some(format)
        None => fail("unsupported strip index format \{name}")
      }
    None => None
  }
  // WebGPU spells it "cw"; webgpu.rs matched "clockwise", which no guest sends.
  let front_face : FrontFace = match opt_string(args, "frontFace") {
    Some("cw") | Some("clockwise") => CW
    _ => CCW
  }
  let cull_mode : CullMode = match opt_string(args, "cullMode") {
    Some("front") => Front
    Some("back") => Back
    _ => NoCull
  }
  {
    topology,
    strip_index_format,
    front_face,
    cull_mode,
    unclipped_depth: bool_or(args, "unclippedDepth", false),
  }
}

///|
fn decode_vertex_buffers(
  args : Json,
) -> Array[VertexBufferLayout] raise GpuError {
  guard field(args, "vertexBuffers") is Some(Array(layouts)) else { return [] }
  let out = []
  for layout in layouts {
    let step_mode : VertexStepMode = if opt_string(layout, "stepMode") ==
      Some("instance") {
      Instance
    } else {
      Vertex
    }
    let attributes = []
    if field(layout, "attributes") is Some(Array(entries)) {
      for entry in entries {
        let name = string_field(entry, "format")
        let format = match VertexFormat::parse(name) {
          Some(format) => format
          None => fail("unsupported vertex format \{name}")
        }
        attributes.push({
          format,
          offset: u64_or(entry, "offset", 0),
          shader_location: u32_field(entry, "shaderLocation"),
        })
      }
    }
    let array_stride = match opt_u64(layout, "arrayStride") {
      Some(stride) => stride
      None => fail("a vertex buffer layout needs arrayStride")
    }
    out.push({ array_stride, step_mode, attributes, })
  }
  out
}

///|
fn decode_render_pipeline(
  args : Json,
) -> CreateRenderPipelineRequest raise GpuError {
  let target = string_field(args, "targetFormat")
  let label = opt_string(args, "label")
  let layout = u32_field(args, "layout")
  let vertex_module = u32_field(args, "vertexModule")
  let vertex_entry = opt_string(args, "vertexEntry")
  let fragment_module = match present(args, "fragmentModule") {
    Some(_) => Some(u32_field(args, "fragmentModule"))
    None => None
  }
  let fragment_entry = opt_string(args, "fragmentEntry")
  let target_format = parse_format(target)
  let primitive = decode_primitive(args)
  let targets = decode_color_targets(args, target_format)
  let depth_stencil = match present(args, "depthStencil") {
    Some(value) => Some(decode_depth_stencil(value))
    None => None
  }
  let multisample = decode_multisample(args)
  {
    label,
    layout,
    vertex_module,
    vertex_entry,
    fragment_module,
    fragment_entry,
    target_format,
    targets,
    depth_stencil,
    multisample,
    primitive,
    vertex_buffers: decode_vertex_buffers(args),
  }
}

///|
fn decode_texture(args : Json) -> CreateTextureRequest raise GpuError {
  let size = match field(args, "size") {
    Some(size) => size
    None => fail("createTexture needs size")
  }
  let label = opt_string(args, "label")
  let width = u32_field(size, "width")
  let height = u32_field(size, "height")
  let depth_or_array_layers = u32_or(size, "depthOrArrayLayers", 1)
  let dimension_name = opt_string(args, "dimension").unwrap_or("2d")
  let mip_level_count = u32_or(args, "mipLevelCount", 1)
  let sample_count = u32_or(args, "sampleCount", 1)
  let format = parse_format(string_field(args, "format"))
  let usage = u32_field(args, "usage")
  let view_formats = match present(args, "viewFormats") {
    None => []
    Some(Array(names)) => {
      let out = []
      for entry in names {
        match json_str(entry) {
          Some(name) => out.push(parse_format(name))
          None => fail("viewFormats entry is not a string")
        }
      }
      out
    }
    Some(_) => fail("viewFormats is not an array")
  }
  let dimension = match TextureDimension::parse(dimension_name) {
    Some(dimension) => dimension
    None => fail("unsupported texture dimension \{dimension_name}")
  }
  {
    label,
    width,
    height,
    depth_or_array_layers,
    dimension,
    mip_level_count,
    sample_count,
    format,
    usage,
    view_formats,
  }
}

///|
fn decode_sampler(args : Json) -> SamplerDescriptor raise GpuError {
  let filter = fn(key : String) -> FilterMode {
    if opt_string(args, key) == Some("linear") {
      Linear
    } else {
      Nearest
    }
  }
  let address = fn(key : String) -> AddressMode {
    match opt_string(args, key) {
      Some("clamp-to-edge") => ClampToEdge
      Some("mirror-repeat") => MirrorRepeat
      _ => Repeat
    }
  }
  let compare = match opt_string(args, "compare") {
    None => None
    Some(name) =>
      match CompareFunction::parse(name) {
        Some(compare) => Some(compare)
        None => fail("unsupported sampler compare function \{name}")
      }
  }
  let lod = fn(key : String, fallback : Double) -> Double raise GpuError {
    match field(args, key) {
      None | Some(Null) => fallback
      Some(value) =>
        match json_f64(value) {
          Some(n) => n
          None => fail("\{key} is not a number")
        }
    }
  }
  let lod_min_clamp = Float::from_double(lod("lodMinClamp", 0.0))
  let lod_max_clamp = Float::from_double(lod("lodMaxClamp", 32.0))
  ensure(
    lod_min_clamp >= 0.0 && lod_max_clamp >= lod_min_clamp,
    "sampler lodMinClamp \{lod_min_clamp} / lodMaxClamp \{lod_max_clamp} is out of range",
  )
  let max_anisotropy = match field(args, "maxAnisotropy") {
    None | Some(Null) => 1U
    Some(value) =>
      match json_u64(value) {
        Some(n) if n >= 1 && n <= 16 => n.to_uint()
        _ => fail("maxAnisotropy must be an integer from 1 to 16")
      }
  }
  let mag_filter = filter("magFilter")
  let min_filter = filter("minFilter")
  let mipmap_filter = filter("mipmapFilter")
  ensure(
    max_anisotropy == 1 ||
    (mag_filter == Linear && min_filter == Linear && mipmap_filter == Linear),
    "maxAnisotropy \{max_anisotropy} requires mag, min and mipmap filters to be \"linear\"",
  )
  {
    label: opt_string(args, "label"),
    address_mode_u: address("addressModeU"),
    address_mode_v: address("addressModeV"),
    address_mode_w: address("addressModeW"),
    mag_filter,
    min_filter,
    mipmap_filter: if mipmap_filter == Linear {
      Linear
    } else {
      Nearest
    },
    lod_min_clamp,
    lod_max_clamp,
    compare,
    max_anisotropy,
  }
}

///|
fn decode_timestamp_writes(args : Json) -> TimestampWrites? raise GpuError {
  guard present(args, "timestampWrites") is Some(writes) else { return None }
  let query_set = match opt_u64(writes, "querySet") {
    Some(n) => n.to_uint()
    None => fail("timestampWrites needs a querySet")
  }
  let index = fn(key : String) -> UInt32? raise GpuError {
    match field(writes, key) {
      None | Some(Null) => None
      Some(value) =>
        match json_u64(value) {
          Some(n) => Some(n.to_uint())
          None => fail("timestampWrites.\{key} is not a query index")
        }
    }
  }
  let beginning_of_pass_write_index = index("beginningOfPassWriteIndex")
  let end_of_pass_write_index = index("endOfPassWriteIndex")
  ensure(
    beginning_of_pass_write_index is Some(_) ||
    end_of_pass_write_index is Some(_),
    "timestampWrites needs beginningOfPassWriteIndex or endOfPassWriteIndex",
  )
  Some({ query_set, beginning_of_pass_write_index, end_of_pass_write_index, })
}

///|
fn decode_begin_pass(args : Json) -> BeginRenderPassRequest raise GpuError {
  let color_attachments : Array[ColorAttachment?] = []
  if field(args, "colorAttachments") is Some(Array(attachments)) {
    for attachment in attachments {
      if attachment is Null {
        color_attachments.push(None)
        continue
      }
      color_attachments.push(
        Some({
          view: u32_field(attachment, "view"),
          resolve_target: opt_u32(attachment, "resolveTarget"),
          load: load_op_of(opt_string(attachment, "load")),
          store: store_op_of(opt_string(attachment, "store")),
          clear: color_from_json(field(attachment, "clear")),
        }),
      )
    }
  }
  let depth_stencil_attachment = match present(args, "depthStencilAttachment") {
    None => None
    Some(attachment) => {
      let has = fn(key : String) { field(attachment, key) is Some(_) }
      let depth = !bool_or(attachment, "depthReadOnly", false) &&
        (has("depthLoad") || has("depthStore") || has("depthClearValue"))
      let stencil = !bool_or(attachment, "stencilReadOnly", false) &&
        (has("stencilLoad") || has("stencilStore") || has("stencilClearValue"))
      let view = u32_field(attachment, "view")
      Some({
        view,
        depth: if depth {
          Some({
            load: load_op_of(opt_string(attachment, "depthLoad")),
            store: store_op_of(opt_string(attachment, "depthStore")),
            clear_value: Float::from_double(
              f64_or(attachment, "depthClearValue", 1.0),
            ),
          })
        } else {
          None
        },
        stencil: if stencil {
          Some({
            load: load_op_of(opt_string(attachment, "stencilLoad")),
            store: store_op_of(opt_string(attachment, "stencilStore")),
            clear_value: u32_or(attachment, "stencilClearValue", 0),
          })
        } else {
          None
        },
      })
    }
  }
  let encoder = u32_field(args, "encoder")
  let label = opt_string(args, "label")
  let timestamp_writes = decode_timestamp_writes(args)
  let occlusion_query_set = match field(args, "occlusionQuerySet") {
    None | Some(Null) => None
    Some(value) =>
      match json_u64(value) {
        Some(n) => Some(n.to_uint())
        None => fail("occlusionQuerySet is not a query set handle")
      }
  }
  {
    encoder,
    label,
    color_attachments,
    depth_stencil_attachment,
    timestamp_writes,
    occlusion_query_set,
  }
}
