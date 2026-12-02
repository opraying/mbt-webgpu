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
    #|  let sz = 0.018 + clamp(vel_len * 0.012, 0.0, 0.022);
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
fn format_one_decimal(v : Double) -> String {
  let tenths = (v * 10.0 + 0.5).to_int()
  let whole = tenths / 10
  let frac = (tenths % 10).abs()
  "\{whole}.\{frac}"
}

///|
/// Standalone native WebGPU showcase renderer driving a real `CAMetalLayer`
/// through `opraying/webgpu/WebGPUNative.WgpuRuntime`.
pub struct ShowcaseRenderer {
  priv host : AppleMetalHost
  priv runtime : @native.WgpuRuntime
  priv ctx : @gpu.GpuContext
  priv device : @gpu.GpuDevice
  priv canvases : Array[@gpu.GpuCanvasContext?]
  priv format : @gpu.TextureFormat
  priv uniform_bufs : Array[@gpu.GpuBuffer]
  priv uniform_writers : Array[@gpu.ByteWriter]
  priv particle_buf : @gpu.GpuBuffer
  priv compute_pipeline : @gpu.GpuComputePipeline
  priv compute_bg : @gpu.GpuBindGroup
  priv backdrop_pipeline : @gpu.GpuRenderPipeline
  priv raymarch_pipeline : @gpu.GpuRenderPipeline
  priv prism_pipeline : @gpu.GpuRenderPipeline
  priv full_bgs : Array[@gpu.GpuBindGroup]
  priv particle_pipeline : @gpu.GpuRenderPipeline
  priv particle_bgs : Array[@gpu.GpuBindGroup]
  priv mut multi_view : Bool
  priv mut scene : Int32
  priv mut animating : Bool
  priv mut speed : Double
  priv mut sim_time : Double
  priv mut last_sec : Double
  priv mut fps_stamp : Double
  priv mut fps_frames : Int32
  priv mut fps : Double
  priv mut frame_ms : Double
  priv mut cpu_us : Double
  priv mut total_frames : Int32
  priv mut compute_dispatches : Int32
  priv mut error_count : Int32
  priv mut last_error : String
  priv mut destroyed : Bool
}

///|
/// Initialize `WgpuRuntime` + pipelines over a new `CAMetalLayer`.
pub fn ShowcaseRenderer::new(
  width_px : UInt32,
  height_px : UInt32,
  scale~ : Double = 2.0,
) -> ShowcaseRenderer {
  let host = AppleMetalHost::new(width_px, height_px, scale~)
  let runtime = @native.WgpuRuntime::new(host) catch {
    err => abort("WgpuRuntime::new failed: \{err}")
  }
  let ctx = runtime.context()
  let device = ctx.device()
  let format = device.preferred_surface_format(1)
  let canvas0 = device.get_canvas_context(
    1,
    width=host.width_px(),
    height=host.height_px(),
    format~,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  ) catch {
    @gpu.GpuError(msg) => abort("get_canvas_context failed: \{msg}")
  }
  canvas0.set_preserve_drawing_buffer(false)
  canvas0.configure(
    width=host.width_px(),
    height=host.height_px(),
    format~,
    usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
  ) catch {
    @gpu.GpuError(msg) => abort("canvas configure failed: \{msg}")
  }
  let canvases : Array[@gpu.GpuCanvasContext?] = [
    Some(canvas0),
    None,
    None,
    None,
  ]

  let uniform_bufs : Array[@gpu.GpuBuffer] = []
  let uniform_writers : Array[@gpu.ByteWriter] = []
  for i = 0; i < 4; i = i + 1 {
    let ub = device.create_buffer(
      size=32UL,
      usage=@gpu.BUFFER_USAGE_UNIFORM | @gpu.BUFFER_USAGE_COPY_DST,
      label="showcase-uniforms-\{i}",
    ) catch {
      @gpu.GpuError(msg) => abort("create uniform_buf failed: \{msg}")
    }
    uniform_bufs.push(ub)
    uniform_writers.push(@gpu.ByteWriter::new(capacity=32))
  }
  let uniform_buf = uniform_bufs[0]
  let particle_bytes = seed_particles_bytes()
  let particle_buf = device.create_buffer_init(
    particle_bytes[:],
    usage=@gpu.BUFFER_USAGE_STORAGE | @gpu.BUFFER_USAGE_COPY_DST,
    label="showcase-particles",
  ) catch {
    @gpu.GpuError(msg) => abort("create particle_buf failed: \{msg}")
  }

  // Compute pipeline (uniform + read_write storage)
  let cs_shader = device.create_shader_module(
    compute_wgsl(),
    label="particles-compute",
  ) catch {
    @gpu.GpuError(msg) => abort("create compute shader failed: \{msg}")
  }
  let cs_bgl = device.create_bind_group_layout(
    [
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
    ],
    label="cs-bgl",
  ) catch {
    @gpu.GpuError(msg) => abort("create cs_bgl failed: \{msg}")
  }
  let cs_pl = device.create_pipeline_layout([cs_bgl], label="cs-pl") catch {
    @gpu.GpuError(msg) => abort("create cs_pl failed: \{msg}")
  }
  let compute_pipeline = device.create_compute_pipeline(
    layout=cs_pl,
    cs_shader,
    entry_point="cs_main",
    label="particles-cs-pipe",
  ) catch {
    @gpu.GpuError(msg) => abort("create compute_pipeline failed: \{msg}")
  }
  let compute_bg = device.create_bind_group(
    cs_bgl,
    [
      { binding: 0U, resource: uniform_buf.as_binding(), },
      { binding: 1U, resource: particle_buf.as_binding(), },
    ],
    label="cs-bg",
  ) catch {
    @gpu.GpuError(msg) => abort("create compute_bg failed: \{msg}")
  }

  // Fullscreen scenes pipeline layout (uniform only)
  let full_shader = device.create_shader_module(
    fullscreen_wgsl(),
    label="fullscreen-scenes",
  ) catch {
    @gpu.GpuError(msg) => abort("create fullscreen shader failed: \{msg}")
  }
  let full_bgl = device.create_bind_group_layout(
    [
      {
        binding: 0U,
        visibility: @gpu.SHADER_STAGE_VERTEX | @gpu.SHADER_STAGE_FRAGMENT,
        layout: @gpu.BindingLayout::Buffer(@gpu.BufferBindingType::Uniform),
        has_dynamic_offset: false,
        min_binding_size: None,
      },
    ],
    label="full-bgl",
  ) catch {
    @gpu.GpuError(msg) => abort("create full_bgl failed: \{msg}")
  }
  let full_pl = device.create_pipeline_layout([full_bgl], label="full-pl") catch {
    @gpu.GpuError(msg) => abort("create full_pl failed: \{msg}")
  }
  let full_bgs : Array[@gpu.GpuBindGroup] = []
  for i = 0; i < 4; i = i + 1 {
    let fbg = device.create_bind_group(
      full_bgl,
      [{ binding: 0U, resource: uniform_bufs[i].as_binding(), }],
      label="full-bg-\{i}",
    ) catch {
      @gpu.GpuError(msg) => abort("create full_bg failed: \{msg}")
    }
    full_bgs.push(fbg)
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
    label="backdrop-pipe",
  ) catch {
    @gpu.GpuError(msg) => abort("create backdrop_pipeline failed: \{msg}")
  }
  let raymarch_pipeline = device.create_render_pipeline(
    layout=full_pl,
    full_shader,
    vertex_entry_point="vs_full",
    fragment_module=full_shader,
    fragment_entry_point="fs_raymarch",
    targets=[Some(opaque_target)],
    label="raymarch-pipe",
  ) catch {
    @gpu.GpuError(msg) => abort("create raymarch_pipeline failed: \{msg}")
  }
  let prism_pipeline = device.create_render_pipeline(
    layout=full_pl,
    full_shader,
    vertex_entry_point="vs_full",
    fragment_module=full_shader,
    fragment_entry_point="fs_prism",
    targets=[Some(opaque_target)],
    label="prism-pipe",
  ) catch {
    @gpu.GpuError(msg) => abort("create prism_pipeline failed: \{msg}")
  }

  // Instanced particle render pipeline (uniform + read-only storage in @vertex)
  let part_shader = device.create_shader_module(
    particle_render_wgsl(),
    label="particles-render",
  ) catch {
    @gpu.GpuError(msg) => abort("create particle render shader failed: \{msg}")
  }
  let part_bgl = device.create_bind_group_layout(
    [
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
    ],
    label="part-bgl",
  ) catch {
    @gpu.GpuError(msg) => abort("create part_bgl failed: \{msg}")
  }
  let part_pl = device.create_pipeline_layout([part_bgl], label="part-pl") catch {
    @gpu.GpuError(msg) => abort("create part_pl failed: \{msg}")
  }
  let particle_bgs : Array[@gpu.GpuBindGroup] = []
  for i = 0; i < 4; i = i + 1 {
    let pbg = device.create_bind_group(
      part_bgl,
      [
        { binding: 0U, resource: uniform_bufs[i].as_binding(), },
        { binding: 1U, resource: particle_buf.as_binding(), },
      ],
      label="part-bg-\{i}",
    ) catch {
      @gpu.GpuError(msg) => abort("create particle_bg failed: \{msg}")
    }
    particle_bgs.push(pbg)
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
    label="particle-pipe",
  ) catch {
    @gpu.GpuError(msg) => abort("create particle_pipeline failed: \{msg}")
  }

  {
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
    multi_view: false,
    scene: 0,
    animating: true,
    speed: 1.0,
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
  }
}

///|
/// Underlying `CAMetalLayer` attached to this renderer's primary swapchain.
pub fn ShowcaseRenderer::layer(
  self : ShowcaseRenderer,
) -> @QuartzCore.CAMetalLayer {
  self.host.layer()
}

///|
/// Underlying `CAMetalLayer` for slot `id` (`1..4`).
pub fn ShowcaseRenderer::layer_at(
  self : ShowcaseRenderer,
  id : Int32,
) -> @QuartzCore.CAMetalLayer {
  self.host.layer_at(id)
}

///|
/// Return whether 2×2 multi-GPU-view mode (4 independent Metal surfaces) is active.
pub fn ShowcaseRenderer::is_multi_view(self : ShowcaseRenderer) -> Bool {
  self.multi_view
}

///|
/// Enable or disable 2×2 multi-GPU-view mode (4 independent Metal surfaces).
pub fn ShowcaseRenderer::set_multi_view(
  self : ShowcaseRenderer,
  enabled : Bool,
) -> Unit {
  if self.multi_view == enabled {
    return
  }
  self.multi_view = enabled
  if !enabled {
    for i = 1; i < 4; i = i + 1 {
      match self.canvases[i] {
        Some(c) => {
          c.unconfigure()
          self.canvases[i] = None
        }
        None => ()
      }
    }
  }
}

///|
/// Toggle between 1x full-bleed and 4x multi-GPU-view mode.
pub fn ShowcaseRenderer::toggle_multi_view(self : ShowcaseRenderer) -> Bool {
  self.set_multi_view(!self.multi_view)
  self.multi_view
}

///|
/// Number of currently active GPU views (`1` or `4`).
pub fn ShowcaseRenderer::view_count(self : ShowcaseRenderer) -> Int32 {
  if self.multi_view {
    4
  } else {
    1
  }
}

///|
/// Current active scene index (`0..2`).
pub fn ShowcaseRenderer::scene_index(self : ShowcaseRenderer) -> Int32 {
  self.scene
}

///|
/// Display name of scene `idx`.
pub fn ShowcaseRenderer::scene_name(idx : Int32) -> String {
  if idx >= 0 && idx < scene_names.length() {
    scene_names[idx]
  } else {
    "Unknown"
  }
}

///|
/// Switch to a specific scene (`0..2`).
pub fn ShowcaseRenderer::set_scene(
  self : ShowcaseRenderer,
  idx : Int32,
) -> Unit {
  let clamped = if idx < 0 {
    0
  } else if idx >= SCENE_COUNT {
    SCENE_COUNT - 1
  } else {
    idx
  }
  self.scene = clamped
}

///|
/// Advance to the next WGSL scene cyclically.
pub fn ShowcaseRenderer::next_scene(self : ShowcaseRenderer) -> Unit {
  self.scene = (self.scene + 1) % SCENE_COUNT
}

///|
/// Whether animation time advances each frame.
pub fn ShowcaseRenderer::is_animating(self : ShowcaseRenderer) -> Bool {
  self.animating
}

///|
/// Enable or pause animation time progression.
pub fn ShowcaseRenderer::set_animate(
  self : ShowcaseRenderer,
  animating : Bool,
) -> Unit {
  self.animating = animating
}

///|
/// Toggle animation pause/resume and return the new state.
pub fn ShowcaseRenderer::toggle_animate(self : ShowcaseRenderer) -> Bool {
  self.animating = !self.animating
  self.animating
}

///|
/// Adjust simulation speed multiplier.
pub fn ShowcaseRenderer::set_speed(
  self : ShowcaseRenderer,
  speed : Double,
) -> Unit {
  if speed > 0.05 && speed <= 5.0 {
    self.speed = speed
  }
}

///|
/// Reset simulation time and re-seed GPU particles.
pub fn ShowcaseRenderer::reset_time(self : ShowcaseRenderer) -> Unit {
  self.sim_time = 0.0
  let seed = seed_particles_bytes()
  self.particle_buf.write(seed[:]) catch {
    @gpu.GpuError(msg) => {
      self.error_count += 1
      self.last_error = msg
    }
  }
}

///|
/// Total rendered and presented frame count.
pub fn ShowcaseRenderer::total_frames(self : ShowcaseRenderer) -> Int32 {
  self.total_frames
}

///|
/// Total uncaptured GPU errors observed.
pub fn ShowcaseRenderer::error_count(self : ShowcaseRenderer) -> Int32 {
  self.error_count
}

///|
/// Resolve current swapchain presentation mode (`direct`, `copy`, etc.).
pub fn ShowcaseRenderer::swapchain_path(self : ShowcaseRenderer) -> String {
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
/// Adapter display string from `WgpuRuntime`'s real GPU facts.
pub fn ShowcaseRenderer::adapter_label(self : ShowcaseRenderer) -> String {
  let info = self.device.adapter_info()
  if info.description.length() > 0 {
    if info.architecture.length() > 0 {
      "\{info.description} (\{info.architecture})"
    } else {
      info.description
    }
  } else if info.device.length() > 0 && info.device != "0" {
    info.device
  } else if info.vendor.length() > 0 && info.vendor != "0" {
    info.vendor
  } else {
    self.host.device_name()
  }
}

///|
/// Encode and present one WebGPU frame into the `CAMetalLayer`.
pub fn ShowcaseRenderer::render_frame(
  self : ShowcaseRenderer,
  now_sec : Double,
  view_pts_w : Double,
  view_pts_h : Double,
  scale : Double,
) -> Unit {
  if self.destroyed {
    return
  }
  let safe_scale = if scale > 0.0 { scale } else { 1.0 }
  let raw_w = (view_pts_w * safe_scale + 0.5).to_int()
  let raw_h = (view_pts_h * safe_scale + 0.5).to_int()
  if raw_w < 1 || raw_h < 1 {
    return
  }
  let px_w = raw_w.reinterpret_as_uint()
  let px_h = raw_h.reinterpret_as_uint()
  let active_views = if self.multi_view { 4 } else { 1 }
  let tile_w = if self.multi_view {
    let hw = px_w / 2U
    if hw > 0U {
      hw
    } else {
      1U
    }
  } else {
    px_w
  }
  let tile_h = if self.multi_view {
    let hh = px_h / 2U
    if hh > 0U {
      hh
    } else {
      1U
    }
  } else {
    px_h
  }

  for i = 0; i < active_views; i = i + 1 {
    let node_id = i + 1
    let resized = self.host.resize_slot(node_id, tile_w, tile_h, safe_scale)
    match self.canvases[i] {
      None => {
        let c = self.device.get_canvas_context(
          node_id,
          width=tile_w,
          height=tile_h,
          format=self.format,
          usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
        ) catch {
          @gpu.GpuError(msg) => {
            self.error_count += 1
            self.last_error = msg
            return
          }
        }
        c.set_preserve_drawing_buffer(false)
        c.configure(
          width=tile_w,
          height=tile_h,
          format=self.format,
          usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
        ) catch {
          @gpu.GpuError(msg) => {
            self.error_count += 1
            self.last_error = msg
            return
          }
        }
        self.canvases[i] = Some(c)
      }
      Some(c) if resized =>
        c.configure(
          width=tile_w,
          height=tile_h,
          format=self.format,
          usage=@gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
        ) catch {
          @gpu.GpuError(msg) => {
            self.error_count += 1
            self.last_error = msg
            return
          }
        }
      _ => ()
    }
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
    self.sim_time += dt * self.speed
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

  let cpu_t0 = @Foundation.NSProcessInfo::process_info().system_uptime()
  try {
    let view_scenes : Array[Int32] = if self.multi_view {
      [0, 1, 2, 1]
    } else {
      [self.scene]
    }
    let mut need_compute = false
    for i = 0; i < active_views; i = i + 1 {
      let sc = view_scenes[i]
      if sc == 0 {
        need_compute = true
      }
      let time_i = if i == 3 { -self.sim_time * 1.15 } else { self.sim_time }
      let bw = self.uniform_writers[i]
      bw.clear()
      bw.put_f32_double(time_i)
      bw.put_f32_double(if self.animating { dt } else { 0.0 })
      bw.put_f32_double(tile_w.to_double())
      bw.put_f32_double(tile_h.to_double())
      bw.put_f32_double(self.speed)
      bw.put_f32_double(sc.to_double())
      bw.put_f32_double(self.total_frames.to_double())
      bw.put_f32_double(i.to_double())
      self.uniform_bufs[i].write(bw.bytes_view())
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
    for i = 0; i < active_views; i = i + 1 {
      guard self.canvases[i] is Some(canvas) else { continue }
      let view = canvas.get_current_texture_view()
      views.push(view)
      let sc = view_scenes[i]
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
        rpass.set_bind_group(0U, self.full_bgs[i])
        rpass.draw(3U)
        rpass.set_pipeline(self.particle_pipeline)
        rpass.set_bind_group(0U, self.particle_bgs[i])
        rpass.draw(6U, instance_count=PARTICLE_COUNT)
      } else if sc == 1 {
        rpass.set_pipeline(self.raymarch_pipeline)
        rpass.set_bind_group(0U, self.full_bgs[i])
        rpass.draw(3U)
      } else {
        rpass.set_pipeline(self.prism_pipeline)
        rpass.set_bind_group(0U, self.full_bgs[i])
        rpass.draw(3U)
      }
      rpass.end()
    }
    ignore(self.device.submit([enc.finish()]))
    self.runtime.end_frame()
    self.total_frames += 1
  } catch {
    @gpu.GpuError(msg) => {
      self.error_count += 1
      self.last_error = msg
    }
  }
  let cpu_dt_us = (
      @Foundation.NSProcessInfo::process_info().system_uptime() - cpu_t0
    ) *
    1_000_000.0
  if self.total_frames <= 1 {
    self.cpu_us = cpu_dt_us
  } else {
    self.cpu_us = self.cpu_us * 0.85 + cpu_dt_us * 0.15
  }

  let errs = self.ctx.take_uncaptured_errors()
  for e in errs {
    self.error_count += 1
    self.last_error = e.message
  }
}

///|
/// Multi-line live GPU telemetry string for the window HUD.
pub fn ShowcaseRenderer::hud_summary(
  self : ShowcaseRenderer,
  platform_label : String,
) -> String {
  let backend = self.ctx.facts().backend
  let path = self.swapchain_path()
  let adapter = self.adapter_label()
  let w = self.host.width_px()
  let h = self.host.height_px()
  let scale_s = format_one_decimal(self.host.scale())
  let fps_s = format_one_decimal(self.fps)
  let ms_s = format_one_decimal(self.frame_ms)
  let cpu_s = self.cpu_us.to_int().to_string()
  let views_n = self.view_count()
  let speed_s = format_one_decimal(self.speed)
  let state_s = if self.animating { "RUNNING" } else { "PAUSED" }
  let scene_s = if self.multi_view {
    "2x2 Multi-GPU (4 Surfaces)"
  } else {
    ShowcaseRenderer::scene_name(self.scene)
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
  "Platform:  \{platform_label}\n" +
  "Backend:   \{backend}  |  Swapchain: :\{path} (\{views_n}x)\n" +
  "Adapter:   \{adapter}\n" +
  "Surface:   \{w}x\{h} px @ \{scale_s}x  (\{self.format.name()})\n" +
  "Scene:     [\{self.scene + 1}/\{SCENE_COUNT}] \{scene_s}\n" +
  "Pipeline:  \{pipe_s}\n" +
  "Perf:      \{fps_s} FPS (\{ms_s}ms) | cpu=\{cpu_s}us | \{state_s} \{speed_s}x\n" +
  "Counters:  frames=\{self.total_frames}  compute=\{self.compute_dispatches}\n" +
  "Health:    \{health}"
}

///|
/// Compact 4-line live GPU telemetry string for small watchOS displays.
pub fn ShowcaseRenderer::compact_hud_summary(self : ShowcaseRenderer) -> String {
  let backend = self.ctx.facts().backend
  let path = self.swapchain_path()
  let w = self.host.width_px()
  let h = self.host.height_px()
  let scale_s = format_one_decimal(self.host.scale())
  let fps_s = format_one_decimal(self.fps)
  let ms_s = format_one_decimal(self.frame_ms)
  let state_s = if self.animating { "RUN" } else { "PAUSE" }
  let scene_s = ShowcaseRenderer::scene_name(self.scene)
  "watchOS · \{backend} :\{path}\n" +
  "[\{self.scene + 1}/\{SCENE_COUNT}] \{scene_s}\n" +
  "\{w}x\{h}@\{scale_s}x · \{fps_s}fps (\{ms_s}ms) \{state_s}\n" +
  "f=\{self.total_frames} cs=\{self.compute_dispatches} errs=\{self.error_count}"
}

///|
/// Single-line telemetry summary for CLI smoke output.
pub fn ShowcaseRenderer::one_line_status(self : ShowcaseRenderer) -> String {
  let backend = self.ctx.facts().backend
  let path = self.swapchain_path()
  let adapter = self.adapter_label()
  let w = self.host.width_px()
  let h = self.host.height_px()
  let fps_s = format_one_decimal(self.fps)
  let cpu_s = self.cpu_us.to_int().to_string()
  let views_n = self.view_count()
  "backend=\{backend} path=:\{path} views=\{views_n} adapter=\"\{adapter}\" size=\{w}x\{h} scene=\{self.scene} frames=\{self.total_frames} compute=\{self.compute_dispatches} fps=\{fps_s} cpu_us=\{cpu_s} errors=\{self.error_count}"
}

///|
/// Release GPU resources cleanly on shutdown.
pub fn ShowcaseRenderer::destroy(self : ShowcaseRenderer) -> Unit {
  if self.destroyed {
    return
  }
  self.destroyed = true
  for i = 0; i < 4; i = i + 1 {
    if self.canvases[i] is Some(c) {
      c.unconfigure()
      self.canvases[i] = None
    }
    self.uniform_bufs[i].destroy()
  }
  self.particle_buf.destroy()
  self.runtime.destroy()
}
