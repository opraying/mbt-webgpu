///|
/// Browser WebGPU implementation of `@gpu.GpuExecutor` over `opraying/js/WebGPU` (`supported_targets = "js"`).

///|
priv struct WebRegionSlot {
  texture : @WebGPU.GPUTexture?
  context : @WebGPU.GPUCanvasContext?
}

///|
priv struct WebRecording {
  encoder : @WebGPU.GPUCommandEncoder
  mut render : @WebGPU.GPURenderPassEncoder?
  mut compute : @WebGPU.GPUComputePassEncoder?
}

///|
priv struct WebMapSlot {
  staging : @WebGPU.GPUBuffer
  mut status : @gpu.MapReadStatus
}

///|
extern "js" fn js_promise_then(
  p : @JsRuntime.Any,
  on_ok : (@JsRuntime.Any) -> Unit,
  on_err : (@JsRuntime.Any) -> Unit,
) -> Unit =
  #| (p, ok, err) => { if (p && typeof p.then === 'function') p.then(ok, err); }

///|
/// WebGPU browser executor wrapping a `GPUDevice` + `GPUQueue`.
pub struct WebGpuExecutor {
  device : @WebGPU.GPUDevice
  queue : @WebGPU.GPUQueue
  facts : @gpu.DeviceFacts
  gpu_state : @gpu.GpuState
  buffers : Map[UInt32, @WebGPU.GPUBuffer]
  textures : Map[UInt32, @WebGPU.GPUTexture]
  views : Map[UInt32, @WebGPU.GPUTextureView]
  samplers : Map[UInt32, @WebGPU.GPUSampler]
  shaders : Map[UInt32, @WebGPU.GPUShaderModule]
  bind_group_layouts : Map[UInt32, @WebGPU.GPUBindGroupLayout]
  pipeline_layouts : Map[UInt32, @WebGPU.GPUPipelineLayout]
  bind_groups : Map[UInt32, @WebGPU.GPUBindGroup]
  render_pipelines : Map[UInt32, @WebGPU.GPURenderPipeline]
  compute_pipelines : Map[UInt32, @WebGPU.GPUComputePipeline]
  query_sets : Map[UInt32, @WebGPU.GPUQuerySet]
  priv regions : Map[UInt32, WebRegionSlot]
  surface_contexts : Map[Int32, @WebGPU.GPUCanvasContext]
  priv encoders : Map[UInt32, WebRecording]
  command_buffers : Map[UInt32, @WebGPU.GPUCommandBuffer]
  priv maps : Map[UInt32, WebMapSlot]
  uncaptured : Array[@gpu.GpuErrorReport]
  mut error_scope_depth : Int32
  pending_scope_errors : Array[@gpu.GpuErrorReport]
  mut completed : UInt64
  mut uncaptured_sub : @JsRuntime.Subscription?
}

///|
fn extract_device_facts(device : @WebGPU.GPUDevice) -> @gpu.DeviceFacts {
  let lim = device.limits()
  let limits : @gpu.GpuLimits = {
    max_texture_dimension_1d: lim
    .max_texture_dimension1d()
    .reinterpret_as_uint(),
    max_texture_dimension_2d: lim
    .max_texture_dimension2d()
    .reinterpret_as_uint(),
    max_texture_dimension_3d: lim
    .max_texture_dimension3d()
    .reinterpret_as_uint(),
    max_texture_array_layers: lim
    .max_texture_array_layers()
    .reinterpret_as_uint(),
    max_bind_groups: lim.max_bind_groups().reinterpret_as_uint(),
    max_bindings_per_bind_group: lim
    .max_bindings_per_bind_group()
    .reinterpret_as_uint(),
    max_dynamic_uniform_buffers_per_pipeline_layout: lim
    .max_dynamic_uniform_buffers_per_pipeline_layout()
    .reinterpret_as_uint(),
    max_dynamic_storage_buffers_per_pipeline_layout: lim
    .max_dynamic_storage_buffers_per_pipeline_layout()
    .reinterpret_as_uint(),
    max_sampled_textures_per_shader_stage: lim
    .max_sampled_textures_per_shader_stage()
    .reinterpret_as_uint(),
    max_samplers_per_shader_stage: lim
    .max_samplers_per_shader_stage()
    .reinterpret_as_uint(),
    max_storage_buffers_per_shader_stage: lim
    .max_storage_buffers_per_shader_stage()
    .reinterpret_as_uint(),
    max_storage_textures_per_shader_stage: lim
    .max_storage_textures_per_shader_stage()
    .reinterpret_as_uint(),
    max_uniform_buffers_per_shader_stage: lim
    .max_uniform_buffers_per_shader_stage()
    .reinterpret_as_uint(),
    max_uniform_buffer_binding_size: lim
    .max_uniform_buffer_binding_size()
    .to_uint64(),
    max_storage_buffer_binding_size: lim
    .max_storage_buffer_binding_size()
    .to_uint64(),
    min_uniform_buffer_offset_alignment: lim
    .min_uniform_buffer_offset_alignment()
    .reinterpret_as_uint(),
    min_storage_buffer_offset_alignment: lim
    .min_storage_buffer_offset_alignment()
    .reinterpret_as_uint(),
    max_vertex_buffers: lim.max_vertex_buffers().reinterpret_as_uint(),
    max_buffer_size: lim.max_buffer_size().to_uint64(),
    max_vertex_attributes: lim.max_vertex_attributes().reinterpret_as_uint(),
    max_vertex_buffer_array_stride: lim
    .max_vertex_buffer_array_stride()
    .reinterpret_as_uint(),
    max_inter_stage_shader_variables: lim
    .max_inter_stage_shader_variables()
    .reinterpret_as_uint(),
    max_color_attachments: lim.max_color_attachments().reinterpret_as_uint(),
    max_color_attachment_bytes_per_sample: @gpu.GpuLimits::default().max_color_attachment_bytes_per_sample,
    max_compute_workgroup_storage_size: @gpu.GpuLimits::default().max_compute_workgroup_storage_size,
    max_compute_invocations_per_workgroup: @gpu.GpuLimits::default().max_compute_invocations_per_workgroup,
    max_compute_workgroup_size_x: @gpu.GpuLimits::default().max_compute_workgroup_size_x,
    max_compute_workgroup_size_y: @gpu.GpuLimits::default().max_compute_workgroup_size_y,
    max_compute_workgroup_size_z: @gpu.GpuLimits::default().max_compute_workgroup_size_z,
    max_compute_workgroups_per_dimension: @gpu.GpuLimits::default().max_compute_workgroups_per_dimension,
  }
  let ai = device.adapter_info()
  let adapter_info : @gpu.AdapterInfo = {
    vendor: ai.vendor(),
    architecture: ai.architecture(),
    device: ai.device(),
    description: ai.description(),
    subgroup_min_size: ai.subgroup_min_size().reinterpret_as_uint(),
    subgroup_max_size: ai.subgroup_max_size().reinterpret_as_uint(),
  }
  {
    backend: "webgpu",
    features: [],
    limits,
    adapter_features: [],
    adapter_limits: limits,
    adapter_info,
    wgsl_language_features: [],
  }
}

///|
pub fn WebGpuExecutor::new(device : @WebGPU.GPUDevice) -> WebGpuExecutor {
  let facts = extract_device_facts(device)
  let exec : WebGpuExecutor = {
    device,
    queue: device.queue(),
    facts,
    gpu_state: @gpu.GpuState::new(),
    buffers: Map([]),
    textures: Map([]),
    views: Map([]),
    samplers: Map([]),
    shaders: Map([]),
    bind_group_layouts: Map([]),
    pipeline_layouts: Map([]),
    bind_groups: Map([]),
    render_pipelines: Map([]),
    compute_pipelines: Map([]),
    query_sets: Map([]),
    regions: Map([]),
    surface_contexts: Map([]),
    encoders: Map([]),
    command_buffers: Map([]),
    maps: Map([]),
    uncaptured: [],
    error_scope_depth: 0,
    pending_scope_errors: [],
    completed: 0UL,
    uncaptured_sub: None,
  }
  let sub = device.on_uncaptured_error(fn(err_opt) {
    match err_opt {
      Some(err) =>
        exec.uncaptured.push({
          kind: @gpu.GpuErrorKind::Validation,
          message: err.message(),
        })
      None => ()
    }
  })
  exec.uncaptured_sub = Some(sub)
  exec
}

///|
/// Register a `GPUCanvasContext` for a mounted `GpuSurface` host node id.
pub fn WebGpuExecutor::register_surface_context(
  self : WebGpuExecutor,
  node_id : Int32,
  context : @WebGPU.GPUCanvasContext,
) -> Unit {
  self.surface_contexts.set(node_id, context)
}

///|
/// Remove the canvas context binding for `node_id`.
pub fn WebGpuExecutor::unregister_surface_context(
  self : WebGpuExecutor,
  node_id : Int32,
) -> Unit {
  let _ = self.surface_contexts.remove(node_id)
}

///|
pub fn WebGpuExecutor::is_webgpu_available() -> Bool {
  @WebGPU.is_available()
}

///|
/// Acquire the default browser `GPUAdapter` + `GPUDevice` asynchronously and construct
/// a live `WebGpuExecutor`.
pub fn WebGpuExecutor::request_default_async(
  on_ready : (WebGpuExecutor) -> Unit,
  on_error : (String) -> Unit,
) -> Unit {
  if !@WebGPU.is_available() {
    on_error("WebGPU unavailable in this host")
    return
  }
  js_request_webgpu_device(
    fn(dev_any) {
      match @WebGPU.GPUDevice::cast(dev_any) {
        Some(dev) => on_ready(WebGpuExecutor::new(dev))
        None => on_error("requestDevice returned non-GPUDevice")
      }
    },
    on_error,
  )
}

///|
extern "js" fn js_request_webgpu_device(
  on_device : (@JsRuntime.Any) -> Unit,
  on_error : (String) -> Unit,
) -> Unit =
  #| (onDev, onErr) => {
  #|   if (typeof navigator === "undefined" || !navigator.gpu) {
  #|     onErr("navigator.gpu unavailable");
  #|     return;
  #|   }
  #|   navigator.gpu.requestAdapter().then((adapter) => {
  #|     if (!adapter) { onErr("requestAdapter returned null"); return; }
  #|     return adapter.requestDevice().then((dev) => {
  #|       if (!dev) onErr("requestDevice returned null");
  #|       else onDev(dev);
  #|     });
  #|   }).catch((e) => onErr(String(e && e.message ? e.message : e)));
  #| }

///|
pub fn WebGpuExecutor::surface_context_count(self : WebGpuExecutor) -> Int32 {
  self.surface_contexts.length()
}

///|
pub fn WebGpuExecutor::configured_region_count(self : WebGpuExecutor) -> Int32 {
  self.regions.length()
}

///|
pub fn WebGpuExecutor::execute_frame_batch(
  self : WebGpuExecutor,
  batch : @gpu.FrameBatch,
) -> Result[String, String] {
  let wire = @gpu.encode_frame_batch(batch) catch {
    err => return Err("encode_frame_batch failed: \{err}")
  }
  self.execute_hgp1_bytes(wire)
}

///|
pub fn WebGpuExecutor::execute_hgp1_bytes(
  self : WebGpuExecutor,
  wire : Bytes,
) -> Result[String, String] {
  match @gpu.dispatch(self.gpu_state, self, "submitFrameBatch", "{}", wire) {
    Str(s) => if s.contains("\"__error\"") { Err(s) } else { Ok(s) }
    Bytes(b) => Ok("{\"bytes\":\{b.length()}}")
  }
}

///|
pub fn WebGpuExecutor::dispose(self : WebGpuExecutor) -> Unit {
  match self.uncaptured_sub {
    Some(sub) => {
      sub.cancel()
      self.uncaptured_sub = None
    }
    None => ()
  }
}

///|
fn WebGpuExecutor::lookup_buffer(
  self : WebGpuExecutor,
  handle : UInt32,
) -> @WebGPU.GPUBuffer raise @gpu.GpuError {
  match self.buffers.get(handle) {
    Some(b) => b
    None => raise @gpu.GpuError::GpuError("unknown buffer \{handle}")
  }
}

///|
fn WebGpuExecutor::lookup_texture(
  self : WebGpuExecutor,
  handle : UInt32,
) -> @WebGPU.GPUTexture raise @gpu.GpuError {
  match self.textures.get(handle) {
    Some(t) => t
    None =>
      match self.regions.get(handle) {
        Some(slot) =>
          match slot.texture {
            Some(t) => t
            None =>
              match slot.context {
                Some(ctx) =>
                  ctx.get_current_texture() catch {
                    e => raise js_err(e)
                  }
                None =>
                  raise @gpu.GpuError::GpuError(
                    "region \{handle} has no texture",
                  )
              }
          }
        None => raise @gpu.GpuError::GpuError("unknown texture \{handle}")
      }
  }
}

///|
fn WebGpuExecutor::lookup_view(
  self : WebGpuExecutor,
  handle : UInt32,
) -> @WebGPU.GPUTextureView raise @gpu.GpuError {
  match self.views.get(handle) {
    Some(v) => v
    None => raise @gpu.GpuError::GpuError("unknown view \{handle}")
  }
}

///|
fn WebGpuExecutor::lookup_encoder(
  self : WebGpuExecutor,
  handle : UInt32,
) -> WebRecording raise @gpu.GpuError {
  match self.encoders.get(handle) {
    Some(r) => r
    None => raise @gpu.GpuError::GpuError("unknown encoder \{handle}")
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn device_facts(self) {
  self.facts
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn begin_error_scope(self) {
  self.device.push_error_scope(@WebGPU.GPUErrorFilter::Validation) catch {
    _ => ()
  }
  self.error_scope_depth += 1
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn end_error_scope(self) {
  if self.error_scope_depth > 0 {
    self.error_scope_depth -= 1
    try {
      let promise = self.device.as_any().call_method("popErrorScope", [])
      js_promise_then(
        promise,
        fn(res) {
          let err_opt : @WebGPU.GPUError? = @JsRuntime.identity_option(res)
          match err_opt {
            Some(err) => {
              let report : @gpu.GpuErrorReport = {
                kind: @gpu.GpuErrorKind::Validation,
                message: err.message(),
              }
              self.pending_scope_errors.push(report)
              self.uncaptured.push(report)
            }
            None => ()
          }
        },
        fn(_) { () },
      )
    } catch {
      _ => ()
    }
  }
  let drained = self.pending_scope_errors.copy()
  self.pending_scope_errors.clear()
  drained
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn poll(self) {
  for err in self.pending_scope_errors {
    self.uncaptured.push(err)
  }
  self.pending_scope_errors.clear()
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn take_uncaptured_errors(
  self,
) {
  let out = self.uncaptured.copy()
  self.uncaptured.clear()
  out
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn region_allocate(
  self,
  region,
  desc,
) {
  let fmt = to_web_texture_format(desc.format)
  let ctx_opt = match desc.target {
    Surface(node_id~) => self.surface_contexts.get(node_id)
    Offscreen => None
  }
  let mut tex_opt : @WebGPU.GPUTexture? = None
  match ctx_opt {
    Some(ctx) => {
      let cfg = @WebGPU.GPUCanvasConfiguration::new(
        device=self.device,
        format=fmt,
        usage=desc.usage.reinterpret_as_int(),
        alpha_mode=if desc.alpha_opaque {
          @WebGPU.GPUCanvasAlphaMode::Opaque
        } else {
          @WebGPU.GPUCanvasAlphaMode::Premultiplied
        },
      )
      ctx.configure_typed(cfg) catch {
        e => raise js_err(e)
      }
    }
    None => {
      let vfs : Array[@WebGPU.GPUTextureFormat] = []
      for vf in desc.view_formats {
        vfs.push(to_web_texture_format(vf))
      }
      let t = self.device.create_texture_2d(
        width=desc.width.reinterpret_as_int(),
        height=desc.height.reinterpret_as_int(),
        format=fmt,
        usage=desc.usage.reinterpret_as_int(),
        view_formats=vfs,
      ) catch {
        e => raise js_err(e)
      }
      tex_opt = Some(t)
    }
  }
  self.regions.set(region, { texture: tex_opt, context: ctx_opt, })
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn region_release(
  self,
  region,
) {
  match self.regions.get(region) {
    Some(slot) => {
      match slot.texture {
        Some(t) => t.destroy() catch { _ => () }
        None => ()
      }
      let _ = self.regions.remove(region)
    }
    None => ()
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn create_region_view(
  self,
  view,
  region,
  desc,
) {
  let slot = match self.regions.get(region) {
    Some(s) => s
    None => raise @gpu.GpuError::GpuError("unknown region \{region}")
  }
  let v = match slot.context {
    Some(ctx) => ctx.current_texture_view() catch { e => raise js_err(e) }
    None => {
      let tex = match slot.texture {
        Some(t) => t
        None => raise @gpu.GpuError::GpuError("region \{region} has no texture")
      }
      match desc {
        Some(d) => {
          let fmt = match d.format {
            Some(f) => Some(to_web_texture_format(f))
            None => None
          }
          tex.create_view(
            label?=d.label,
            format?=fmt,
            dimension?=d.dimension.map(to_web_view_dimension),
            aspect=to_web_aspect(d.aspect),
            base_mip_level=d.base_mip_level.reinterpret_as_int(),
            mip_level_count?=d.mip_level_count.map(fn(c) {
              c.reinterpret_as_int()
            }),
            base_array_layer=d.base_array_layer.reinterpret_as_int(),
            array_layer_count?=d.array_layer_count.map(fn(c) {
              c.reinterpret_as_int()
            }),
          ) catch {
            e => raise js_err(e)
          }
        }
        None => tex.create_view() catch { e => raise js_err(e) }
      }
    }
  }
  self.views.set(view, v)
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn read_region_rgba8(
  _self,
  _region,
  _width,
  _height,
) {
  raise @gpu.GpuError::GpuError(
    "synchronous read_region_rgba8 unsupported on browser WebGPU",
  )
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn read_region_pixel(
  _self,
  _region,
  _x,
  _y,
) {
  raise @gpu.GpuError::GpuError(
    "synchronous read_region_pixel unsupported on browser WebGPU",
  )
}
