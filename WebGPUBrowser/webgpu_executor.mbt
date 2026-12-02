///|
/// Browser WebGPU implementation of `@gpu.GpuExecutor` over `opraying/js/WebGPU` (`supported_targets = "js"`).

///|
priv struct WebRegionSlot {
  texture : @WebGPU.GPUTexture?
  context : @WebGPU.GPUCanvasContext?
  format : @gpu.TextureFormat
  alpha_opaque : Bool
  mut preserve_drawing_buffer : Bool
}

///|
priv struct WebRecording {
  encoder : @WebGPU.GPUCommandEncoder
  mut render : @WebGPU.GPURenderPassEncoder?
  mut compute : @WebGPU.GPUComputePassEncoder?
}

///|
priv struct WebMapSlot {
  mut staging : @WebGPU.GPUBuffer?
  mut status : @gpu.MapReadStatus
}

///|
extern "js" fn js_wait_tick(on_done : () -> Unit) -> Unit =
  #| (cb) => {
  #|   if (typeof setTimeout === 'function') setTimeout(cb, 1);
  #|   else Promise.resolve().then(cb);
  #| }

///|
extern "js" fn js_promise_all_3(
  p1 : @JsRuntime.Any,
  p2 : @JsRuntime.Any,
  p3 : @JsRuntime.Any,
  on_ok : (@JsRuntime.Any) -> Unit,
  on_err : (@JsRuntime.Any) -> Unit,
) -> Unit =
  #| (p1, p2, p3, ok, err) => {
  #|   Promise.all([
  #|     Promise.resolve(p1).catch(() => null),
  #|     Promise.resolve(p2).catch(() => null),
  #|     Promise.resolve(p3).catch(() => null),
  #|   ]).then(ok, err);
  #| }

///|
extern "js" fn js_arr_len(arr : @JsRuntime.Any) -> Int32 =
  #| (a) => (a && typeof a.length === 'number') ? (a.length | 0) : 0

///|
extern "js" fn js_arr_get(arr : @JsRuntime.Any, idx : Int32) -> @JsRuntime.Any =
  #| (a, i) => a[i]

///|
extern "js" fn js_limit_f64(
  lim : @JsRuntime.Any,
  key : String,
  fallback : Double,
) -> Double =
  #| (lim, k, fb) => (lim && typeof lim[k] === 'number' && Number.isFinite(lim[k])) ? lim[k] : fb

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
  texture_formats : Map[UInt32, @gpu.TextureFormat]
  views : Map[UInt32, @WebGPU.GPUTextureView]
  view_formats : Map[UInt32, @gpu.TextureFormat]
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
  priv scope_reads : Map[UInt32, Array[@gpu.GpuErrorReport]?]
  priv comp_reads : Map[UInt32, Array[@gpu.CompilationMessage]?]
  priv compilation_infos : Map[UInt32, Array[@gpu.CompilationMessage]]
  uncaptured : Array[@gpu.GpuErrorReport]
  mut error_scope_depth : Int32
  pending_scope_errors : Array[@gpu.GpuErrorReport]
  mut completed : UInt64
  mut uncaptured_sub : @JsRuntime.Subscription?
}

///|
extern "js" fn js_limit_u32(
  lim : @JsRuntime.Any,
  key : String,
  fallback : UInt32,
) -> UInt32 =
  #| (lim, k, fb) => (lim && typeof lim[k] === 'number') ? (lim[k] >>> 0) : (fb >>> 0)

///|
extern "js" fn js_is_nullish(v : @JsRuntime.Any) -> Bool =
  #| (v) => v == null

///|
extern "js" fn js_device_features(
  device : @JsRuntime.Any,
) -> FixedArray[String] =
  #| (d) => {
  #|   const s = d && d.features;
  #|   if (!s || typeof s[Symbol.iterator] !== 'function') return [];
  #|   const out = [];
  #|   for (const item of s) out.push(String(item));
  #|   return out;
  #| }

///|
extern "js" fn js_wgsl_language_features() -> FixedArray[String] =
  #| () => {
  #|   const s = typeof navigator !== 'undefined' && navigator && navigator.gpu && navigator.gpu.wgslLanguageFeatures;
  #|   if (!s || typeof s[Symbol.iterator] !== 'function') return [];
  #|   const out = [];
  #|   for (const item of s) out.push(String(item));
  #|   return out;
  #| }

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
    max_uniform_buffer_binding_size: js_limit_f64(
      lim.as_any(),
      "maxUniformBufferBindingSize",
      @gpu.GpuLimits::default().max_uniform_buffer_binding_size.to_double(),
    ).to_uint64(),
    max_storage_buffer_binding_size: js_limit_f64(
      lim.as_any(),
      "maxStorageBufferBindingSize",
      @gpu.GpuLimits::default().max_storage_buffer_binding_size.to_double(),
    ).to_uint64(),
    min_uniform_buffer_offset_alignment: lim
    .min_uniform_buffer_offset_alignment()
    .reinterpret_as_uint(),
    min_storage_buffer_offset_alignment: lim
    .min_storage_buffer_offset_alignment()
    .reinterpret_as_uint(),
    max_vertex_buffers: lim.max_vertex_buffers().reinterpret_as_uint(),
    max_buffer_size: js_limit_f64(
      lim.as_any(),
      "maxBufferSize",
      @gpu.GpuLimits::default().max_buffer_size.to_double(),
    ).to_uint64(),
    max_vertex_attributes: lim.max_vertex_attributes().reinterpret_as_uint(),
    max_vertex_buffer_array_stride: lim
    .max_vertex_buffer_array_stride()
    .reinterpret_as_uint(),
    max_inter_stage_shader_variables: lim
    .max_inter_stage_shader_variables()
    .reinterpret_as_uint(),
    max_color_attachments: lim.max_color_attachments().reinterpret_as_uint(),
    max_color_attachment_bytes_per_sample: js_limit_u32(
      lim.as_any(),
      "maxColorAttachmentBytesPerSample",
      @gpu.GpuLimits::default().max_color_attachment_bytes_per_sample,
    ),
    max_compute_workgroup_storage_size: js_limit_u32(
      lim.as_any(),
      "maxComputeWorkgroupStorageSize",
      @gpu.GpuLimits::default().max_compute_workgroup_storage_size,
    ),
    max_compute_invocations_per_workgroup: js_limit_u32(
      lim.as_any(),
      "maxComputeInvocationsPerWorkgroup",
      @gpu.GpuLimits::default().max_compute_invocations_per_workgroup,
    ),
    max_compute_workgroup_size_x: js_limit_u32(
      lim.as_any(),
      "maxComputeWorkgroupSizeX",
      @gpu.GpuLimits::default().max_compute_workgroup_size_x,
    ),
    max_compute_workgroup_size_y: js_limit_u32(
      lim.as_any(),
      "maxComputeWorkgroupSizeY",
      @gpu.GpuLimits::default().max_compute_workgroup_size_y,
    ),
    max_compute_workgroup_size_z: js_limit_u32(
      lim.as_any(),
      "maxComputeWorkgroupSizeZ",
      @gpu.GpuLimits::default().max_compute_workgroup_size_z,
    ),
    max_compute_workgroups_per_dimension: js_limit_u32(
      lim.as_any(),
      "maxComputeWorkgroupsPerDimension",
      @gpu.GpuLimits::default().max_compute_workgroups_per_dimension,
    ),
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
  let features = Array::from_fixed_array(js_device_features(device.as_any()))
  {
    backend: "webgpu",
    features,
    limits,
    adapter_features: features.copy(),
    adapter_limits: limits,
    adapter_info,
    wgsl_language_features: Array::from_fixed_array(js_wgsl_language_features()),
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
    texture_formats: Map([]),
    views: Map([]),
    view_formats: Map([]),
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
    scope_reads: Map([]),
    comp_reads: Map([]),
    compilation_infos: Map([]),
    uncaptured: [],
    error_scope_depth: 0,
    pending_scope_errors: [],
    completed: 0UL,
    uncaptured_sub: None,
  }
  let sub = device.on_uncaptured_error(fn(err_opt) {
    match err_opt {
      Some(err) => {
        let raw = err.as_any()
        exec.uncaptured.push({
          kind: gpu_error_kind_from_js(raw),
          message: err.message(),
        })
      }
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
  #|   const want = [
  #|     "depth32float-stencil8",
  #|     "rg11b10ufloat-renderable",
  #|     "float32-filterable",
  #|     "indirect-first-instance",
  #|     "bgra8unorm-storage",
  #|   ];
  #|   navigator.gpu.requestAdapter().then((adapter) => {
  #|     if (!adapter) { onErr("requestAdapter returned null"); return; }
  #|     const requiredFeatures = want.filter((f) => adapter.features && adapter.features.has(f));
  #|     const req = requiredFeatures.length > 0
  #|       ? adapter.requestDevice({ requiredFeatures }).catch(() => adapter.requestDevice())
  #|       : adapter.requestDevice();
  #|     return req.then((dev) => {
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
/// Unsubscribe device events, destroy all tracked browser GPU buffers,
/// textures, query sets, staging buffers, and canvas contexts, clear handle
/// maps, and destroy the underlying `GPUDevice`.
pub fn WebGpuExecutor::dispose(self : WebGpuExecutor) -> Unit {
  match self.uncaptured_sub {
    Some(sub) => {
      sub.cancel()
      self.uncaptured_sub = None
    }
    None => ()
  }
  for _, slot in self.maps {
    match slot.staging {
      Some(st) => st.destroy() catch { _ => () }
      None => ()
    }
    slot.staging = None
  }
  self.maps.clear()
  for _, slot in self.regions {
    match slot.texture {
      Some(t) => t.destroy() catch { _ => () }
      None => ()
    }
    match slot.context {
      Some(ctx) => {
        let _ = ctx.as_any().call_method("unconfigure", []) catch {
            _ => @JsRuntime.undefined()
          }
      }
      None => ()
    }
  }
  self.regions.clear()
  for _, b in self.buffers {
    b.destroy() catch {
      _ => ()
    }
  }
  self.buffers.clear()
  for _, t in self.textures {
    t.destroy() catch {
      _ => ()
    }
  }
  self.textures.clear()
  self.texture_formats.clear()
  for _, qs in self.query_sets {
    let _ = qs.as_any().call_method("destroy", []) catch {
        _ => @JsRuntime.undefined()
      }
  }
  self.query_sets.clear()
  self.views.clear()
  self.view_formats.clear()
  self.samplers.clear()
  self.shaders.clear()
  self.compilation_infos.clear()
  self.bind_group_layouts.clear()
  self.pipeline_layouts.clear()
  self.bind_groups.clear()
  self.render_pipelines.clear()
  self.compute_pipelines.clear()
  self.encoders.clear()
  self.command_buffers.clear()
  self.scope_reads.clear()
  self.comp_reads.clear()
  self.surface_contexts.clear()
  let _ = self.device.as_any().call_method("destroy", []) catch {
      _ => @JsRuntime.undefined()
    }
}

///|
/// Destroy all browser GPU resources owned by this executor and the underlying
/// `GPUDevice` (alias for `dispose` matching `WgpuExecutor::destroy`).
pub fn WebGpuExecutor::destroy(self : WebGpuExecutor) -> Unit {
  self.dispose()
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
  self.device.push_error_scope(@WebGPU.GPUErrorFilter::OutOfMemory) catch {
    _ => ()
  }
  self.device.push_error_scope(@WebGPU.GPUErrorFilter::Internal) catch {
    _ => ()
  }
  self.error_scope_depth += 1
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn end_error_scope(self) {
  if self.error_scope_depth > 0 {
    self.error_scope_depth -= 1
    for _ in 0..<3 {
      try {
        let promise = self.device.as_any().call_method("popErrorScope", [])
        js_promise_then(
          promise,
          fn(res) {
            if !js_is_nullish(res) {
              let report : @gpu.GpuErrorReport = {
                kind: gpu_error_kind_from_js(res),
                message: js_gpu_error_message(res),
              }
              self.pending_scope_errors.push(report)
            }
          },
          fn(_) { () },
        )
      } catch {
        _ => ()
      }
    }
  }
  let drained = self.pending_scope_errors.copy()
  self.pending_scope_errors.clear()
  drained
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn pop_error_scope_begin(
  self,
  id,
) {
  if self.error_scope_depth <= 0 {
    self.scope_reads.set(id, Some([]))
    return
  }
  self.error_scope_depth -= 1
  self.scope_reads.set(id, None)
  let p1 = self.device.as_any().call_method("popErrorScope", []) catch {
      _ => @JsRuntime.null()
    }
  let p2 = self.device.as_any().call_method("popErrorScope", []) catch {
      _ => @JsRuntime.null()
    }
  let p3 = self.device.as_any().call_method("popErrorScope", []) catch {
      _ => @JsRuntime.null()
    }
  js_promise_all_3(
    p1,
    p2,
    p3,
    fn(arr) {
      let out : Array[@gpu.GpuErrorReport] = []
      let n = js_arr_len(arr)
      for i = 0; i < n; i = i + 1 {
        let item = js_arr_get(arr, i)
        if !js_is_nullish(item) {
          out.push({
            kind: gpu_error_kind_from_js(item),
            message: js_gpu_error_message(item),
          })
        }
      }
      self.scope_reads.set(id, Some(out))
    },
    fn(_) { self.scope_reads.set(id, Some([])) },
  )
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn pop_error_scope_poll(
  self,
  id,
) {
  match self.scope_reads.get(id) {
    Some(Some(errs)) => {
      let _ = self.scope_reads.remove(id)
      Some(errs)
    }
    Some(None) => None
    None => Some([])
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn poll(_self) {
  ()
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn wait_async(_self, on_done) {
  js_wait_tick(on_done)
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
      let cfg = js_new_obj()
      js_set(cfg, "device", self.device.as_any())
      js_set_str(cfg, "format", desc.format.name())
      js_set_u32(cfg, "usage", desc.usage)
      js_set_str(
        cfg,
        "alphaMode",
        if desc.alpha_opaque {
          "opaque"
        } else {
          "premultiplied"
        },
      )
      if !desc.view_formats.is_empty() {
        let vfs = js_new_arr()
        for vf in desc.view_formats {
          let _ = to_web_texture_format(vf)
          js_arr_push(vfs, @JsRuntime.any(vf.name()))
        }
        js_set(cfg, "viewFormats", vfs)
      }
      let _ = ctx.as_any().call_method("configure", [cfg]) catch {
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
  let prev_preserve = match self.regions.get(region) {
    Some(old) => {
      match old.texture {
        Some(t) => t.destroy() catch { _ => () }
        None => ()
      }
      old.preserve_drawing_buffer
    }
    None => true
  }
  self.regions.set(region, {
    texture: tex_opt,
    context: ctx_opt,
    format: desc.format,
    alpha_opaque: desc.alpha_opaque,
    preserve_drawing_buffer: prev_preserve,
  })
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
      match slot.context {
        Some(ctx) => {
          let _ = ctx.as_any().call_method("unconfigure", []) catch {
              _ => @JsRuntime.undefined()
            }
        }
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
  let resolved_format = match desc {
    Some({ format: Some(f), .. }) => f
    _ => slot.format
  }
  let v = match slot.context {
    Some(ctx) =>
      match desc {
        Some(d) => {
          let tex = ctx.get_current_texture() catch { e => raise js_err(e) }
          let view_desc = to_web_view_desc_obj(d)
          let raw = tex.as_any().call_method("createView", [view_desc]) catch {
              e => raise js_err(e)
            }
          @JsRuntime.identity(raw)
        }
        None => ctx.current_texture_view() catch { e => raise js_err(e) }
      }
    None => {
      let tex = match slot.texture {
        Some(t) => t
        None => raise @gpu.GpuError::GpuError("region \{region} has no texture")
      }
      match desc {
        Some(d) => {
          let view_desc = to_web_view_desc_obj(d)
          let raw = tex.as_any().call_method("createView", [view_desc]) catch {
              e => raise js_err(e)
            }
          @JsRuntime.identity(raw)
        }
        None => tex.create_view() catch { e => raise js_err(e) }
      }
    }
  }
  self.views.set(view, v)
  self.view_formats.set(view, resolved_format)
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
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn read_region_rgba8_begin(
  self,
  id,
  region,
  width,
  height,
) {
  let slot = match self.regions.get(region) {
    Some(s) => s
    None => raise @gpu.GpuError::GpuError("unknown region \{region}")
  }
  let tex = match slot.texture {
    Some(t) => t
    None =>
      match slot.context {
        Some(ctx) => ctx.get_current_texture() catch { e => raise js_err(e) }
        None => raise @gpu.GpuError::GpuError("region \{region} has no texture")
      }
  }
  self.read_tex_rgba8_async_slot(
    id,
    tex,
    slot.format,
    0U,
    0U,
    width,
    height,
    slot.alpha_opaque,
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

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn present_frame(_self) {
  ()
}

///|
extern "js" fn js_preferred_canvas_format() -> String =
  #| () => (typeof navigator !== 'undefined' && navigator.gpu && typeof navigator.gpu.getPreferredCanvasFormat === 'function') ? String(navigator.gpu.getPreferredCanvasFormat()) : ''

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn region_set_preserve_drawing_buffer(
  self,
  region,
  preserve,
) {
  if self.regions.get(region) is Some(slot) {
    slot.preserve_drawing_buffer = preserve
  }
}

///|
pub impl @gpu.GpuExecutor for WebGpuExecutor with fn surface_capabilities(
  _self,
  _node_id,
) {
  let pref = match @gpu.TextureFormat::parse(js_preferred_canvas_format()) {
    Some(f) if f.is_canvas_format() => f
    _ => @gpu.TextureFormat::BGRA8Unorm
  }
  let alt : @gpu.TextureFormat = if pref == @gpu.TextureFormat::BGRA8Unorm {
    @gpu.TextureFormat::RGBA8Unorm
  } else {
    @gpu.TextureFormat::BGRA8Unorm
  }
  {
    formats: [pref, alt, @gpu.TextureFormat::RGBA16Float],
    present_modes: [@gpu.PresentMode::AutoVsync, @gpu.PresentMode::Fifo],
    alpha_opaque_supported: true,
    alpha_premultiplied_supported: true,
    usages: @gpu.TEXTURE_USAGE_RENDER_ATTACHMENT |
    @gpu.TEXTURE_USAGE_COPY_SRC |
    @gpu.TEXTURE_USAGE_COPY_DST |
    @gpu.TEXTURE_USAGE_TEXTURE_BINDING,
  }
}
