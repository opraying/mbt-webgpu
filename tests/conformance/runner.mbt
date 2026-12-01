///|
/// Shared dual-target (`native + js`) W3C WebGPU conformance & pixel/data
/// verification runner. Zero FFI, zero mocks: runs identically on native
/// `WgpuExecutor` (Metal / Vulkan / D3D12) and browser `WebGpuExecutor`
/// (`WKWebView` / Edge `WebView2` / Chromium).

///|
pub(all) struct ConformanceFailure {
  name : String
  message : String
}

///|
pub(all) struct ConformanceSummary {
  backend : String
  total : Int32
  passed : Int32
  failed : Int32
  failures : Array[ConformanceFailure]
}

///|
pub fn ConformanceSummary::is_ok(self : ConformanceSummary) -> Bool {
  self.failed == 0 && self.passed == self.total && self.total > 0
}

///|
pub fn ConformanceSummary::to_json_string(self : ConformanceSummary) -> String {
  let fail_arr : Array[Json] = []
  for f in self.failures {
    fail_arr.push(
      Json::object({
        "name": Json::string(f.name),
        "message": Json::string(f.message),
      }),
    )
  }
  Json::object({
    "ok": Json::boolean(self.is_ok()),
    "backend": Json::string(self.backend),
    "total": Json::number(self.total.to_double()),
    "passed": Json::number(self.passed.to_double()),
    "failed": Json::number(self.failed.to_double()),
    "failures": Json::array(fail_arr),
  }).stringify()
}

///|
fn check(cond : Bool, msg : String) -> Unit raise @gpu.GpuError {
  if !cond {
    raise @gpu.GpuError::GpuError(msg)
  }
}

///|
fn check_eq_u32(
  actual : UInt32,
  expected : UInt32,
  label : String,
) -> Unit raise @gpu.GpuError {
  if actual != expected {
    raise @gpu.GpuError::GpuError(
      "\{label}: expected \{expected}, got \{actual}",
    )
  }
}

///|
fn check_eq_int(
  actual : Int32,
  expected : Int32,
  label : String,
) -> Unit raise @gpu.GpuError {
  if actual != expected {
    raise @gpu.GpuError::GpuError(
      "\{label}: expected \{expected}, got \{actual}",
    )
  }
}

///|
fn check_pixel_exact(
  rgba : Bytes,
  width : UInt32,
  x : UInt32,
  y : UInt32,
  er : Int32,
  eg : Int32,
  eb : Int32,
  ea : Int32,
  label : String,
) -> Unit raise @gpu.GpuError {
  let idx = ((y * width + x) * 4U).reinterpret_as_int()
  check(
    idx + 4 <= rgba.length(),
    "\{label}: pixel (\{x},\{y}) OOB (len=\{rgba.length()})",
  )
  let r = rgba[idx].to_int()
  let g = rgba[idx + 1].to_int()
  let b = rgba[idx + 2].to_int()
  let a = rgba[idx + 3].to_int()
  if r != er || g != eg || b != eb || a != ea {
    raise @gpu.GpuError::GpuError(
      "\{label}: pixel (\{x},\{y}) expected (\{er},\{eg},\{eb},\{ea}), got (\{r},\{g},\{b},\{a})",
    )
  }
}

///|
fn check_pixel_near(
  rgba : Bytes,
  width : UInt32,
  x : UInt32,
  y : UInt32,
  er : Int32,
  eg : Int32,
  eb : Int32,
  ea : Int32,
  tol : Int32,
  label : String,
) -> Unit raise @gpu.GpuError {
  let idx = ((y * width + x) * 4U).reinterpret_as_int()
  check(
    idx + 4 <= rgba.length(),
    "\{label}: pixel (\{x},\{y}) OOB (len=\{rgba.length()})",
  )
  let r = rgba[idx].to_int()
  let g = rgba[idx + 1].to_int()
  let b = rgba[idx + 2].to_int()
  let a = rgba[idx + 3].to_int()
  let ok = (r - er).abs() <= tol &&
    (g - eg).abs() <= tol &&
    (b - eb).abs() <= tol &&
    (a - ea).abs() <= tol
  if !ok {
    raise @gpu.GpuError::GpuError(
      "\{label}: pixel (\{x},\{y}) expected (\{er},\{eg},\{eb},\{ea})±\{tol}, got (\{r},\{g},\{b},\{a})",
    )
  }
}

///|
fn u32_le(bytes : Bytes, offset : Int32) -> UInt32 {
  bytes[offset].to_uint() |
  (bytes[offset + 1].to_uint() << 8) |
  (bytes[offset + 2].to_uint() << 16) |
  (bytes[offset + 3].to_uint() << 24)
}

///|
fn u64_le(bytes : Bytes, offset : Int32) -> UInt64 {
  let lo = u32_le(bytes, offset).to_uint64()
  let hi = u32_le(bytes, offset + 4).to_uint64()
  lo | (hi << 32)
}

///|
fn encode_u32s(values : ArrayView[UInt32]) -> Bytes {
  Bytes::makei(values.length() * 4, fn(i) {
    let v = values[i / 4]
    ((v >> (i % 4 * 8)) & 0xFFU).to_byte()
  })
}

///|
fn encode_u16s(values : ArrayView[UInt16]) -> Bytes {
  Bytes::makei(values.length() * 2, fn(i) {
    let v = values[i / 2].to_uint()
    ((v >> (i % 2 * 8)) & 0xFFU).to_byte()
  })
}

///|
fn encode_f32s(values : ArrayView[Float]) -> Bytes {
  Bytes::makei(values.length() * 4, fn(i) {
    let v = values[i / 4].reinterpret_as_uint()
    ((v >> (i % 4 * 8)) & 0xFFU).to_byte()
  })
}

///|
fn solid_rgba(
  width : UInt32,
  height : UInt32,
  r : Byte,
  g : Byte,
  b : Byte,
  a : Byte,
) -> Bytes {
  let n = (width * height).reinterpret_as_int()
  Bytes::makei(n * 4, fn(i) {
    match i % 4 {
      0 => r
      1 => g
      2 => b
      _ => a
    }
  })
}

///|
fn check_no_uncaptured(
  device : @gpu.GpuDevice,
  label : String,
) -> Unit raise @gpu.GpuError {
  device.poll()
  let errs = device.take_uncaptured_errors()
  if !errs.is_empty() {
    raise @gpu.GpuError::GpuError(
      "\{label}: unexpected uncaptured GPU error: \{errs[0].message}",
    )
  }
}

///|
fn submit_checked(
  device : @gpu.GpuDevice,
  cmd : @gpu.GpuCommandBuffer,
  label : String,
) -> Unit raise @gpu.GpuError {
  check_no_uncaptured(device, "\{label}_pre_submit")
  ignore(device.submit([cmd]))
  check_no_uncaptured(device, "\{label}_post_submit")
}

///|
/// Probe whether the active GPU adapter supports `BUFFER_USAGE_INDIRECT`
/// (some downlevel software/simulator devices such as Apple iOS Simulator Metal
/// report `DownlevelFlags(INDIRECT_EXECUTION)` unsupported).
async fn supports_indirect_execution(
  device : @gpu.GpuDevice,
) -> Bool raise @gpu.GpuError {
  device.push_error_scope()
  let probe = device.create_buffer(
    size=16UL,
    usage=@gpu.BUFFER_USAGE_INDIRECT | @gpu.BUFFER_USAGE_COPY_DST,
    label="probe-indirect",
  )
  let errs = device.pop_error_scope_async()
  if errs.is_empty() {
    probe.destroy()
    true
  } else {
    let mut is_downlevel = false
    for e in errs {
      if e.message.contains("INDIRECT_EXECUTION") {
        is_downlevel = true
      }
    }
    if is_downlevel {
      false
    } else {
      raise @gpu.GpuError::GpuError(
        "unexpected indirect buffer probe error: \{errs[0].message}",
      )
    }
  }
}

///|
async fn run_one(
  name : String,
  body : async () -> Unit,
  passed : Ref[Int32],
  failures : Array[ConformanceFailure],
) -> Unit noraise {
  try body() catch {
    @gpu.GpuError::GpuError(msg) => failures.push({ name, message: msg, })
    err => failures.push({ name, message: "\{err}", })
  } noraise {
    _ => passed.val = passed.val + 1
  }
}

///|
/// Execute all 16 W3C WebGPU real-GPU conformance suites asynchronously.
pub async fn run_conformance_suite(
  ctx : @gpu.GpuContext,
  canvas_nodes~ : ArrayView[Int32] = [],
  on_resize~ : (Int32, UInt32, UInt32) -> Unit = fn(_, _, _) { () },
) -> ConformanceSummary noraise {
  let device = ctx.device()
  let passed : Ref[Int32] = { val: 0, }
  let failures : Array[ConformanceFailure] = []
  let suites : Array[(String, async () -> Unit)] = [
    (
      "01_device_facts_limits",
      async fn() {
        case_01_device_facts(ctx)
        device.submitted_work_done()
      },
    ),
    (
      "02_buffers_copies_alignment",
      async fn() { case_02_buffers_copies(device) },
    ),
    (
      "03_compute_dynamic_offsets",
      async fn() { case_03_compute_dynamic(device) },
    ),
    (
      "04_compute_auto_layout_reflection",
      async fn() { case_04_compute_auto_layout(device) },
    ),
    (
      "05_compute_indirect_dispatch",
      async fn() { case_05_compute_indirect(device) },
    ),
    (
      "06_render_viewport_scissor_culling",
      async fn() { case_06_render_viewport_scissor_culling(device) },
    ),
    (
      "07_render_vertex_instancing_index_strip",
      async fn() { case_07_render_vertex_instancing(device) },
    ),
    ("08_render_indirect_draws", async fn() { case_08_render_indirect(device) }),
    (
      "09_render_blend_writemask_mrt",
      async fn() { case_09_render_blend_mrt(device) },
    ),
    ("10_depth_stencil_msaa", async fn() { case_10_depth_stencil_msaa(device) }),
    (
      "11_textures_mipmaps_samplers_shadow",
      async fn() { case_11_textures_mipmaps_samplers(device) },
    ),
    (
      "12_textures_2d_array_cube_3d_copies",
      async fn() { case_12_textures_array_cube_3d(device) },
    ),
    (
      "13_compute_storage_texture",
      async fn() { case_13_compute_storage_texture(device) },
    ),
    ("14_render_bundles", async fn() { case_14_render_bundles(device) }),
    (
      "15_occlusion_queries_debug_markers",
      async fn() { case_15_occlusion_queries(device) },
    ),
    (
      "16_error_scopes_compilation_and_canvas_surfaces",
      async fn() { case_16_errors_and_canvas(ctx, canvas_nodes~, on_resize~) },
    ),
    (
      "17_lifecycle_typed_buffers_and_surface_modes",
      async fn() {
        case_17_lifecycle_typed_and_surface(ctx, canvas_nodes~, on_resize~)
      },
    ),
  ]
  for entry in suites {
    let (name, body) = entry
    run_one(name, body, passed, failures)
  }
  {
    backend: ctx.facts().backend,
    total: suites.length(),
    passed: passed.val,
    failed: failures.length(),
    failures,
  }
}

///|
/// Run the full conformance suite synchronously on executors whose `wait_async`
/// settles synchronously (all native `WgpuExecutor` targets).
pub fn run_conformance_blocking(
  ctx : @gpu.GpuContext,
  canvas_nodes~ : ArrayView[Int32] = [],
  on_resize~ : (Int32, UInt32, UInt32) -> Unit = fn(_, _, _) { () },
) -> ConformanceSummary {
  let result : Ref[ConformanceSummary?] = { val: None, }
  @gpu.run_async_task(async fn() noraise {
    result.val = Some(run_conformance_suite(ctx, canvas_nodes~, on_resize~))
  })
  match result.val {
    Some(s) => s
    None =>
      {
        backend: ctx.facts().backend,
        total: 17,
        passed: 0,
        failed: 1,
        failures: [
          {
            name: "runner",
            message: "conformance coroutine did not finish synchronously",
          },
        ],
      }
  }
}

///|
/// Run the full conformance suite asynchronously and invoke `on_done` when all
/// 16 suites complete (for JS / `WKWebView` / `WebView2` Promise hosts).
pub fn run_conformance_callback(
  ctx : @gpu.GpuContext,
  canvas_nodes~ : ArrayView[Int32] = [],
  on_resize~ : (Int32, UInt32, UInt32) -> Unit = fn(_, _, _) { () },
  on_done~ : (ConformanceSummary) -> Unit,
) -> Unit {
  @gpu.run_async_task(async fn() noraise {
    let summary = run_conformance_suite(ctx, canvas_nodes~, on_resize~)
    on_done(summary)
  })
}
