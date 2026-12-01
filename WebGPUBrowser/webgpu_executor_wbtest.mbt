///|
test "WebGpuExecutor enum/descriptor helpers convert cleanly" {
  assert_eq(to_web_blend_factor(@gpu.BlendFactor::SrcAlpha), "src-alpha")
  assert_eq(
    to_web_blend_factor(@gpu.BlendFactor::OneMinusSrcAlpha),
    "one-minus-src-alpha",
  )
  assert_eq(to_web_blend_op(@gpu.BlendOperation::Add), "add")
  assert_eq(to_web_view_dim_str(@gpu.TextureViewDimension::D2Array), "2d-array")
  let fmt = to_web_texture_format(@gpu.TextureFormat::RGBA8Unorm)
  assert_eq(fmt.to_string(), "rgba8unorm")
  let avail = WebGpuExecutor::is_webgpu_available()
  assert_true(avail || !avail)
}

///|
extern "js" fn make_mock_webgpu_env() -> @JsRuntime.Any =
  #| () => {
  #|   const log = {
  #|     pipelines: [],
  #|     renderPasses: [],
  #|     computePasses: [],
  #|     bindGroups: [],
  #|     bindGroupLayouts: [],
  #|     writeBuffers: [],
  #|     writeTextures: [],
  #|     stencilRefs: [],
  #|     setBindGroups: [],
  #|     errorScopesPushed: [],
  #|     errorScopesPopped: 0,
  #|     canvasConfigures: [],
  #|     canvasUnconfigures: 0,
  #|     destroyedTextures: [],
  #|   };
  #|   let nextScopeErr = null;
  #|   let nextTexId = 1;
  #|   let failNextCreateTexture = false;
  #|   const makePass = () => ({
  #|     setPipeline: () => {},
  #|     setBindGroup: (idx, grp, offs) => { log.setBindGroups.push({ idx, offs }); },
  #|     setVertexBuffer: () => {},
  #|     setIndexBuffer: () => {},
  #|     draw: () => {},
  #|     drawIndexed: () => {},
  #|     drawIndirect: () => {},
  #|     drawIndexedIndirect: () => {},
  #|     setViewport: () => {},
  #|     setScissorRect: () => {},
  #|     setBlendConstant: () => {},
  #|     setStencilReference: (r) => { log.stencilRefs.push(r); },
  #|     pushDebugGroup: () => {},
  #|     popDebugGroup: () => {},
  #|     insertDebugMarker: () => {},
  #|     beginOcclusionQuery: () => {},
  #|     endOcclusionQuery: () => {},
  #|     dispatchWorkgroups: () => {},
  #|     dispatchWorkgroupsIndirect: () => {},
  #|     end: () => {},
  #|   });
  #|   const queue = {
  #|     writeBuffer: (buf, offset, data) => {
  #|       log.writeBuffers.push({ offset, isU8: data instanceof Uint8Array, len: data.byteLength, b0: data[0] });
  #|     },
  #|     writeTexture: (dst, data, layout, size) => {
  #|       log.writeTextures.push({ isU8: data instanceof Uint8Array, len: data.byteLength, bpr: layout.bytesPerRow, w: size.width, h: size.height });
  #|     },
  #|     submit: () => {},
  #|     onSubmittedWorkDone: () => Promise.resolve(),
  #|   };
  #|   const device = {
  #|     queue,
  #|     features: new Set(['timestamp-query', 'depth32float-stencil8']),
  #|     limits: {
  #|       maxTextureDimension1D: 8192,
  #|       maxTextureDimension2D: 8192,
  #|       maxTextureDimension3D: 2048,
  #|       maxTextureArrayLayers: 256,
  #|       maxBindGroups: 4,
  #|       maxBindingsPerBindGroup: 1000,
  #|       maxDynamicUniformBuffersPerPipelineLayout: 8,
  #|       maxDynamicStorageBuffersPerPipelineLayout: 4,
  #|       maxSampledTexturesPerShaderStage: 16,
  #|       maxSamplersPerShaderStage: 16,
  #|       maxStorageBuffersPerShaderStage: 8,
  #|       maxStorageTexturesPerShaderStage: 4,
  #|       maxUniformBuffersPerShaderStage: 12,
  #|       maxUniformBufferBindingSize: 65536,
  #|       maxStorageBufferBindingSize: 134217728,
  #|       minUniformBufferOffsetAlignment: 256,
  #|       minStorageBufferOffsetAlignment: 256,
  #|       maxVertexBuffers: 8,
  #|       maxBufferSize: 268435456,
  #|       maxVertexAttributes: 16,
  #|       maxVertexBufferArrayStride: 2048,
  #|       maxInterStageShaderVariables: 16,
  #|       maxColorAttachments: 8,
  #|       maxColorAttachmentBytesPerSample: 64,
  #|       maxComputeWorkgroupStorageSize: 32768,
  #|       maxComputeInvocationsPerWorkgroup: 512,
  #|       maxComputeWorkgroupSizeX: 512,
  #|       maxComputeWorkgroupSizeY: 512,
  #|       maxComputeWorkgroupSizeZ: 64,
  #|       maxComputeWorkgroupsPerDimension: 65535,
  #|     },
  #|     adapterInfo: { vendor: 'mock', architecture: 'mock-arch', device: 'mock-dev', description: 'mock-gpu', subgroupMinSize: 4, subgroupMaxSize: 32 },
  #|     addEventListener: () => {},
  #|     removeEventListener: () => {},
  #|     pushErrorScope: (f) => { log.errorScopesPushed.push(f); },
  #|     popErrorScope: () => {
  #|       log.errorScopesPopped += 1;
  #|       const e = nextScopeErr;
  #|       nextScopeErr = null;
  #|       return { then: (ok) => { ok(e); } };
  #|     },
  #|     createShaderModule: (d) => ({ _kind: 'shader', d }),
  #|     createBindGroupLayout: (d) => { log.bindGroupLayouts.push(d); return { _kind: 'bgl', d }; },
  #|     createPipelineLayout: (d) => ({ _kind: 'pl', d }),
  #|     createBindGroup: (d) => { log.bindGroups.push(d); return { _kind: 'bg', d }; },
  #|     createRenderPipeline: (d) => { log.pipelines.push(d); return { _kind: 'rp', d }; },
  #|     createComputePipeline: (d) => ({ _kind: 'cp', d }),
  #|     createBuffer: (d) => ({ _kind: 'buf', d, destroy: () => {} }),
  #|     createTexture: (d) => {
  #|       if (failNextCreateTexture) {
  #|         failNextCreateTexture = false;
  #|         throw new Error('mock createTexture failure');
  #|       }
  #|       const id = nextTexId++;
  #|       return {
  #|         _kind: 'tex',
  #|         id,
  #|         d,
  #|         createView: (vd) => ({ _kind: 'view', vd }),
  #|         destroy: () => {
  #|           log.destroyedTextures.push({
  #|             id,
  #|             w: d && d.size ? d.size.width : 0,
  #|             h: d && d.size ? d.size.height : 0,
  #|           });
  #|         },
  #|       };
  #|     },
  #|     createSampler: (d) => ({ _kind: 'smp', d }),
  #|     createQuerySet: (d) => ({ _kind: 'qs', d }),
  #|     createCommandEncoder: () => ({
  #|       beginRenderPass: (d) => { log.renderPasses.push(d); return makePass(); },
  #|       beginComputePass: (d) => { log.computePasses.push(d); return makePass(); },
  #|       finish: () => ({ _kind: 'cb' }),
  #|     }),
  #|   };
  #|   const canvasCtx = {
  #|     configure: (cfg) => { log.canvasConfigures.push(cfg); },
  #|     unconfigure: () => { log.canvasUnconfigures += 1; },
  #|     getCurrentTexture: () => ({ createView: (vd) => ({ _kind: 'canvas-view', vd }) }),
  #|   };
  #|   class GPUOutOfMemoryError { constructor(m) { this.message = m; } }
  #|   return {
  #|     device,
  #|     canvasCtx,
  #|     log,
  #|     setNextScopeOom: (m) => { nextScopeErr = new GPUOutOfMemoryError(m); },
  #|     setFailNextCreateTexture: () => { failNextCreateTexture = true; },
  #|   };
  #| }

///|
extern "js" fn js_get_prop(o : @JsRuntime.Any, k : String) -> @JsRuntime.Any =
  #| (o, k) => o[k]

///|
extern "js" fn js_check_mock_assertions(log : @JsRuntime.Any) -> String =
  #| (log) => {
  #|   const rp = log.pipelines[0];
  #|   if (!rp) return 'missing render pipeline';
  #|   if (rp.multisample.mask !== 4294967295) return 'bad mask: ' + rp.multisample.mask;
  #|   if (rp.depthStencil.stencilReadMask !== 255) return 'bad stencilReadMask: ' + rp.depthStencil.stencilReadMask;
  #|   if (rp.depthStencil.stencilWriteMask !== 255) return 'bad stencilWriteMask: ' + rp.depthStencil.stencilWriteMask;
  #|   if (rp.depthStencil.stencilFront.passOp !== 'replace') return 'bad stencilFront.passOp: ' + rp.depthStencil.stencilFront.passOp;
  #|   const pass = log.renderPasses[0];
  #|   if (!pass) return 'missing render pass';
  #|   if (pass.depthStencilAttachment.depthReadOnly !== false) return 'bad depthReadOnly: ' + pass.depthStencilAttachment.depthReadOnly;
  #|   if (pass.depthStencilAttachment.stencilReadOnly !== false) return 'bad stencilReadOnly for depth24plus: ' + pass.depthStencilAttachment.stencilReadOnly;
  #|   if (!pass.occlusionQuerySet) return 'missing occlusionQuerySet';
  #|   if (!pass.timestampWrites || pass.timestampWrites.beginningOfPassWriteIndex !== 0) return 'missing render timestampWrites';
  #|   const cpass = log.computePasses[0];
  #|   if (!cpass || !cpass.timestampWrites || cpass.timestampWrites.endOfPassWriteIndex !== 1) return 'missing compute timestampWrites';
  #|   if (log.stencilRefs[0] !== 4294967295) return 'bad stencilRef: ' + log.stencilRefs[0];
  #|   if (log.setBindGroups[0].offs[0] !== 4294967295) return 'bad dynamicOffset: ' + log.setBindGroups[0].offs[0];
  #|   if (log.bindGroups[0].entries[0].resource.offset !== 4294967296) return 'bad u64 bindGroup offset: ' + log.bindGroups[0].entries[0].resource.offset;
  #|   if (!log.writeBuffers[0].isU8 || log.writeBuffers[0].offset !== 4294967296 || log.writeBuffers[0].b0 !== 42) return 'bad writeBuffer: ' + JSON.stringify(log.writeBuffers[0]);
  #|   if (!log.writeTextures[0].isU8 || log.writeTextures[0].bpr !== 16) return 'bad writeTexture: ' + JSON.stringify(log.writeTextures[0]);
  #|   if (log.errorScopesPushed.join(',') !== 'validation,out-of-memory,internal') return 'bad errorScopesPushed: ' + log.errorScopesPushed.join(',');
  #|   if (log.errorScopesPopped !== 3) return 'bad errorScopesPopped: ' + log.errorScopesPopped;
  #|   if (log.canvasConfigures.length !== 1 || log.canvasConfigures[0].viewFormats[0] !== 'bgra8unorm-srgb') return 'bad canvas configure';
  #|   if (log.canvasUnconfigures !== 1) return 'missing canvas unconfigure';
  #|   return 'ok';
  #| }

///|
test "WebGpuExecutor mocked GPUDevice verifies P0/P1 invariants" {
  let env = make_mock_webgpu_env()
  let device : @WebGPU.GPUDevice = @JsRuntime.identity(
    js_get_prop(env, "device"),
  )
  let exec = WebGpuExecutor::new(device)
  defer exec.dispose()

  // Real limits & features extracted from device.
  let facts = @gpu.GpuExecutor::device_facts(exec)
  assert_eq(facts.limits.max_color_attachment_bytes_per_sample, 64U)
  assert_eq(facts.limits.max_compute_invocations_per_workgroup, 512U)
  assert_true(facts.features.contains("timestamp-query"))

  // Canvas view_formats + unconfigure on release.
  let ctx : @WebGPU.GPUCanvasContext = @JsRuntime.identity(
    js_get_prop(env, "canvasCtx"),
  )
  exec.register_surface_context(7, ctx)
  @gpu.GpuExecutor::region_allocate(exec, 100U, {
    target: @gpu.RegionTarget::Surface(node_id=7),
    width: 64U,
    height: 64U,
    format: @gpu.TextureFormat::BGRA8Unorm,
    usage: 0x10U,
    view_formats: [@gpu.TextureFormat::BGRA8UnormSrgb],
    alpha_opaque: true,
    generation: 1U,
  })
  @gpu.GpuExecutor::region_release(exec, 100U)

  // Buffer + U64 offset (>2GiB) + zero-copy writeBuffer.
  @gpu.GpuExecutor::create_buffer(exec, 1U, {
    label: Some("big"),
    size: 0x2_0000_0000UL,
    usage: 0x8CU,
  })
  let payload = b"\x00\x2a\x00\x00"
  @gpu.GpuExecutor::write_buffer(exec, 1U, 0x1_0000_0000UL, payload[1:4])

  // Texture + Depth24Plus view + zero-copy writeTexture.
  @gpu.GpuExecutor::create_texture(exec, 2U, {
    label: Some("color"),
    width: 4U,
    height: 4U,
    depth_or_array_layers: 1U,
    dimension: @gpu.TextureDimension::D2,
    mip_level_count: 1U,
    sample_count: 1U,
    format: @gpu.TextureFormat::RGBA8Unorm,
    usage: 0x12U,
    view_formats: [],
  })
  @gpu.GpuExecutor::create_texture_view(exec, 3U, 2U, None)
  @gpu.GpuExecutor::write_texture(
    exec,
    {
      texture: 2U,
      mip_level: 0U,
      x: 0U,
      y: 0U,
      z: 0U,
      bytes_per_row: 16U,
      width: 4U,
      height: 1U,
      depth_or_array_layers: 1U,
    },
    payload[:],
  )
  @gpu.GpuExecutor::create_texture(exec, 4U, {
    label: Some("depth"),
    width: 4U,
    height: 4U,
    depth_or_array_layers: 1U,
    dimension: @gpu.TextureDimension::D2,
    mip_level_count: 1U,
    sample_count: 1U,
    format: @gpu.TextureFormat::Depth24Plus,
    usage: 0x10U,
    view_formats: [],
  })
  @gpu.GpuExecutor::create_texture_view(exec, 5U, 4U, None)

  // Shader, BGL, BG (with U64 offset), QuerySet, RenderPipeline (mask=0xFFFFFFFF, stencil).
  @gpu.GpuExecutor::create_shader(exec, 6U, None, "")
  @gpu.GpuExecutor::create_bind_group_layout(exec, 7U, {
    label: None,
    entries: [
      {
        binding: 0U,
        visibility: 4U,
        layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Storage),
        has_dynamic_offset: true,
        min_binding_size: Some(0x1_0000_0000UL),
      },
    ],
  })
  @gpu.GpuExecutor::create_bind_group(exec, 8U, {
    label: None,
    layout: 7U,
    entries: [
      {
        binding: 0U,
        resource: @gpu.BindingResource::Buffer(
          buffer=1U,
          offset=0x1_0000_0000UL,
          size=Some(64UL),
        ),
      },
    ],
  })
  @gpu.GpuExecutor::create_query_set(exec, 9U, {
    label: None,
    type_: @gpu.QueryType::Timestamp,
    count: 2U,
  })
  @gpu.GpuExecutor::create_render_pipeline(exec, 10U, {
    label: None,
    layout: 0U,
    vertex_module: 6U,
    vertex_entry_point: "vs",
    vertex_buffers: [],
    fragment: None,
    primitive: {
      topology: @gpu.PrimitiveTopology::TriangleList,
      strip_index_format: None,
      front_face: @gpu.FrontFace::CCW,
      cull_mode: @gpu.CullMode::NoCull,
      unclipped_depth: false,
    },
    depth_stencil: Some({
      format: @gpu.TextureFormat::Depth24Plus,
      depth_write_enabled: true,
      depth_compare: @gpu.CompareFunction::Less,
      stencil_front: {
        compare: @gpu.CompareFunction::Always,
        fail_op: @gpu.StencilOperation::Keep,
        depth_fail_op: @gpu.StencilOperation::Keep,
        pass_op: @gpu.StencilOperation::Replace,
      },
      stencil_back: {
        compare: @gpu.CompareFunction::Always,
        fail_op: @gpu.StencilOperation::Keep,
        depth_fail_op: @gpu.StencilOperation::Keep,
        pass_op: @gpu.StencilOperation::Keep,
      },
      stencil_read_mask: 0xFFU,
      stencil_write_mask: 0xFFU,
      depth_bias: 0,
      depth_bias_slope_scale: 0.0,
      depth_bias_clamp: 0.0,
    }),
    multisample: {
      count: 1U,
      mask: 0xFFFFFFFFU,
      alpha_to_coverage_enabled: false,
    },
  })

  // Render pass + Compute pass with depth-only aspect, occlusion, timestamps, unsigned stencil ref & dynamic offset.
  @gpu.GpuExecutor::begin_encoder(exec, 11U, None)
  @gpu.GpuExecutor::begin_render_pass(exec, 11U, {
    label: None,
    color_attachments: [
      Some({
        view: 3U,
        resolve_target: None,
        load: @gpu.LoadOp::Clear,
        store: @gpu.StoreOp::Store,
        clear: { r: 0.0, g: 0.0, b: 0.0, a: 1.0, },
      }),
    ],
    depth_stencil_attachment: Some({
      view: 5U,
      depth: Some({
        load: @gpu.LoadOp::Clear,
        store: @gpu.StoreOp::Store,
        clear_value: 1.0,
      }),
      stencil: None,
    }),
    timestamp_writes: Some({
      query_set: 9U,
      beginning_of_pass_write_index: Some(0U),
      end_of_pass_write_index: None,
    }),
    occlusion_query_set: Some(9U),
  })
  @gpu.GpuExecutor::render_command(
    exec,
    11U,
    @gpu.PassCommand::SetStencilReference(0xFFFFFFFFU),
  )
  @gpu.GpuExecutor::render_command(
    exec,
    11U,
    @gpu.PassCommand::SetBindGroup(index=0U, group=8U, dynamic_offsets=[
      0xFFFFFFFFU,
    ]),
  )
  @gpu.GpuExecutor::end_render_pass(exec, 11U)

  // Unopened end_render_pass must raise GpuError.
  let unopened_err = try {
    @gpu.GpuExecutor::end_render_pass(exec, 11U)
    false
  } catch {
    @gpu.GpuError(_) => true
  }
  assert_true(unopened_err)

  @gpu.GpuExecutor::begin_compute_pass(exec, 11U, {
    label: None,
    timestamp_writes: Some({
      query_set: 9U,
      beginning_of_pass_write_index: None,
      end_of_pass_write_index: Some(1U),
    }),
  })
  @gpu.GpuExecutor::end_compute_pass(exec, 11U)

  // Error scope: 3 filters, OOM mapping, NO duplication into uncaptured.
  let _ = env.call_method("setNextScopeOom", [@JsRuntime.any("oom test")]) catch {
    _ => @JsRuntime.undefined()
  }
  @gpu.GpuExecutor::begin_error_scope(exec)
  let scoped = @gpu.GpuExecutor::end_error_scope(exec)
  assert_eq(scoped.length(), 1)
  assert_eq(scoped[0].kind, @gpu.GpuErrorKind::OutOfMemory)
  assert_eq(scoped[0].message, "oom test")
  assert_eq(@gpu.GpuExecutor::take_uncaptured_errors(exec).length(), 0)

  assert_eq(js_check_mock_assertions(js_get_prop(env, "log")), "ok")
}

///|
extern "js" fn js_check_canvas_ctx_assertions(log : @JsRuntime.Any) -> String =
  #| (log) => {
  #|   if (log.canvasConfigures.length !== 2) return 'expected 2 configures, got ' + log.canvasConfigures.length;
  #|   if (log.canvasConfigures[0].format !== 'bgra8unorm') return 'bad format: ' + log.canvasConfigures[0].format;
  #|   if (log.canvasConfigures[0].viewFormats[0] !== 'bgra8unorm-srgb') return 'bad viewFormats';
  #|   if (log.renderPasses.length !== 1) return 'expected 1 render pass, got ' + log.renderPasses.length;
  #|   if (log.canvasUnconfigures !== 1) return 'expected 1 unconfigure, got ' + log.canvasUnconfigures;
  #|   return 'ok';
  #| }

///|
test "WebGpuExecutor GpuCanvasContext over mocked browser GPUDevice" {
  let env = make_mock_webgpu_env()
  let device : @WebGPU.GPUDevice = @JsRuntime.identity(
    js_get_prop(env, "device"),
  )
  let canvas_ctx : @WebGPU.GPUCanvasContext = @JsRuntime.identity(
    js_get_prop(env, "canvasCtx"),
  )
  let exec = WebGpuExecutor::new(device)
  defer exec.dispose()
  exec.register_surface_context(10, canvas_ctx)

  let ctx = @gpu.GpuContext::new(exec)
  let dev = ctx.device()
  let canvas = dev.get_canvas_context(
    10,
    width=64U,
    height=32U,
    format=@gpu.TextureFormat::BGRA8Unorm,
    view_formats=[@gpu.TextureFormat::BGRA8UnormSrgb],
  )
  assert_eq(canvas.node_id(), 10)
  assert_eq(canvas.width(), 64U)
  assert_eq(canvas.height(), 32U)
  assert_eq(canvas.format(), @gpu.TextureFormat::BGRA8Unorm)
  assert_eq(exec.configured_region_count(), 1)

  let view = canvas.get_current_texture_view()
  let enc = dev.create_command_encoder(label="browser-canvas")
  let pass = enc.begin_render_pass([
    Some(
      @gpu.color_attachment(view, clear={ r: 0.25, g: 0.5, b: 0.75, a: 1.0, }),
    ),
  ])
  pass.end()
  ignore(dev.submit([enc.finish()]))
  ctx.present_frame()
  view.release()

  canvas.configure(width=128U, height=64U)
  assert_eq(canvas.width(), 128U)
  assert_eq(canvas.height(), 64U)

  canvas.unconfigure()
  assert_eq(exec.configured_region_count(), 0)
  assert_eq(js_check_canvas_ctx_assertions(js_get_prop(env, "log")), "ok")
}

///|
extern "js" fn js_check_offscreen_reconfigure_assertions(
  log : @JsRuntime.Any,
) -> String =
  #| (log) => {
  #|   const ds = log.destroyedTextures;
  #|   if (ds.length !== 3) return 'expected 3 destroyed textures, got ' + ds.length;
  #|   if (ds[0].w !== 64 || ds[0].h !== 32) return 'bad destroyed[0]: ' + JSON.stringify(ds[0]);
  #|   if (ds[1].w !== 128 || ds[1].h !== 64) return 'bad destroyed[1]: ' + JSON.stringify(ds[1]);
  #|   if (ds[2].w !== 256 || ds[2].h !== 128) return 'bad destroyed[2]: ' + JSON.stringify(ds[2]);
  #|   return 'ok';
  #| }

///|
extern "js" fn js_destroyed_texture_count(log : @JsRuntime.Any) -> Int32 =
  #| (log) => log.destroyedTextures.length

///|
test "WebGpuExecutor offscreen region reconfigure destroys old texture and configure failure guards context" {
  let env = make_mock_webgpu_env()
  let device : @WebGPU.GPUDevice = @JsRuntime.identity(
    js_get_prop(env, "device"),
  )
  let log = js_get_prop(env, "log")
  let exec = WebGpuExecutor::new(device)
  defer exec.dispose()

  let ctx = @gpu.GpuContext::new(exec)
  let dev = ctx.device()
  // No surface context registered for node 20 -> offscreen GPUTexture fallback.
  let canvas = dev.get_canvas_context(20, width=64U, height=32U)
  assert_eq(js_destroyed_texture_count(log), 0)

  // Reconfigure must destroy the previous offscreen GPUTexture.
  canvas.configure(width=128U, height=64U)
  assert_eq(js_destroyed_texture_count(log), 1)

  // If region_allocate fails, configure must mark context unconfigured so
  // subsequent get_current_texture_view() fails cleanly.
  let _ = env.call_method("setFailNextCreateTexture", []) catch {
    _ => @JsRuntime.undefined()
  }
  let alloc_failed = try {
    canvas.configure(width=256U, height=128U)
    false
  } catch {
    @gpu.GpuError(_) => true
  }
  assert_true(alloc_failed)
  let view_after_fail = try {
    let _ = canvas.get_current_texture_view()
    false
  } catch {
    @gpu.GpuError(_) => true
  }
  assert_true(view_after_fail)

  // Reconfiguring again succeeds, destroys the previous texture, and restores
  // view acquisition; unconfigure destroys the final texture.
  canvas.configure(width=256U, height=128U)
  assert_eq(js_destroyed_texture_count(log), 2)
  let view = canvas.get_current_texture_view()
  view.release()
  canvas.unconfigure()
  assert_eq(js_check_offscreen_reconfigure_assertions(log), "ok")
}

///|
test "0.5.0 WebGpuExecutor release_* and destroy() clean maps, plus fast RGBA8/FP16 conversion" {
  let env = make_mock_webgpu_env()
  let device : @WebGPU.GPUDevice = @JsRuntime.identity(
    js_get_prop(env, "device"),
  )
  let exec = WebGpuExecutor::new(device)
  let ctx = @gpu.GpuContext::new(exec)
  let dev = ctx.device()

  let buf = dev.create_buffer_init(
    @gpu.u32_array_to_bytes([1U, 2U, 3U, 4U])[:],
    usage=@gpu.BUFFER_USAGE_STORAGE,
  )
  let shader = dev.create_shader_module(
    "@compute @workgroup_size(1) fn main() {}",
  )
  let sampler = dev.create_sampler()
  let bgl = dev.create_bind_group_layout([])
  let pl = dev.create_pipeline_layout([bgl])
  let bg = dev.create_bind_group(bgl, [])
  let rp = dev.create_render_pipeline(layout=pl, shader)
  let cp = dev.create_compute_pipeline(layout=pl, shader)
  assert_eq(exec.shaders.length(), 1)
  assert_eq(exec.samplers.length(), 1)
  assert_eq(exec.bind_group_layouts.length(), 1)
  assert_eq(exec.pipeline_layouts.length(), 1)
  assert_eq(exec.bind_groups.length(), 1)
  assert_eq(exec.render_pipelines.length(), 1)
  assert_eq(exec.compute_pipelines.length(), 1)

  bg.release()
  rp.release()
  cp.release()
  pl.release()
  bgl.release()
  sampler.release()
  shader.release()
  assert_eq(exec.shaders.length(), 0)
  assert_eq(exec.samplers.length(), 0)
  assert_eq(exec.bind_group_layouts.length(), 0)
  assert_eq(exec.pipeline_layouts.length(), 0)
  assert_eq(exec.bind_groups.length(), 0)
  assert_eq(exec.render_pipelines.length(), 0)
  assert_eq(exec.compute_pipelines.length(), 0)

  // Fast RGBA8 zero-copy & integer FP16 conversion.
  let raw_rgba = b"\x01\x02\x03\x04\x05\x06\x07\x08"
  assert_eq(
    js_convert_rows_to_rgba8(
      raw_rgba,
      @gpu.TextureFormat::RGBA8Unorm,
      2U,
      1U,
      8U,
      false,
    ),
    raw_rgba,
  )
  let f16_raw = b"\x00\x00\x00\x34\x00\x38\x00\x3a\x00\x3c\x00\x40\x00\xbc\x00\x7e"
  assert_eq(
    js_convert_rows_to_rgba8(
      f16_raw,
      @gpu.TextureFormat::RGBA16Float,
      2U,
      1U,
      16U,
      false,
    ),
    b"\x00\x40\x80\xbf\xff\xff\x00\x00",
  )

  // destroy() clears all remaining live buffers/maps cleanly.
  ignore(buf)
  assert_eq(exec.buffers.length(), 1)
  exec.destroy()
  assert_eq(exec.buffers.length(), 0)
  assert_eq(exec.regions.length(), 0)
}
