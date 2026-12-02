///|
/// Standalone Android Activity rendering live WebGPU WGSL scenes (512-particle
/// `@compute` simulation + instanced render, 3D SDF raymarcher, neon prism)
/// onto a native Android `SurfaceView` (`ANativeWindow*`) through
/// `opraying/webgpu/WebGPUNative.WgpuRuntime` (Vulkan `:direct` swapchain),
/// with an on-screen live GPU telemetry HUD and interactive scene buttons.

///|
const PARTICLE_COUNT : UInt32 = 512U

///|
const SCENE_COUNT : Int32 = 3

///|
let scene_names : Array[String] = [
  "Compute Particle Vortex", "Raymarched SDF Crystal", "Neon Wave Prism",
]

///|
fn encode_f32s(values : ArrayView[Float]) -> Bytes {
  Bytes::makei(values.length() * 4, fn(i) {
    let v = values[i / 4].reinterpret_as_uint()
    ((v >> (i % 4 * 8)) & 0xFFU).to_byte()
  })
}

///|
fn seed_particles_bytes() -> Bytes {
  let count = PARTICLE_COUNT.reinterpret_as_int()
  let vals : Array[Float] = Array(capacity=count * 4)
  for i = 0; i < count; i = i + 1 {
    let f = i.to_double() / count.to_double()
    let angle = f * 6.283185307179586 * 7.0
    let radius = 0.14 + 0.72 * @math.pow(f, 0.55)
    let px = @math.cos(angle) * radius
    let py = @math.sin(angle) * radius
    let vx = -@math.sin(angle) * (0.28 + 0.35 * (1.0 - radius))
    let vy = @math.cos(angle) * (0.28 + 0.35 * (1.0 - radius))
    vals.push(Float::from_double(px))
    vals.push(Float::from_double(py))
    vals.push(Float::from_double(vx))
    vals.push(Float::from_double(vy))
  }
  encode_f32s(vals[:])
}

///|
fn format_one_decimal(v : Double) -> String {
  let tenths = (v * 10.0 + 0.5).to_int()
  let whole = tenths / 10
  let frac = (tenths % 10).abs()
  "\{whole}.\{frac}"
}

///|
fn compute_wgsl() -> String {
  (
    #|struct Uniforms {
    #|  time: f32,
    #|  dt: f32,
    #|  width: f32,
    #|  height: f32,
    #|  speed: f32,
    #|  scene: f32,
    #|  frame: f32,
    #|  pad: f32,
    #|};
    #|struct Particle {
    #|  pos: vec2f,
    #|  vel: vec2f,
    #|};
    #|@group(0) @binding(0) var<uniform> u: Uniforms;
    #|@group(0) @binding(1) var<storage, read_write> particles: array<Particle>;
    #|
    #|@compute @workgroup_size(64)
    #|fn cs_main(@builtin(global_invocation_id) gid: vec3u) {
    #|  let idx = gid.x;
    #|  let n = arrayLength(&particles);
    #|  if (idx >= n) {
    #|    return;
    #|  }
    #|  var p = particles[idx];
    #|  let step_dt = clamp(u.dt, 0.001, 0.033) * u.speed;
    #|  let t = u.time;
    #|  let center = vec2f(0.24 * cos(t * 0.75), 0.22 * sin(t * 1.1));
    #|  let rel = p.pos - center;
    #|  let r2 = dot(rel, rel) + 0.045;
    #|  let inv_r = inverseSqrt(r2);
    #|  let tangent = vec2f(-rel.y, rel.x) * inv_r;
    #|  let pull = -rel * inv_r * 0.85;
    #|  let ripple = vec2f(
    #|    sin(p.pos.y * 4.5 + t * 2.1 + f32(idx) * 0.03),
    #|    cos(p.pos.x * 4.5 - t * 1.8 + f32(idx) * 0.02)
    #|  ) * 0.32;
    #|  p.vel = p.vel * 0.988 + (tangent * 1.25 + pull + ripple) * step_dt;
    #|  let speed_mag = length(p.vel);
    #|  if (speed_mag > 1.65) {
    #|    p.vel = p.vel * (1.65 / speed_mag);
    #|  }
    #|  p.pos = p.pos + p.vel * step_dt;
    #|  if (length(p.pos) > 1.05) {
    #|    let a = f32(idx) * 2.3999632 + t * 0.5;
    #|    p.pos = vec2f(cos(a), sin(a)) * 0.22;
    #|    p.vel = vec2f(-sin(a), cos(a)) * 0.55;
    #|  }
    #|  particles[idx] = p;
    #|}
  )
}

///|
fn particle_render_wgsl() -> String {
  (
    #|struct Uniforms {
    #|  time: f32,
    #|  dt: f32,
    #|  width: f32,
    #|  height: f32,
    #|  speed: f32,
    #|  scene: f32,
    #|  frame: f32,
    #|  pad: f32,
    #|};
    #|struct Particle {
    #|  pos: vec2f,
    #|  vel: vec2f,
    #|};
    #|@group(0) @binding(0) var<uniform> u: Uniforms;
    #|@group(0) @binding(1) var<storage, read> particles: array<Particle>;
    #|
    #|struct VsOut {
    #|  @builtin(position) pos: vec4f,
    #|  @location(0) local: vec2f,
    #|  @location(1) tint: vec3f,
    #|};
    #|
    #|@vertex
    #|fn vs_particle(
    #|  @builtin(vertex_index) vid: u32,
    #|  @builtin(instance_index) iid: u32,
    #|) -> VsOut {
    #|  let corners = array<vec2f, 6>(
    #|    vec2f(-1.0, -1.0), vec2f(1.0, -1.0), vec2f(-1.0, 1.0),
    #|    vec2f(-1.0, 1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0)
    #|  );
    #|  let c = corners[vid];
    #|  let p = particles[iid];
    #|  let aspect = max(u.width, 1.0) / max(u.height, 1.0);
    #|  let vel_len = length(p.vel);
    #|  let sz = 0.022 + clamp(vel_len * 0.014, 0.0, 0.026);
    #|  let offset = vec2f(c.x * sz / aspect, c.y * sz);
    #|  let phase = f32(iid) * 0.014 + u.time * 0.45 + vel_len * 0.8;
    #|  let tint = 0.58 + 0.42 * cos(6.28318 * (phase + vec3f(0.0, 0.33, 0.67)));
    #|  var out: VsOut;
    #|  out.pos = vec4f(p.pos + offset, 0.0, 1.0);
    #|  out.local = c;
    #|  out.tint = tint;
    #|  return out;
    #|}
    #|
    #|@fragment
    #|fn fs_particle(in: VsOut) -> @location(0) vec4f {
    #|  let d2 = dot(in.local, in.local);
    #|  if (d2 > 1.0) {
    #|    discard;
    #|  }
    #|  let glow = exp(-d2 * 4.2);
    #|  let core = exp(-d2 * 16.0);
    #|  let col = in.tint * (0.75 + 0.9 * glow) + vec3f(1.0, 0.97, 0.92) * core * 0.7;
    #|  return vec4f(col, glow * 0.92);
    #|}
  )
}

///|
fn fullscreen_wgsl() -> String {
  (
    #|struct Uniforms {
    #|  time: f32,
    #|  dt: f32,
    #|  width: f32,
    #|  height: f32,
    #|  speed: f32,
    #|  scene: f32,
    #|  frame: f32,
    #|  pad: f32,
    #|};
    #|@group(0) @binding(0) var<uniform> u: Uniforms;
    #|
    #|struct VsOut {
    #|  @builtin(position) pos: vec4f,
    #|  @location(0) uv: vec2f,
    #|};
    #|
    #|@vertex
    #|fn vs_full(@builtin(vertex_index) vid: u32) -> VsOut {
    #|  let pts = array<vec2f, 3>(
    #|    vec2f(-1.0, -1.0),
    #|    vec2f(3.0, -1.0),
    #|    vec2f(-1.0, 3.0)
    #|  );
    #|  let p = pts[vid];
    #|  var out: VsOut;
    #|  out.pos = vec4f(p, 0.0, 1.0);
    #|  out.uv = p * 0.5 + vec2f(0.5, 0.5);
    #|  return out;
    #|}
    #|
    #|fn rot2(a: f32) -> mat2x2<f32> {
    #|  let c = cos(a);
    #|  let s = sin(a);
    #|  return mat2x2<f32>(vec2f(c, -s), vec2f(s, c));
    #|}
    #|
    #|fn sd_octahedron(p: vec3f, s: f32) -> f32 {
    #|  let q = abs(p);
    #|  return (q.x + q.y + q.z - s) * 0.57735027;
    #|}
    #|
    #|fn sd_torus(p: vec3f, t: vec2f) -> f32 {
    #|  let q = vec2f(length(p.xz) - t.x, p.y);
    #|  return length(q) - t.y;
    #|}
    #|
    #|fn smin(a: f32, b: f32, k: f32) -> f32 {
    #|  let h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    #|  return mix(b, a, h) - k * h * (1.0 - h);
    #|}
    #|
    #|fn map_sdf(p_in: vec3f, t: f32) -> f32 {
    #|  var p = p_in;
    #|  let r1 = rot2(t * 0.7);
    #|  let r2 = rot2(t * 0.45);
    #|  p = vec3f(r1 * p.xz, p.y).xzy;
    #|  p = vec3f(p.x, r2 * p.yz);
    #|  let crystal = sd_octahedron(p, 0.78 + 0.06 * sin(t * 2.2));
    #|  var tp = p_in;
    #|  let r3 = rot2(-t * 0.9);
    #|  tp = vec3f(r3 * tp.xy, tp.z);
    #|  let ring = sd_torus(tp, vec2f(0.92, 0.14));
    #|  return smin(crystal, ring, 0.24);
    #|}
    #|
    #|fn calc_normal(p: vec3f, t: f32) -> vec3f {
    #|  let e = 0.0025;
    #|  let dx = map_sdf(p + vec3f(e, 0.0, 0.0), t) - map_sdf(p - vec3f(e, 0.0, 0.0), t);
    #|  let dy = map_sdf(p + vec3f(0.0, e, 0.0), t) - map_sdf(p - vec3f(0.0, e, 0.0), t);
    #|  let dz = map_sdf(p + vec3f(0.0, 0.0, e), t) - map_sdf(p - vec3f(0.0, 0.0, e), t);
    #|  return normalize(vec3f(dx, dy, dz));
    #|}
    #|
    #|@fragment
    #|fn fs_backdrop(in: VsOut) -> @location(0) vec4f {
    #|  let aspect = max(u.width, 1.0) / max(u.height, 1.0);
    #|  let p = vec2f((in.uv.x - 0.5) * 2.0 * aspect, (in.uv.y - 0.5) * 2.0);
    #|  let t = u.time;
    #|  let r = length(p);
    #|  let angle = atan2(p.y, p.x);
    #|  let swirl = sin(r * 9.0 - t * 2.4 + angle * 3.0) * 0.5 + 0.5;
    #|  let base = mix(vec3f(0.03, 0.05, 0.11), vec3f(0.07, 0.12, 0.24), exp(-r * 1.1));
    #|  let accent = vec3f(0.06, 0.19, 0.34) * swirl * exp(-r * 1.6) * 0.65;
    #|  return vec4f(base + accent, 1.0);
    #|}
    #|
    #|@fragment
    #|fn fs_raymarch(in: VsOut) -> @location(0) vec4f {
    #|  let aspect = max(u.width, 1.0) / max(u.height, 1.0);
    #|  let uv = vec2f((in.uv.x - 0.5) * 2.0 * aspect, (in.uv.y - 0.5) * 2.0);
    #|  let t = u.time;
    #|  let ro = vec3f(0.0, 0.0, 2.85);
    #|  let rd = normalize(vec3f(uv, -1.65));
    #|  var dist = 0.0;
    #|  var hit = false;
    #|  var min_d = 10.0;
    #|  for (var i = 0; i < 64; i = i + 1) {
    #|    let pos = ro + rd * dist;
    #|    let d = map_sdf(pos, t);
    #|    min_d = min(min_d, d);
    #|    if (d < 0.002) {
    #|      hit = true;
    #|      break;
    #|    }
    #|    dist = dist + d;
    #|    if (dist > 7.5) {
    #|      break;
    #|    }
    #|  }
    #|  let bg_grad = mix(vec3f(0.04, 0.05, 0.12), vec3f(0.11, 0.08, 0.24), in.uv.y);
    #|  let aura = vec3f(0.22, 0.65, 1.0) * exp(-min_d * 6.5) * 0.55;
    #|  var col = bg_grad + aura;
    #|  if (hit) {
    #|    let p = ro + rd * dist;
    #|    let n = calc_normal(p, t);
    #|    let l1 = normalize(vec3f(1.2, 1.5, 1.8));
    #|    let l2 = normalize(vec3f(-1.5, -0.8, 1.0));
    #|    let diff1 = max(dot(n, l1), 0.0);
    #|    let diff2 = max(dot(n, l2), 0.0);
    #|    let h1 = normalize(l1 - rd);
    #|    let spec = pow(max(dot(n, h1), 0.0), 40.0);
    #|    let fresnel = pow(1.0 - max(dot(n, -rd), 0.0), 3.0);
    #|    let irid = 0.55 + 0.45 * cos(6.28318 * (fresnel * 1.1 + t * 0.2 + vec3f(0.0, 0.33, 0.67)));
    #|    col = irid * (0.22 + 0.85 * diff1)
    #|      + vec3f(0.95, 0.35, 0.72) * diff2 * 0.35
    #|      + vec3f(1.0, 0.98, 0.95) * spec * 0.9
    #|      + vec3f(0.3, 0.85, 1.0) * fresnel * 0.7;
    #|  }
    #|  col = pow(clamp(col, vec3f(0.0), vec3f(1.0)), vec3f(0.92));
    #|  return vec4f(col, 1.0);
    #|}
    #|
    #|@fragment
    #|fn fs_prism(in: VsOut) -> @location(0) vec4f {
    #|  let aspect = max(u.width, 1.0) / max(u.height, 1.0);
    #|  let p = vec2f((in.uv.x - 0.5) * 2.0 * aspect, (in.uv.y - 0.5) * 2.0);
    #|  let t = u.time;
    #|  let horizon = 0.12 * sin(t * 0.7);
    #|  var col = mix(vec3f(0.05, 0.03, 0.14), vec3f(0.18, 0.06, 0.28), clamp(in.uv.y, 0.0, 1.0));
    #|  if (p.y < horizon) {
    #|    let z = 0.55 / max(horizon - p.y, 0.03);
    #|    let gx = p.x * z;
    #|    let gz = z + t * 2.2;
    #|    let line_x = abs(fract(gx * 0.8) - 0.5);
    #|    let line_z = abs(fract(gz * 0.6) - 0.5);
    #|    let grid = smoothstep(0.06, 0.01, min(line_x, line_z));
    #|    let fade = exp(-(horizon - p.y) * 1.4);
    #|    col = mix(vec3f(0.03, 0.04, 0.11), vec3f(0.12, 0.92, 0.98), grid * (0.45 + 0.55 * fade));
    #|    col = col + vec3f(0.98, 0.22, 0.68) * smoothstep(0.18, 0.0, horizon - p.y) * 0.5;
    #|  } else {
    #|    let sun_p = p - vec2f(0.0, horizon + 0.34);
    #|    let d = length(sun_p);
    #|    let sun = smoothstep(0.38, 0.35, d);
    #|    let stripes = smoothstep(-0.2, 0.2, sin(sun_p.y * 42.0 - t * 3.0));
    #|    let sun_col = mix(vec3f(1.0, 0.25, 0.55), vec3f(1.0, 0.85, 0.22), clamp(sun_p.y * 2.2 + 0.5, 0.0, 1.0));
    #|    col = col + sun_col * sun * (0.75 + 0.25 * stripes) + vec3f(0.95, 0.3, 0.7) * exp(-d * 3.2) * 0.45;
    #|  }
    #|  let wave = abs(p.y - 0.24 * sin(p.x * 3.2 + t * 2.4) * cos(p.x * 1.5 - t * 1.1));
    #|  let beam = exp(-wave * 24.0);
    #|  let prism = 0.55 + 0.45 * cos(6.28318 * (p.x * 0.35 + t * 0.25 + vec3f(0.0, 0.33, 0.67)));
    #|  col = col + prism * beam * 0.95;
    #|  return vec4f(clamp(col, vec3f(0.0), vec3f(1.0)), 1.0);
    #|}
  )
}

///|
/// Slot 0 = node_id 1 (primary SurfaceView); slots 1..4 = node_id 2..5 (4x TextureView grid).
priv struct AndroidWindowHost {
  window_ptrs : Array[UInt64]
  widths_px : Array[UInt32]
  heights_px : Array[UInt32]
}

///|
impl @gpu.GpuSurfaceHost for AndroidWindowHost with fn gpu_surface_source(
  self,
  id,
) {
  let idx = id - 1
  if idx >= 0 && idx < self.window_ptrs.length() && self.window_ptrs[idx] != 0UL {
    Some(@gpu.GpuSurfaceSource::AndroidNativeWindow(self.window_ptrs[idx]))
  } else {
    None
  }
}

///|
impl @gpu.GpuSurfaceHost for AndroidWindowHost with fn gpu_surface_size(
  self,
  id,
) {
  let idx = id - 1
  if idx >= 0 && idx < self.widths_px.length() {
    (
      self.widths_px[idx].reinterpret_as_int(),
      self.heights_px[idx].reinterpret_as_int(),
    )
  } else {
    (0, 0)
  }
}

///|
impl @gpu.GpuSurfaceHost for AndroidWindowHost with fn present_readback(
  _self,
  _id,
  _width,
  _height,
  _rgba,
) {
  ()
}

///|
priv struct AndroidRenderer {
  host : AndroidWindowHost
  runtime : @native.WgpuRuntime
  ctx : @gpu.GpuContext
  device : @gpu.GpuDevice
  canvases : Array[@gpu.GpuCanvasContext?]
  format : @gpu.TextureFormat
  uniform_bufs : Array[@gpu.GpuBuffer]
  uniform_writers : Array[@gpu.ByteWriter]
  particle_buf : @gpu.GpuBuffer
  compute_pipeline : @gpu.GpuComputePipeline
  compute_bg : @gpu.GpuBindGroup
  backdrop_pipeline : @gpu.GpuRenderPipeline
  raymarch_pipeline : @gpu.GpuRenderPipeline
  prism_pipeline : @gpu.GpuRenderPipeline
  full_bgs : Array[@gpu.GpuBindGroup]
  particle_pipeline : @gpu.GpuRenderPipeline
  particle_bgs : Array[@gpu.GpuBindGroup]
  tile_paused : Array[Bool]
  tile_drawn : Array[Bool]
  mut multi_view : Bool
  mut active_views : Int32
  mut scene : Int32
  mut animating : Bool
  mut sim_time : Double
  mut last_sec : Double
  mut fps_stamp : Double
  mut fps_frames : Int32
  mut fps : Double
  mut frame_ms : Double
  mut cpu_us : Double
  mut total_frames : Int32
  mut compute_dispatches : Int32
  mut error_count : Int32
  mut last_error : String
  mut destroyed : Bool
}

///|
fn AndroidRenderer::new(
  host : AndroidWindowHost,
) -> Result[AndroidRenderer, String] {
  let runtime = @native.WgpuRuntime::new(host, backend="vulkan") catch {
    err => return Err("WgpuRuntime::new failed: \{err}")
  }
  let ctx = runtime.context()
  let device = ctx.device()
  let format = device.preferred_surface_format(1)
  let canvas0 = device.get_canvas_context(
    1,
    width=host.widths_px[0],
    height=host.heights_px[0],
    format~,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  ) catch {
    @gpu.GpuError(msg) => {
      runtime.destroy()
      return Err("get_canvas_context failed: \{msg}")
    }
  }
  canvas0.set_preserve_drawing_buffer(false)
  canvas0.set_present_mode(@gpu.PresentMode::Mailbox)
  canvas0.configure(
    width=host.widths_px[0],
    height=host.heights_px[0],
    format~,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  ) catch {
    @gpu.GpuError(msg) => {
      runtime.destroy()
      return Err("canvas configure failed: \{msg}")
    }
  }
  let canvases : Array[@gpu.GpuCanvasContext?] = [
    Some(canvas0),
    None,
    None,
    None,
    None,
  ]
  try {
    let uniform_bufs : Array[@gpu.GpuBuffer] = []
    let uniform_writers : Array[@gpu.ByteWriter] = []
    for i = 0; i < 4; i = i + 1 {
      let ub = device.create_buffer(
        size=32UL,
        usage=@gpu.BUFFER_USAGE_UNIFORM | @gpu.BUFFER_USAGE_COPY_DST,
        label="android-uniforms-\{i}",
      )
      uniform_bufs.push(ub)
      uniform_writers.push(@gpu.ByteWriter::new(capacity=32))
    }
    let uniform_buf = uniform_bufs[0]
    let seed = seed_particles_bytes()
    let particle_buf = device.create_buffer_init(
      seed[:],
      usage=@gpu.BUFFER_USAGE_STORAGE | @gpu.BUFFER_USAGE_COPY_DST,
      label="android-particles",
    )
    let cs_shader = device.create_shader_module(
      compute_wgsl(),
      label="android-cs",
    )
    let cs_bgl = device.create_bind_group_layout([
      {
        binding: 0U,
        visibility: @gpu.SHADER_STAGE_COMPUTE,
        layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Uniform),
        has_dynamic_offset: false,
        min_binding_size: None,
      },
      {
        binding: 1U,
        visibility: @gpu.SHADER_STAGE_COMPUTE,
        layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Storage),
        has_dynamic_offset: false,
        min_binding_size: None,
      },
    ])
    let cs_pl = device.create_pipeline_layout([cs_bgl])
    let compute_pipeline = device.create_compute_pipeline(
      layout=cs_pl,
      cs_shader,
      entry_point="cs_main",
    )
    let compute_bg = device.create_bind_group(cs_bgl, [
      { binding: 0U, resource: uniform_buf.as_binding(), },
      { binding: 1U, resource: particle_buf.as_binding(), },
    ])

    let full_shader = device.create_shader_module(
      fullscreen_wgsl(),
      label="android-full",
    )
    let full_bgl = device.create_bind_group_layout([
      {
        binding: 0U,
        visibility: @gpu.SHADER_STAGE_VERTEX | @gpu.SHADER_STAGE_FRAGMENT,
        layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Uniform),
        has_dynamic_offset: false,
        min_binding_size: None,
      },
    ])
    let full_pl = device.create_pipeline_layout([full_bgl])
    let full_bgs : Array[@gpu.GpuBindGroup] = []
    for i = 0; i < 4; i = i + 1 {
      full_bgs.push(
        device.create_bind_group(full_bgl, [
          { binding: 0U, resource: uniform_bufs[i].as_binding(), },
        ]),
      )
    }
    let opaque_target : @gpu.ColorTargetState = {
      format,
      blend: None,
      write_mask: @gpu.COLOR_WRITE_ALL,
    }
    let backdrop_pipeline = device.create_render_pipeline(
      layout=full_pl,
      full_shader,
      vertex_entry_point="vs_full",
      fragment_module=full_shader,
      fragment_entry_point="fs_backdrop",
      targets=[Some(opaque_target)],
    )
    let raymarch_pipeline = device.create_render_pipeline(
      layout=full_pl,
      full_shader,
      vertex_entry_point="vs_full",
      fragment_module=full_shader,
      fragment_entry_point="fs_raymarch",
      targets=[Some(opaque_target)],
    )
    let prism_pipeline = device.create_render_pipeline(
      layout=full_pl,
      full_shader,
      vertex_entry_point="vs_full",
      fragment_module=full_shader,
      fragment_entry_point="fs_prism",
      targets=[Some(opaque_target)],
    )

    let part_shader = device.create_shader_module(
      particle_render_wgsl(),
      label="android-part",
    )
    let part_bgl = device.create_bind_group_layout([
      {
        binding: 0U,
        visibility: @gpu.SHADER_STAGE_VERTEX | @gpu.SHADER_STAGE_FRAGMENT,
        layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Uniform),
        has_dynamic_offset: false,
        min_binding_size: None,
      },
      {
        binding: 1U,
        visibility: @gpu.SHADER_STAGE_VERTEX,
        layout: @gpu.BindingLayout::Buffer(
          @gpu.BufferBindingType::ReadOnlyStorage,
        ),
        has_dynamic_offset: false,
        min_binding_size: None,
      },
    ])
    let part_pl = device.create_pipeline_layout([part_bgl])
    let particle_bgs : Array[@gpu.GpuBindGroup] = []
    for i = 0; i < 4; i = i + 1 {
      particle_bgs.push(
        device.create_bind_group(part_bgl, [
          { binding: 0U, resource: uniform_bufs[i].as_binding(), },
          { binding: 1U, resource: particle_buf.as_binding(), },
        ]),
      )
    }
    let additive_target : @gpu.ColorTargetState = {
      format,
      blend: Some({
        color: {
          src_factor: @gpu.BlendFactor::SrcAlpha,
          dst_factor: @gpu.BlendFactor::One,
          operation: @gpu.BlendOperation::Add,
        },
        alpha: {
          src_factor: @gpu.BlendFactor::One,
          dst_factor: @gpu.BlendFactor::OneMinusSrcAlpha,
          operation: @gpu.BlendOperation::Add,
        },
      }),
      write_mask: @gpu.COLOR_WRITE_ALL,
    }
    let particle_pipeline = device.create_render_pipeline(
      layout=part_pl,
      part_shader,
      vertex_entry_point="vs_particle",
      fragment_module=part_shader,
      fragment_entry_point="fs_particle",
      targets=[Some(additive_target)],
    )
    Ok({
      host,
      runtime,
      ctx,
      device,
      canvases,
      format,
      uniform_bufs,
      uniform_writers,
      particle_buf,
      compute_pipeline,
      compute_bg,
      backdrop_pipeline,
      raymarch_pipeline,
      prism_pipeline,
      full_bgs,
      particle_pipeline,
      particle_bgs,
      tile_paused: [false, false, false, false],
      tile_drawn: [false, false, false, false],
      multi_view: false,
      active_views: 1,
      scene: 0,
      animating: true,
      sim_time: 0.0,
      last_sec: -1.0,
      fps_stamp: -1.0,
      fps_frames: 0,
      fps: 0.0,
      frame_ms: 16.6,
      cpu_us: 0.0,
      total_frames: 0,
      compute_dispatches: 0,
      error_count: 0,
      last_error: "none",
      destroyed: false,
    })
  } catch {
    @gpu.GpuError(msg) => {
      runtime.destroy()
      Err("pipeline init failed: \{msg}")
    }
  }
}

///|
fn AndroidRenderer::swapchain_path(self : AndroidRenderer) -> String {
  let paths = self.runtime.region_paths()
  if paths.length() == 0 {
    return "pending"
  }
  let p = paths[0]
  if p.contains(":direct") {
    if p.contains("-occluded") {
      "direct-occluded"
    } else {
      "direct"
    }
  } else if p.contains(":copy") {
    "copy"
  } else if p.contains(":readback") {
    "readback"
  } else {
    p
  }
}

///|
fn AndroidRenderer::adapter_label(self : AndroidRenderer) -> String {
  let info = self.device.adapter_info()
  if info.description.length() > 0 {
    if info.architecture.length() > 0 {
      "\{info.description} (\{info.architecture})"
    } else {
      info.description
    }
  } else if info.device.length() > 0 && info.device != "0" {
    info.device
  } else {
    "Android GPU"
  }
}

///|
fn AndroidRenderer::ensure_slot_canvas(
  self : AndroidRenderer,
  slot_idx : Int32,
  w_px : UInt32,
  h_px : UInt32,
) -> @gpu.GpuCanvasContext? {
  if w_px == 0U || h_px == 0U || self.host.window_ptrs[slot_idx] == 0UL {
    return None
  }
  let node_id = slot_idx + 1
  let resized = w_px != self.host.widths_px[slot_idx] ||
    h_px != self.host.heights_px[slot_idx]
  self.host.widths_px[slot_idx] = w_px
  self.host.heights_px[slot_idx] = h_px
  match self.canvases[slot_idx] {
    Some(c) => {
      if resized {
        c.configure(
          width=w_px,
          height=h_px,
          format=self.format,
          usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
        ) catch {
          @gpu.GpuError(msg) => {
            self.error_count += 1
            self.last_error = msg
            return None
          }
        }
      }
      Some(c)
    }
    None => {
      let fmt = self.device.preferred_surface_format(node_id)
      let c = self.device.get_canvas_context(
        node_id,
        width=w_px,
        height=h_px,
        format=fmt,
        usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
      ) catch {
        @gpu.GpuError(msg) => {
          self.error_count += 1
          self.last_error = msg
          return None
        }
      }
      c.set_preserve_drawing_buffer(false)
      c.set_present_mode(@gpu.PresentMode::Mailbox)
      c.configure(
        width=w_px,
        height=h_px,
        format=fmt,
        usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
      ) catch {
        @gpu.GpuError(msg) => {
          self.error_count += 1
          self.last_error = msg
          return None
        }
      }
      self.canvases[slot_idx] = Some(c)
      Some(c)
    }
  }
}

///|
fn AndroidRenderer::unconfigure_slot(
  self : AndroidRenderer,
  slot_idx : Int32,
) -> Unit {
  if self.canvases[slot_idx] is Some(c) {
    c.unconfigure()
    self.canvases[slot_idx] = None
  }
}

///|
fn AndroidRenderer::render_frame(
  self : AndroidRenderer,
  now_sec : Double,
  slot_widths : Array[UInt32],
  slot_heights : Array[UInt32],
) -> Unit {
  if self.destroyed {
    return
  }
  let mut dt = 1.0 / 60.0
  if self.last_sec >= 0.0 {
    let delta = now_sec - self.last_sec
    if delta > 0.0001 && delta < 0.5 {
      dt = delta
    }
  }
  self.last_sec = now_sec
  if self.animating {
    self.sim_time += dt
  }
  self.frame_ms = self.frame_ms * 0.85 + dt * 1000.0 * 0.15
  if self.fps_stamp < 0.0 {
    self.fps_stamp = now_sec
  }
  self.fps_frames += 1
  let span = now_sec - self.fps_stamp
  if span >= 0.25 {
    self.fps = self.fps_frames.to_double() / span
    self.fps_frames = 0
    self.fps_stamp = now_sec
  }

  let cpu_t0 = @JavaLang.System::nano_time()
  try {
    let draw_targets : Array[
      (Int32, Int32, @gpu.GpuCanvasContext, UInt32, UInt32),
    ] = []
    if !self.multi_view {
      match self.ensure_slot_canvas(0, slot_widths[0], slot_heights[0]) {
        Some(c) =>
          draw_targets.push((0, self.scene, c, slot_widths[0], slot_heights[0]))
        None => ()
      }
    } else {
      let multi_scenes : Array[Int32] = [0, 1, 2, 1]
      for k = 0; k < 4; k = k + 1 {
        let slot_idx = k + 1
        match
          self.ensure_slot_canvas(
            slot_idx,
            slot_widths[slot_idx],
            slot_heights[slot_idx],
          ) {
          Some(c) =>
            if !self.tile_paused[k] || !self.tile_drawn[k] {
              draw_targets.push(
                (
                  k,
                  multi_scenes[k],
                  c,
                  slot_widths[slot_idx],
                  slot_heights[slot_idx],
                ),
              )
              self.tile_drawn[k] = true
            }
          None => ()
        }
      }
    }
    self.active_views = draw_targets.length()
    if draw_targets.is_empty() {
      return
    }
    let mut need_compute = false
    for item in draw_targets {
      let (u_idx, sc, _, tw, th) = item
      if sc == 0 {
        need_compute = true
      }
      let time_i = if u_idx == 3 {
        -self.sim_time * 1.15
      } else {
        self.sim_time
      }
      let bw = self.uniform_writers[u_idx]
      bw.clear()
      bw.put_f32_double(time_i)
      bw.put_f32_double(if self.animating { dt } else { 0.0 })
      bw.put_f32_double(tw.to_double())
      bw.put_f32_double(th.to_double())
      bw.put_f32_double(1.0)
      bw.put_f32_double(sc.to_double())
      bw.put_f32_double(self.total_frames.to_double())
      bw.put_f32_double(u_idx.to_double())
      self.uniform_bufs[u_idx].write(bw.bytes_view())
    }
    let enc = self.device.create_command_encoder()
    if need_compute {
      let cpass = enc.begin_compute_pass()
      cpass.set_pipeline(self.compute_pipeline)
      cpass.set_bind_group(0U, self.compute_bg)
      cpass.dispatch_workgroups((PARTICLE_COUNT + 63U) / 64U)
      cpass.end()
      self.compute_dispatches += 1
    }
    let views : Array[@gpu.GpuTextureView] = []
    defer (for v in views {
      v.release()
    })
    for item in draw_targets {
      let (u_idx, sc, canvas, _, _) = item
      let view = canvas.get_current_texture_view()
      views.push(view)
      let rpass = enc.begin_render_pass([
        Some(
          @gpu.color_attachment(view, clear={
            r: 0.03,
            g: 0.04,
            b: 0.09,
            a: 1.0,
          }),
        ),
      ])
      if sc == 0 {
        rpass.set_pipeline(self.backdrop_pipeline)
        rpass.set_bind_group(0U, self.full_bgs[u_idx])
        rpass.draw(3U)
        rpass.set_pipeline(self.particle_pipeline)
        rpass.set_bind_group(0U, self.particle_bgs[u_idx])
        rpass.draw(6U, instance_count=PARTICLE_COUNT)
      } else if sc == 1 {
        rpass.set_pipeline(self.raymarch_pipeline)
        rpass.set_bind_group(0U, self.full_bgs[u_idx])
        rpass.draw(3U)
      } else {
        rpass.set_pipeline(self.prism_pipeline)
        rpass.set_bind_group(0U, self.full_bgs[u_idx])
        rpass.draw(3U)
      }
      rpass.end()
    }
    ignore(self.device.submit([enc.finish()]))
    self.runtime.end_frame()
    self.total_frames += 1
    let cpu_dt_us = (@JavaLang.System::nano_time() - cpu_t0).to_double() /
      1000.0
    if self.total_frames <= 1 {
      self.cpu_us = cpu_dt_us
    } else {
      self.cpu_us = self.cpu_us * 0.85 + cpu_dt_us * 0.15
    }
    if self.total_frames == 1 || self.total_frames % 60 == 0 {
      let backend = self.ctx.facts().backend
      let path = self.swapchain_path()
      let adapter = self.adapter_label()
      let fps_s = format_one_decimal(self.fps)
      let ms_s = format_one_decimal(self.frame_ms)
      let cpu_s = self.cpu_us.to_int().to_string()
      let (rep_w, rep_h) = if self.multi_view {
        (self.host.widths_px[1], self.host.heights_px[1])
      } else {
        (self.host.widths_px[0], self.host.heights_px[0])
      }
      ignore(
        @AndroidUtil.Log::i(
          Some("MbtWebGpu"),
          "frame=\{self.total_frames} backend=\{backend} swapchain=:\{path} views=\{self.active_views} fps=\{fps_s} ms=\{ms_s} cpu_us=\{cpu_s} size=\{rep_w}x\{rep_h} scene=\{self.scene + 1} adapter=\{adapter} errors=\{self.error_count}",
        ),
      )
    }
  } catch {
    @gpu.GpuError(msg) => {
      self.error_count += 1
      self.last_error = msg
    }
  }
  for e in self.ctx.take_uncaptured_errors() {
    self.error_count += 1
    self.last_error = e.message
  }
}

///|
fn AndroidRenderer::hud_summary(self : AndroidRenderer) -> String {
  let backend = self.ctx.facts().backend
  let path = self.swapchain_path()
  let adapter = self.adapter_label()
  let (w, h) = if self.multi_view {
    (self.host.widths_px[1], self.host.heights_px[1])
  } else {
    (self.host.widths_px[0], self.host.heights_px[0])
  }
  let fps_s = format_one_decimal(self.fps)
  let ms_s = format_one_decimal(self.frame_ms)
  let cpu_s = self.cpu_us.to_int().to_string()
  let state_s = if self.animating { "RUNNING" } else { "PAUSED" }
  let mode_s = if self.multi_view {
    "Android TextureView x4"
  } else {
    "Android NDK SurfaceView"
  }
  let scene_s = if self.multi_view {
    "2x2 Multi-GPU (\{self.active_views} live)"
  } else if self.scene >= 0 && self.scene < scene_names.length() {
    scene_names[self.scene]
  } else {
    "Scene"
  }
  let pipe_s = if self.multi_view || self.scene == 0 {
    "@compute(512) + @vertex/@fragment"
  } else {
    "@vertex/@fragment fullscreen WGSL"
  }
  let health = if self.error_count == 0 {
    "OK (0 GPU errors)"
  } else {
    "ERR(\{self.error_count}): \{self.last_error}"
  }
  "Platform:  \{mode_s}\n" +
  "Backend:   \{backend}  |  Swapchain: :\{path} (\{self.active_views}x)\n" +
  "Adapter:   \{adapter}\n" +
  "Surface:   \{w}x\{h} px  (\{self.format.name()})\n" +
  "Scene:     [\{self.scene + 1}/\{SCENE_COUNT}] \{scene_s}\n" +
  "Pipeline:  \{pipe_s}\n" +
  "Perf:      \{fps_s} FPS (\{ms_s}ms) | cpu=\{cpu_s}us | \{state_s}\n" +
  "Counters:  frames=\{self.total_frames}  compute=\{self.compute_dispatches}\n" +
  "Health:    \{health}"
}

///|
fn AndroidRenderer::destroy(self : AndroidRenderer) -> Unit {
  if self.destroyed {
    return
  }
  self.destroyed = true
  for i = 0; i < self.canvases.length(); i = i + 1 {
    if self.canvases[i] is Some(c) {
      c.unconfigure()
      self.canvases[i] = None
    }
  }
  for ub in self.uniform_bufs {
    ub.destroy()
  }
  self.particle_buf.destroy()
  self.runtime.destroy()
}

///|
let active_flag : @ref.Ref[Bool] = @ref.Ref(false)

///|
let tick_count : @ref.Ref[Int32] = @ref.Ref(0)

///|
let host_state : AndroidWindowHost = {
  window_ptrs: [0UL, 0UL, 0UL, 0UL, 0UL],
  widths_px: [1U, 1U, 1U, 1U, 1U],
  heights_px: [1U, 1U, 1U, 1U, 1U],
}

///|
let renderer_ref : @ref.Ref[AndroidRenderer?] = @ref.Ref(None)

///|
let init_err_ref : @ref.Ref[String?] = @ref.Ref(None)

///|
let surface_view_ref : @ref.Ref[@AndroidView.SurfaceView?] = @ref.Ref(None)

///|
let grid_box_ref : @ref.Ref[@AndroidWidget.LinearLayout?] = @ref.Ref(None)

///|
let texture_views_ref : @ref.Ref[Array[@AndroidView.TextureView]] = @ref.Ref([])

///|
let tv_surfaces_ref : @ref.Ref[Array[@AndroidView.Surface?]] = @ref.Ref([
  None,
  None,
  None,
  None,
])

///|
let hud_view_ref : @ref.Ref[@AndroidWidget.TextView?] = @ref.Ref(None)

///|
let choreo_ref : @ref.Ref[@AndroidView.Choreographer?] = @ref.Ref(None)

///|
let frame_cb_ref : @ref.Ref[@AndroidView.Choreographer_FrameCallback?] = @ref.Ref(
  None,
)

///|
let subs_ref : @ref.Ref[Array[@JniRuntime.Subscription]] = @ref.Ref([])

///|
fn schedule_next_vsync() -> Unit {
  if !active_flag.val {
    return
  }
  match (choreo_ref.val, frame_cb_ref.val) {
    (Some(choreo), Some(cb)) => {
      choreo.remove_frame_callback(cb)
      choreo.post_frame_callback(cb)
    }
    _ => ()
  }
}

///|
fn stop_vsync() -> Unit {
  active_flag.val = false
  match (choreo_ref.val, frame_cb_ref.val) {
    (Some(choreo), Some(cb)) => choreo.remove_frame_callback(cb)
    _ => ()
  }
}

///|
fn update_hud() -> Unit {
  match hud_view_ref.val {
    Some(tv) =>
      match renderer_ref.val {
        Some(r) => tv.set_text(r.hud_summary())
        None =>
          match init_err_ref.val {
            Some(err) => tv.set_text("WebGPU init error:\n\{err}")
            None => tv.set_text("Waiting for Android SurfaceView / Vulkan...")
          }
      }
    None => ()
  }
}

///|
fn release_slot_window(slot_idx : Int32) -> Unit {
  if renderer_ref.val is Some(r) {
    r.unconfigure_slot(slot_idx)
  }
  if host_state.window_ptrs[slot_idx] != 0UL {
    @JniRuntime.native_window_release(host_state.window_ptrs[slot_idx])
    host_state.window_ptrs[slot_idx] = 0UL
  }
  if slot_idx >= 1 && slot_idx <= 4 {
    let k = slot_idx - 1
    if tv_surfaces_ref.val[k] is Some(surf) {
      surf.release()
      tv_surfaces_ref.val[k] = None
    }
  }
}

///|
fn teardown_gpu() -> Unit {
  match renderer_ref.val {
    Some(r) => {
      r.destroy()
      renderer_ref.val = None
    }
    None => ()
  }
  for i = 0; i < host_state.window_ptrs.length(); i = i + 1 {
    if host_state.window_ptrs[i] != 0UL {
      @JniRuntime.native_window_release(host_state.window_ptrs[i])
      host_state.window_ptrs[i] = 0UL
    }
  }
  for k = 0; k < tv_surfaces_ref.val.length(); k = k + 1 {
    if tv_surfaces_ref.val[k] is Some(surf) {
      surf.release()
      tv_surfaces_ref.val[k] = None
    }
  }
}

///|
fn step_frame(frame_time_nanos : Int64) -> Unit {
  if !active_flag.val {
    return
  }
  tick_count.val += 1
  let slot_w : Array[UInt32] = [0U, 0U, 0U, 0U, 0U]
  let slot_h : Array[UInt32] = [0U, 0U, 0U, 0U, 0U]
  let is_multi = match renderer_ref.val {
    Some(r) => r.multi_view
    None => false
  }
  if !is_multi {
    match surface_view_ref.val {
      Some(sv) => {
        let w = sv.width()
        let h = sv.height()
        let valid_surface = match sv.holder() {
          Some(holder) =>
            match holder.surface() {
              Some(surf) if surf.is_valid() => Some(surf)
              _ => None
            }
          None => None
        }
        match valid_surface {
          Some(surf) if w > 0 && h > 0 => {
            let wu = w.reinterpret_as_uint()
            let hu = h.reinterpret_as_uint()
            slot_w[0] = wu
            slot_h[0] = hu
            if host_state.window_ptrs[0] == 0UL && init_err_ref.val is None {
              let ptr = @JniRuntime.native_window_from_surface(
                surf.as_jobject(),
              ) catch {
                e => {
                  init_err_ref.val = Some(
                    "ANativeWindow failed: \{e.message()}",
                  )
                  update_hud()
                  0UL
                }
              }
              if ptr != 0UL {
                host_state.window_ptrs[0] = ptr
                host_state.widths_px[0] = wu
                host_state.heights_px[0] = hu
                if renderer_ref.val is None {
                  match AndroidRenderer::new(host_state) {
                    Ok(r) => {
                      renderer_ref.val = Some(r)
                      update_hud()
                    }
                    Err(msg) => {
                      init_err_ref.val = Some(msg)
                      @JniRuntime.native_window_release(ptr)
                      host_state.window_ptrs[0] = 0UL
                      update_hud()
                    }
                  }
                }
              }
            }
          }
          _ => ()
        }
      }
      None => ()
    }
  } else {
    let tvs = texture_views_ref.val
    for k = 0; k < tvs.length() && k < 4; k = k + 1 {
      let tv = tvs[k]
      let w = tv.width()
      let h = tv.height()
      let slot_idx = k + 1
      if tv.is_available() && w > 0 && h > 0 {
        let wu = w.reinterpret_as_uint()
        let hu = h.reinterpret_as_uint()
        slot_w[slot_idx] = wu
        slot_h[slot_idx] = hu
        if host_state.window_ptrs[slot_idx] == 0UL {
          match tv.surface_texture() {
            Some(st) => {
              let surf = @AndroidView.Surface::new(st)
              let ptr = @JniRuntime.native_window_from_surface(
                surf.as_jobject(),
              ) catch {
                e => {
                  surf.release()
                  if renderer_ref.val is Some(r) {
                    r.error_count += 1
                    r.last_error = "TextureView[\{k}] ANativeWindow: \{e.message()}"
                  }
                  0UL
                }
              }
              if ptr != 0UL {
                tv_surfaces_ref.val[k] = Some(surf)
                host_state.window_ptrs[slot_idx] = ptr
                host_state.widths_px[slot_idx] = wu
                host_state.heights_px[slot_idx] = hu
              }
            }
            None => ()
          }
        }
      }
    }
  }
  match renderer_ref.val {
    Some(r) => {
      let now_sec = frame_time_nanos.to_double() / 1_000_000_000.0
      r.render_frame(now_sec, slot_w, slot_h)
      if tick_count.val <= 3 || tick_count.val % 30 == 0 {
        update_hud()
      }
    }
    None => ()
  }
}

///|
fn on_create(activity : @AndroidApp.Activity) -> Unit {
  activity.set_title("mbt-webgpu · Android Live GPU")
  teardown_gpu()
  init_err_ref.val = None
  tick_count.val = 0

  let root = @AndroidWidget.LinearLayout::new(activity)
  root.set_orientation(1)
  root.as_view().set_background_color(0xFF080C18U.reinterpret_as_int())

  let hud_box = @AndroidWidget.LinearLayout::new(activity)
  hud_box.set_orientation(1)
  hud_box.as_view().set_background_color(0xFF0E1529U.reinterpret_as_int())
  hud_box.as_view().set_padding(32, 36, 32, 20)

  let title = @AndroidWidget.TextView::new(activity)
  title.set_text("mbt-webgpu · Android Live GPU")
  title.set_text_color(0xFFFFFFFFU.reinterpret_as_int())
  title.set_text_size(16.0)
  hud_box.add_view_layout_params(
    title,
    @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2),
  )

  let density = match activity.resources().display_metrics() {
    Some(dm) => {
      let d = dm.get_density().to_double()
      if d > 0.0 {
        d
      } else {
        2.625
      }
    }
    None => 2.625
  }
  let hud_h_px = (156.0 * density).to_int()
  let hud = @AndroidWidget.TextView::new(activity)
  hud.set_text("Initializing Android Vulkan WebGPU surface...")
  hud.set_text_color(0xFFE2E8F0U.reinterpret_as_int())
  hud.set_text_size(11.5)
  hud.set_padding(0, 10, 0, 14)
  hud_view_ref.val = Some(hud)
  hud_box.add_view_layout_params(
    hud,
    @AndroidWidget.LinearLayout_LayoutParams::new(-1, hud_h_px),
  )

  let btn_row = @AndroidWidget.LinearLayout::new(activity)
  btn_row.set_orientation(0)

  let next_btn = @AndroidWidget.Button::new(activity)
  next_btn.set_text("Next")
  subs_ref.val.push(
    next_btn.on_click(fn(_v) {
      match renderer_ref.val {
        Some(r) => {
          r.scene = (r.scene + 1) % SCENE_COUNT
          update_hud()
        }
        None => ()
      }
    }),
  )
  btn_row.add_view_layout_params(
    next_btn,
    @AndroidWidget.LinearLayout_LayoutParams::new_float(0, -2, 1.0),
  )

  let mv_btn = @AndroidWidget.Button::new(activity)
  mv_btn.set_text("4x Views")
  subs_ref.val.push(
    mv_btn.on_click(fn(_v) {
      match renderer_ref.val {
        Some(r) => {
          r.multi_view = !r.multi_view
          mv_btn.set_text(if r.multi_view { "1x View" } else { "4x Views" })
          if r.multi_view {
            release_slot_window(0)
            for k = 0; k < 4; k = k + 1 {
              r.tile_paused[k] = false
              r.tile_drawn[k] = false
            }
            if surface_view_ref.val is Some(sv) {
              sv.set_visibility(8)
            }
            if grid_box_ref.val is Some(gb) {
              gb.as_view().set_visibility(0)
            }
            ignore(@AndroidUtil.Log::i(Some("MbtWebGpu"), "mode=4x-multi-view"))
          } else {
            for slot_idx = 1; slot_idx <= 4; slot_idx = slot_idx + 1 {
              release_slot_window(slot_idx)
            }
            if grid_box_ref.val is Some(gb) {
              gb.as_view().set_visibility(8)
            }
            if surface_view_ref.val is Some(sv) {
              sv.set_visibility(0)
            }
            ignore(@AndroidUtil.Log::i(Some("MbtWebGpu"), "mode=1x-single"))
          }
          update_hud()
        }
        None => ()
      }
    }),
  )
  btn_row.add_view_layout_params(
    mv_btn,
    @AndroidWidget.LinearLayout_LayoutParams::new_float(0, -2, 1.0),
  )

  let pause_btn = @AndroidWidget.Button::new(activity)
  pause_btn.set_text("Pause")
  subs_ref.val.push(
    pause_btn.on_click(fn(_v) {
      match renderer_ref.val {
        Some(r) => {
          r.animating = !r.animating
          pause_btn.set_text(if r.animating { "Pause" } else { "Resume" })
          update_hud()
        }
        None => ()
      }
    }),
  )
  btn_row.add_view_layout_params(
    pause_btn,
    @AndroidWidget.LinearLayout_LayoutParams::new_float(0, -2, 1.0),
  )

  let reset_btn = @AndroidWidget.Button::new(activity)
  reset_btn.set_text("Reset")
  subs_ref.val.push(
    reset_btn.on_click(fn(_v) {
      match renderer_ref.val {
        Some(r) => {
          r.sim_time = 0.0
          let seed = seed_particles_bytes()
          r.particle_buf.write(seed[:]) catch {
            @gpu.GpuError(msg) => {
              r.error_count += 1
              r.last_error = msg
            }
          }
          update_hud()
        }
        None => ()
      }
    }),
  )
  btn_row.add_view_layout_params(
    reset_btn,
    @AndroidWidget.LinearLayout_LayoutParams::new_float(0, -2, 1.0),
  )

  hud_box.add_view_layout_params(
    btn_row,
    @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2),
  )

  root.add_view_layout_params(
    hud_box,
    @AndroidWidget.LinearLayout_LayoutParams::new(-1, -2),
  )

  let sv = @AndroidView.SurfaceView::new(activity)
  surface_view_ref.val = Some(sv)
  root.add_view_layout_params(
    sv,
    @AndroidWidget.LinearLayout_LayoutParams::new_float(-1, 0, 1.0),
  )

  let grid_box = @AndroidWidget.LinearLayout::new(activity)
  grid_box.set_orientation(1)
  grid_box.as_view().set_visibility(8)
  grid_box_ref.val = Some(grid_box)
  let tvs : Array[@AndroidView.TextureView] = []
  for row_i = 0; row_i < 2; row_i = row_i + 1 {
    let row = @AndroidWidget.LinearLayout::new(activity)
    row.set_orientation(0)
    for col_i = 0; col_i < 2; col_i = col_i + 1 {
      let tile_idx = row_i * 2 + col_i
      let tv = @AndroidView.TextureView::new(activity)
      subs_ref.val.push(
        tv
        .as_view()
        .on_click(fn(_v) {
          if renderer_ref.val is Some(r) {
            r.tile_paused[tile_idx] = !r.tile_paused[tile_idx]
            ignore(
              @AndroidUtil.Log::i(
                Some("MbtWebGpu"),
                "tile=\{tile_idx} paused=\{r.tile_paused[tile_idx]}",
              ),
            )
            update_hud()
          }
        }),
      )
      tvs.push(tv)
      let lp = @AndroidWidget.LinearLayout_LayoutParams::new_float(0, -1, 1.0)
      lp.set_margins(4, 4, 4, 4)
      row.add_view_layout_params(tv, lp)
    }
    grid_box.add_view_layout_params(
      row,
      @AndroidWidget.LinearLayout_LayoutParams::new_float(-1, 0, 1.0),
    )
  }
  texture_views_ref.val = tvs
  root.add_view_layout_params(
    grid_box,
    @AndroidWidget.LinearLayout_LayoutParams::new_float(-1, 0, 1.0),
  )

  activity.set_content_view(root)

  let choreo = match @AndroidView.Choreographer::instance() {
    Some(c) => c
    None => {
      init_err_ref.val = Some("Choreographer::instance() returned None")
      update_hud()
      return
    }
  }
  let cb = @AndroidView.Choreographer_FrameCallback::implement(fn(
    frame_time_nanos,
  ) {
    if !active_flag.val {
      return
    }
    match (choreo_ref.val, frame_cb_ref.val) {
      (Some(c), Some(fcb)) => c.post_frame_callback(fcb)
      _ => ()
    }
    step_frame(frame_time_nanos)
  }) catch {
    e => {
      init_err_ref.val = Some("Choreographer callback failed: \{e.message()}")
      update_hud()
      return
    }
  }
  choreo_ref.val = Some(choreo)
  frame_cb_ref.val = Some(cb)
  active_flag.val = true
  schedule_next_vsync()
}

///|
fn on_resume(_activity : @AndroidApp.Activity) -> Unit {
  if !active_flag.val {
    active_flag.val = true
    schedule_next_vsync()
  }
}

///|
fn on_pause(_activity : @AndroidApp.Activity) -> Unit {
  stop_vsync()
}

///|
fn on_destroy(_activity : @AndroidApp.Activity) -> Unit {
  stop_vsync()
  teardown_gpu()
  for sub in subs_ref.val {
    sub.cancel()
  }
  subs_ref.val = []
  frame_cb_ref.val = None
  choreo_ref.val = None
  surface_view_ref.val = None
  grid_box_ref.val = None
  texture_views_ref.val = []
  hud_view_ref.val = None
}

///|
fn init {
  @AndroidApp.run_app(on_create~, on_resume~, on_pause~, on_destroy~)
}
