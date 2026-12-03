///|
/// Mock env for 0.6.2 leak/fast-path tests: counts buffer destroy/unmap,
/// scripts `mapAsync` / `getMappedRange` / `submit` / `onSubmittedWorkDone`.
extern "js" fn make_062_env() -> @JsRuntime.Any =
  #| () => {
  #|   const log = {
  #|     setBindGroups: [],
  #|     destroyedBuffers: 0,
  #|     unmappedBuffers: 0,
  #|     workDoneCalls: 0,
  #|     viewsCreated: 0,
  #|   };
  #|   const cfg = { mapMode: 'ok', failSubmit: false, workDone: 'pending' };
  #|   const makePass = () => ({
  #|     setPipeline: () => {},
  #|     setBindGroup: (idx, grp, offs) => {
  #|       log.setBindGroups.push({ idx, argc: offs === undefined ? 2 : 3, offs });
  #|     },
  #|     dispatchWorkgroups: () => {},
  #|     end: () => {},
  #|   });
  #|   const makeBuffer = (d) => ({
  #|     _kind: 'buf',
  #|     d,
  #|     destroy: () => { log.destroyedBuffers += 1; },
  #|     unmap: () => { log.unmappedBuffers += 1; },
  #|     mapAsync: () => {
  #|       if (cfg.mapMode === 'throw') throw new Error('mock mapAsync failure');
  #|       return { then: (ok) => { ok(undefined); } };
  #|     },
  #|     getMappedRange: (off, size) => {
  #|       if (cfg.mapMode === 'bad-range') throw new Error('mock getMappedRange failure');
  #|       const ab = new ArrayBuffer(size);
  #|       const u8 = new Uint8Array(ab);
  #|       for (let i = 0; i < size; i++) u8[i] = (i + 1) & 0xff;
  #|       return ab;
  #|     },
  #|   });
  #|   const queue = {
  #|     writeBuffer: () => {},
  #|     writeTexture: () => {},
  #|     submit: () => { if (cfg.failSubmit) throw new Error('mock submit failure'); },
  #|     onSubmittedWorkDone: () => {
  #|       log.workDoneCalls += 1;
  #|       if (cfg.workDone === 'sync') return { then: (ok) => { ok(undefined); } };
  #|       return { then: () => {} };
  #|     },
  #|   };
  #|   const device = {
  #|     queue,
  #|     features: new Set([]),
  #|     limits: {},
  #|     adapterInfo: { vendor: 'mock', architecture: '', device: '', description: '', subgroupMinSize: 4, subgroupMaxSize: 32 },
  #|     addEventListener: () => {},
  #|     removeEventListener: () => {},
  #|     createShaderModule: (d) => ({ _kind: 'shader', d }),
  #|     createBindGroupLayout: (d) => ({ _kind: 'bgl', d }),
  #|     createPipelineLayout: (d) => ({ _kind: 'pl', d }),
  #|     createBindGroup: (d) => ({ _kind: 'bg', d }),
  #|     createComputePipeline: (d) => ({ _kind: 'cp', d }),
  #|     createBuffer: (d) => makeBuffer(d),
  #|     createTexture: (d) => ({
  #|       _kind: 'tex',
  #|       d,
  #|       createView: (vd) => { log.viewsCreated += 1; return { _kind: 'view', vd }; },
  #|       destroy: () => {},
  #|     }),
  #|     createCommandEncoder: () => ({
  #|       beginRenderPass: () => makePass(),
  #|       beginComputePass: () => makePass(),
  #|       copyBufferToBuffer: () => {},
  #|       copyTextureToBuffer: () => {},
  #|       finish: () => ({ _kind: 'cb' }),
  #|     }),
  #|   };
  #|   const canvasCtx = {
  #|     configure: () => {},
  #|     unconfigure: () => {},
  #|     getCurrentTexture: () => ({
  #|       createView: (vd) => { log.viewsCreated += 1; return { _kind: 'canvas-view', vd }; },
  #|     }),
  #|   };
  #|   return { device, canvasCtx, log, cfg };
  #| }

///|
extern "js" fn js_062_set(
  o : @JsRuntime.Any,
  k : String,
  v : @JsRuntime.Any,
) -> Unit =
  #| (o, k, v) => { o[k] = v; }

///|
fn env_log_int(env : @JsRuntime.Any, key : String) -> Int32 {
  @JsRuntime.to_int32(js_get_prop(js_get_prop(env, "log"), key))
}

///|
fn env_cfg(env : @JsRuntime.Any, key : String, value : @JsRuntime.Any) -> Unit {
  js_062_set(js_get_prop(env, "cfg"), key, value)
}

///|
fn new_062_exec(env : @JsRuntime.Any) -> WebGpuExecutor {
  let device : @WebGPU.GPUDevice = @JsRuntime.identity(
    js_get_prop(env, "device"),
  )
  WebGpuExecutor::new(device)
}

///|
test "0.6.2 WebGpuExecutor purges swapchain views at present_frame" {
  let env = make_062_env()
  let exec = new_062_exec(env)
  defer exec.dispose()
  let canvas_ctx : @WebGPU.GPUCanvasContext = @JsRuntime.identity(
    js_get_prop(env, "canvasCtx"),
  )
  exec.register_surface_context(10, canvas_ctx)
  let ctx = @gpu.GpuContext::new(exec)
  let dev = ctx.device()
  // Node 10 presents to a canvas; node 20 falls back to an offscreen texture.
  let onscreen = dev.get_canvas_context(10, width=8U, height=8U)
  let offscreen = dev.get_canvas_context(20, width=8U, height=8U)
  // A regular texture view and a guest region view outlive frames.
  let tex = dev.create_texture(
    width=4U,
    height=4U,
    format=@gpu.TextureFormat::RGBA8Unorm,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  )
  let keep = tex.create_view()
  @gpu.GpuExecutor::create_region_view(
    exec,
    0x7FFF_0000U,
    offscreen.region_handle(),
    None,
  )
  let base = exec.views.length()
  assert_eq(base, 2)
  for frame = 0; frame < 120; frame = frame + 1 {
    let v1 = onscreen.get_current_texture_view()
    let v2 = offscreen.get_current_texture_view(desc={
      format: Some(@gpu.TextureFormat::RGBA8Unorm),
      dimension: None,
      aspect: @gpu.TextureAspect::All,
      base_mip_level: 0U,
      mip_level_count: None,
      base_array_layer: 0U,
      array_layer_count: None,
      label: None,
    })
    assert_eq(exec.views.length(), base + 2)
    ctx.present_frame()
    assert_eq(exec.views.length(), base)
    assert_eq(exec.view_formats.length(), base)
    assert_eq(exec.frame_view_handles.length(), 0)
    v1.release()
    v2.release()
    v2.release()
    assert_eq(exec.views.length(), base)
  }
  assert_true(exec.views.contains(0x7FFF_0000U))
  keep.release()
  assert_eq(exec.views.length(), 1)
  onscreen.unconfigure()
  offscreen.unconfigure()
}

///|
test "0.6.2 SetBindGroup fast path skips the dynamic offsets array" {
  let env = make_062_env()
  let exec = new_062_exec(env)
  defer exec.dispose()
  let ctx = @gpu.GpuContext::new(exec)
  let dev = ctx.device()
  let bgl = dev.create_bind_group_layout([])
  let bg = dev.create_bind_group(bgl, [])
  let enc = dev.create_command_encoder()
  let pass = enc.begin_compute_pass()
  pass.set_bind_group(0U, bg)
  pass.set_bind_group(1U, bg, dynamic_offsets=[256U])
  pass.end()
  ignore(enc.finish())
  let log = js_get_prop(js_get_prop(env, "log"), "setBindGroups")
  assert_eq(js_arr_len(log), 2)
  let first = js_arr_get(log, 0)
  assert_eq(@JsRuntime.to_int32(first.get("idx")), 0)
  assert_eq(@JsRuntime.to_int32(first.get("argc")), 2)
  let second = js_arr_get(log, 1)
  assert_eq(@JsRuntime.to_int32(second.get("argc")), 3)
  assert_eq(@JsRuntime.to_u32(js_arr_get(second.get("offs"), 0)), 256U)
}

///|
test "0.6.2 js_arraybuffer_slice_to_bytes copies a sub-range once" {
  let ab = @JsRuntime.bytes_to_array_buffer(b"\x00\x01\x02\x03\x04\x05\x06\x07")
  assert_eq(js_arraybuffer_slice_to_bytes(ab, 2, 3), b"\x02\x03\x04")
  assert_eq(
    js_arraybuffer_slice_to_bytes(ab, 0, 8),
    b"\x00\x01\x02\x03\x04\x05\x06\x07",
  )
  assert_eq(js_arraybuffer_slice_to_bytes(ab, 5, 0), b"")
  // Out-of-range views raise instead of silently returning garbage.
  let raised = try {
    ignore(js_arraybuffer_slice_to_bytes(ab, 6, 8))
    false
  } catch {
    _ => true
  }
  assert_true(raised)
}

///|
test "0.6.2 browser readback staging buffers never leak" {
  let env = make_062_env()
  let exec = new_062_exec(env)
  defer exec.dispose()
  let ctx = @gpu.GpuContext::new(exec)
  let dev = ctx.device()
  let buf = dev.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_COPY_SRC | @gpu.BUFFER_USAGE_STORAGE,
  )
  let destroyed0 = env_log_int(env, "destroyedBuffers")

  // Success: single-copy slice honours the unaligned lead.
  let ok = buf.read_async(offset=2UL, size=5UL)
  match ok.poll() {
    Ready(b) => assert_eq(b, b"\x03\x04\x05\x06\x07")
    _ => fail("expected an immediately mapped readback")
  }
  assert_eq(env_log_int(env, "destroyedBuffers"), destroyed0 + 1)
  ok.cancel()

  // mapAsync throws: the staging buffer is destroyed, no slot is left.
  env_cfg(env, "mapMode", @JsRuntime.any("throw"))
  let maps_before = exec.maps.length()
  let raised = try {
    ignore(buf.read_async(size=8UL))
    false
  } catch {
    _ => true
  }
  assert_true(raised)
  assert_eq(env_log_int(env, "destroyedBuffers"), destroyed0 + 2)
  assert_eq(exec.maps.length(), maps_before)

  // getMappedRange throws: unmap + destroy, slot reports Failed.
  env_cfg(env, "mapMode", @JsRuntime.any("bad-range"))
  let unmapped0 = env_log_int(env, "unmappedBuffers")
  let bad = buf.read_async(size=8UL)
  match bad.poll() {
    Failed => ()
    _ => fail("expected Failed after getMappedRange error")
  }
  assert_eq(env_log_int(env, "destroyedBuffers"), destroyed0 + 3)
  assert_eq(env_log_int(env, "unmappedBuffers"), unmapped0 + 1)
  bad.cancel()
  // Cancel after failure does not double-destroy.
  assert_eq(env_log_int(env, "destroyedBuffers"), destroyed0 + 3)
}

///|
test "0.6.2 queue_submit reports submit errors and arms work-done lazily" {
  let env = make_062_env()
  let exec = new_062_exec(env)
  defer exec.dispose()
  @gpu.GpuExecutor::queue_submit(exec, [], 1UL)
  @gpu.GpuExecutor::queue_submit(exec, [], 2UL)
  @gpu.GpuExecutor::queue_submit(exec, [], 3UL)
  // No promise per submit.
  assert_eq(env_log_int(env, "workDoneCalls"), 0)
  assert_eq(@gpu.GpuExecutor::completed_serial(exec), 0UL)
  assert_eq(env_log_int(env, "workDoneCalls"), 1)
  // Still pending: polling does not arm a second promise.
  assert_eq(@gpu.GpuExecutor::completed_serial(exec), 0UL)
  assert_eq(env_log_int(env, "workDoneCalls"), 1)

  let env2 = make_062_env()
  let exec2 = new_062_exec(env2)
  defer exec2.dispose()
  env_cfg(env2, "workDone", @JsRuntime.any("sync"))
  env_cfg(env2, "failSubmit", @JsRuntime.any(true))
  @gpu.GpuExecutor::queue_submit(exec2, [], 7UL)
  let errors = @gpu.GpuExecutor::take_uncaptured_errors(exec2)
  assert_eq(errors.length(), 1)
  assert_true(errors[0].message.contains("mock submit failure"))
  // The failed serial still completes, so waiters cannot wedge.
  assert_eq(@gpu.GpuExecutor::completed_serial(exec2), 7UL)
  assert_eq(@gpu.GpuExecutor::completed_serial(exec2), 7UL)
  assert_eq(env_log_int(env2, "workDoneCalls"), 1)
}
