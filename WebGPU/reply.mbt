///|
/// - **Overlay**: sum-view
/// What one guest call answers: JSON for every op and every failure, or raw
/// bytes (`readBuffer`, `mapReadPoll`, `readRegionRgba`, `readTextureRgba`),
/// which the bridge hands over as an ArrayBuffer.
#derive(Eq, Debug)
pub(all) enum DispatchReply {
  Str(String)
  Bytes(Bytes)
}

///|
fn num(value : UInt32) -> Json {
  Json::number(value.to_double())
}

///|
fn num64(value : UInt64) -> Json {
  Json::number(value.to_double())
}

///|
fn opt_num64(value : UInt64?) -> Json {
  match value {
    Some(n) => num64(n)
    None => Json::null()
  }
}

///|
/// `{"__error": message}`: the JS bridge throws it.
pub fn error_json(message : String) -> String {
  ({ "__error": Json::string(message) } : Json).stringify()
}

///|
/// The reply of an op that raised a device error the per-op scope caught:
/// the object is still returned (WebGPU hands out an invalid object), with
/// `__gpuError` for the guest's error scopes.
pub fn attach_gpu_error(
  reply : Json,
  op : String,
  error : GpuErrorReport,
) -> Json {
  match reply {
    Object(map) => {
      map["__gpuError"] = {
        "type": Json::string(error.kind.name()),
        "message": Json::string("gpu.\{op}: \{error.message}"),
      }
      Json::object(map)
    }
    other => other
  }
}

///|
fn handle_reply(handle : UInt32) -> Json {
  { "handle": num(handle) }
}

///|
fn strings_json(values : Array[String]) -> Json {
  Json::array(values.map(fn(value) { Json::string(value) }))
}

///|
pub fn limits_json(limits : GpuLimits) -> Json {
  {
    "maxTextureDimension1D": num(limits.max_texture_dimension_1d),
    "maxTextureDimension2D": num(limits.max_texture_dimension_2d),
    "maxTextureDimension3D": num(limits.max_texture_dimension_3d),
    "maxTextureArrayLayers": num(limits.max_texture_array_layers),
    "maxBindGroups": num(limits.max_bind_groups),
    "maxBindGroupsPlusVertexBuffers": num(
      limits.max_bind_groups + limits.max_vertex_buffers,
    ),
    "maxBindingsPerBindGroup": num(limits.max_bindings_per_bind_group),
    "maxDynamicUniformBuffersPerPipelineLayout": num(
      limits.max_dynamic_uniform_buffers_per_pipeline_layout,
    ),
    "maxDynamicStorageBuffersPerPipelineLayout": num(
      limits.max_dynamic_storage_buffers_per_pipeline_layout,
    ),
    "maxSampledTexturesPerShaderStage": num(
      limits.max_sampled_textures_per_shader_stage,
    ),
    "maxSamplersPerShaderStage": num(limits.max_samplers_per_shader_stage),
    "maxStorageBuffersPerShaderStage": num(
      limits.max_storage_buffers_per_shader_stage,
    ),
    "maxStorageTexturesPerShaderStage": num(
      limits.max_storage_textures_per_shader_stage,
    ),
    "maxUniformBuffersPerShaderStage": num(
      limits.max_uniform_buffers_per_shader_stage,
    ),
    "maxUniformBufferBindingSize": num64(limits.max_uniform_buffer_binding_size),
    "maxStorageBufferBindingSize": num64(limits.max_storage_buffer_binding_size),
    "minUniformBufferOffsetAlignment": num(
      limits.min_uniform_buffer_offset_alignment,
    ),
    "minStorageBufferOffsetAlignment": num(
      limits.min_storage_buffer_offset_alignment,
    ),
    "maxVertexBuffers": num(limits.max_vertex_buffers),
    "maxBufferSize": num64(limits.max_buffer_size),
    "maxVertexAttributes": num(limits.max_vertex_attributes),
    "maxVertexBufferArrayStride": num(limits.max_vertex_buffer_array_stride),
    "maxInterStageShaderComponents": num(
      limits.max_inter_stage_shader_variables * 4,
    ),
    "maxInterStageShaderVariables": num(limits.max_inter_stage_shader_variables),
    "maxColorAttachments": num(limits.max_color_attachments),
    "maxColorAttachmentBytesPerSample": num(
      limits.max_color_attachment_bytes_per_sample,
    ),
    "maxComputeWorkgroupStorageSize": num(
      limits.max_compute_workgroup_storage_size,
    ),
    "maxComputeInvocationsPerWorkgroup": num(
      limits.max_compute_invocations_per_workgroup,
    ),
    "maxComputeWorkgroupSizeX": num(limits.max_compute_workgroup_size_x),
    "maxComputeWorkgroupSizeY": num(limits.max_compute_workgroup_size_y),
    "maxComputeWorkgroupSizeZ": num(limits.max_compute_workgroup_size_z),
    "maxComputeWorkgroupsPerDimension": num(
      limits.max_compute_workgroups_per_dimension,
    ),
  }
}

///|
/// `probe` with facts. `features` / `limits` are the shared device's: it is
/// the only device a guest can be handed.
pub fn probe_json(facts : DeviceFacts) -> Json {
  let info = facts.adapter_info
  {
    "available": true,
    "backend": Json::string(facts.backend),
    "format": Json::string(region_format.name()),
    "maxTextureDimension2D": num(facts.limits.max_texture_dimension_2d),
    "maxBufferSize": num64(facts.limits.max_buffer_size),
    "features": strings_json(facts.features),
    "limits": limits_json(facts.limits),
    "adapterFeatures": strings_json(facts.adapter_features),
    "adapterLimits": limits_json(facts.adapter_limits),
    "adapterInfo": {
      "vendor": Json::string(info.vendor),
      "architecture": Json::string(info.architecture),
      "device": Json::string(info.device),
      "description": Json::string(info.description),
      "subgroupMinSize": num(info.subgroup_min_size),
      "subgroupMaxSize": num(info.subgroup_max_size),
    },
    "wgslLanguageFeatures": strings_json(facts.wgsl_language_features),
  }
}

///|
fn compilation_info_json(messages : Array[CompilationMessage]) -> Json {
  {
    "messages": Json::array(
      messages.map(fn(message) {
        {
          "message": Json::string(message.message),
          "type": Json::string(
            match message.type_ {
              Error => "error"
              Warning => "warning"
              Info => "info"
            },
          ),
          "lineNum": opt_num64(message.line_num),
          "linePos": opt_num64(message.line_pos),
          "offset": opt_num64(message.offset),
          "length": opt_num64(message.length),
        }
      }),
    ),
  }
}

///|
fn region_size_json(
  handle : UInt32,
  region : RegionRecord,
) -> Map[String, Json] {
  {
    "handle": num(handle),
    "width": num(region.logical.0),
    "height": num(region.logical.1),
    "pixelWidth": num(region.pixel.0),
    "pixelHeight": num(region.pixel.1),
  }
}

///|
/// `[width u32][height u32][rgba8 rows]`, little-endian header.
fn rgba_readback(width : UInt32, height : UInt32, rgba : Bytes) -> Bytes {
  let out = @buffer.Buffer(capacity=8 + rgba.length())
  out.write_uint_le(width)
  out.write_uint_le(height)
  out.write_bytesview(rgba[:])
  out.to_bytes()
}
