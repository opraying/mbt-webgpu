///|
/// - **Overlay**: higher-order
/// Off-commit `SubmitGPU` WGSL shader surface model (`supported_targets = "native+js"`).
/// Decouples per-frame shader uniform uploads and GPU draw submission from UI
/// view-tree commits (modeled on `nsgo/gpu/gpu.go` & `nsh-core/src/shader.rs`).

///|
/// How a shader surface draws into its view box.
#derive(Eq, Debug)
pub(all) enum ShaderRole {
  Fill
  Stroke
  Overlay
  PostProcess
}

///|
/// Lifecycle state of an off-commit shader surface.
#derive(Eq, Debug)
pub(all) enum ShaderLifecycle {
  Active
  Backgrounded
  Disposed
}

///|
/// Scalar/vector layout of a uniform slot inside a 32-bit word table.
#derive(Eq, Debug)
pub(all) enum ShaderUniformKind {
  F32
  I32
  U32
  Vec2F
  Vec4F
  Rgb
  Rgba
}

///|
pub fn ShaderUniformKind::word_count(self : ShaderUniformKind) -> Int32 {
  match self {
    F32 | I32 | U32 => 1
    Vec2F => 2
    Rgb => 3
    Vec4F | Rgba => 4
  }
}

///|
/// Named uniform slot mapped to a word offset in `ShaderUniformBuffer`.
#derive(Eq, Debug)
pub(all) struct ShaderUniformSlot {
  name : String
  word_offset : Int32
  kind : ShaderUniformKind
}

///|
/// Packed 32-bit word uniform buffer serialized little-endian for WebGPU UBOs.
pub struct ShaderUniformBuffer {
  words : Array[UInt32]
}

///|
pub fn ShaderUniformBuffer::new(word_count : Int32) -> ShaderUniformBuffer {
  let n = if word_count < 4 { 4 } else { word_count }
  { words: Array::make(n, 0U), }
}

///|
fn ShaderUniformBuffer::ensure_word(
  self : ShaderUniformBuffer,
  index : Int32,
) -> Unit {
  if index < 0 {
    return
  }
  while self.words.length() <= index {
    self.words.push(0U)
  }
}

///|
pub fn ShaderUniformBuffer::set_u32(
  self : ShaderUniformBuffer,
  word_index : Int32,
  value : UInt32,
) -> Unit {
  if word_index < 0 {
    return
  }
  self.ensure_word(word_index)
  self.words[word_index] = value
}

///|
pub fn ShaderUniformBuffer::set_i32(
  self : ShaderUniformBuffer,
  word_index : Int32,
  value : Int32,
) -> Unit {
  self.set_u32(word_index, value.reinterpret_as_uint())
}

///|
pub fn ShaderUniformBuffer::set_f32(
  self : ShaderUniformBuffer,
  word_index : Int32,
  value : Double,
) -> Unit {
  let f = Float::from_double(value)
  self.set_u32(word_index, f.reinterpret_as_uint())
}

///|
pub fn ShaderUniformBuffer::set_vec2(
  self : ShaderUniformBuffer,
  word_index : Int32,
  x : Double,
  y : Double,
) -> Unit {
  self.set_f32(word_index, x)
  self.set_f32(word_index + 1, y)
}

///|
pub fn ShaderUniformBuffer::set_vec4(
  self : ShaderUniformBuffer,
  word_index : Int32,
  x : Double,
  y : Double,
  z : Double,
  w : Double,
) -> Unit {
  self.set_f32(word_index, x)
  self.set_f32(word_index + 1, y)
  self.set_f32(word_index + 2, z)
  self.set_f32(word_index + 3, w)
}

///|
pub fn ShaderUniformBuffer::to_bytes(self : ShaderUniformBuffer) -> Bytes {
  let out = Array::make(self.words.length() * 4, b'\x00')
  for i = 0; i < self.words.length(); i = i + 1 {
    let w = self.words[i]
    let base = i * 4
    out[base] = (w & 0xFFU).to_byte()
    out[base + 1] = ((w >> 8) & 0xFFU).to_byte()
    out[base + 2] = ((w >> 16) & 0xFFU).to_byte()
    out[base + 3] = ((w >> 24) & 0xFFU).to_byte()
  }
  Bytes::from_array(out[:])
}

///|
/// Declarative WGSL shader surface configuration.
#derive(Eq, Debug)
pub(all) struct ShaderSurfaceSpec {
  node_id : Int32
  label : String?
  wgsl : String
  vertex_entry : String?
  fragment_entry : String?
  role : ShaderRole
  width : UInt32
  height : UInt32
  scale : Double
  paused : Bool
  overflow : Double
  progress : Double
  slots : Array[ShaderUniformSlot]
}

///|
pub fn ShaderSurfaceSpec::new(
  node_id : Int32,
  wgsl : String,
  width~ : UInt32,
  height~ : UInt32,
  label~ : String? = None,
  vertex_entry~ : String? = None,
  fragment_entry~ : String? = None,
  role~ : ShaderRole = Fill,
  scale~ : Double = 1.0,
  paused~ : Bool = false,
  overflow~ : Double = 0.0,
  progress~ : Double = 0.0,
  slots~ : Array[ShaderUniformSlot] = [],
) -> ShaderSurfaceSpec {
  {
    node_id,
    label,
    wgsl,
    vertex_entry,
    fragment_entry,
    role,
    width,
    height,
    scale,
    paused,
    overflow,
    progress,
    slots,
  }
}

///|
/// Off-commit GPU submission packet emitted by `ShaderSurfaceNode::submit_gpu`.
#derive(Eq, Debug)
pub(all) struct SubmitGpuFrame {
  surface_id : Int32
  region_handle : UInt32
  serial : UInt64
  time_s : Double
  width : UInt32
  height : UInt32
  vertex_entry : String
  fragment_entry : String
  uniform_bytes : Bytes
  paused : Bool
}

///|
/// Stateful off-commit WGSL shader surface node.
/// Built-in standard header slots (when buffer >= 4 words):
/// word 0 = `time_s` (f32), word 1 = `progress` (f32),
/// word 2 = `viewport_w` (f32), word 3 = `viewport_h` (f32).
pub struct ShaderSurfaceNode {
  spec : ShaderSurfaceSpec
  region_handle : UInt32
  entries : ShaderEntryPoints
  resolved_vertex : String
  resolved_fragment : String
  uniforms : ShaderUniformBuffer
  slot_map : Map[String, ShaderUniformSlot]
  mut lifecycle : ShaderLifecycle
  mut width : UInt32
  mut height : UInt32
  mut scale : Double
  paused : Bool
  mut progress : Double
  mut serial : UInt64
  mut dirty : Bool
}

///|
pub fn ShaderSurfaceNode::new(
  spec : ShaderSurfaceSpec,
  region_handle~ : UInt32,
) -> ShaderSurfaceNode raise GpuError {
  let entries = scan_entry_points(spec.wgsl)
  let resolved_vertex = entries.select(
    region_handle,
    ShaderStage::Vertex,
    spec.vertex_entry,
  )
  let resolved_fragment = entries.select(
    region_handle,
    ShaderStage::Fragment,
    spec.fragment_entry,
  )
  let mut max_words = 4
  let slot_map : Map[String, ShaderUniformSlot] = Map([])
  for s in spec.slots {
    slot_map.set(s.name, s)
    let end_word = s.word_offset + s.kind.word_count()
    if end_word > max_words {
      max_words = end_word
    }
  }
  let uniforms = ShaderUniformBuffer::new(max_words)
  uniforms.set_f32(1, spec.progress)
  uniforms.set_f32(2, spec.width.to_double())
  uniforms.set_f32(3, spec.height.to_double())
  {
    spec,
    region_handle,
    entries,
    resolved_vertex,
    resolved_fragment,
    uniforms,
    slot_map,
    lifecycle: Active,
    width: spec.width,
    height: spec.height,
    scale: if spec.scale > 0.0 {
      spec.scale
    } else {
      1.0
    },
    paused: spec.paused,
    progress: spec.progress,
    serial: 0UL,
    dirty: true,
  }
}

///|
pub fn ShaderSurfaceNode::set_lifecycle(
  self : ShaderSurfaceNode,
  lifecycle : ShaderLifecycle,
) -> Unit {
  self.lifecycle = lifecycle
}

///|
pub fn ShaderSurfaceNode::resize(
  self : ShaderSurfaceNode,
  width : UInt32,
  height : UInt32,
  scale~ : Double = self.scale,
) -> Unit {
  if self.width != width || self.height != height || self.scale != scale {
    self.width = width
    self.height = height
    self.scale = if scale > 0.0 { scale } else { 1.0 }
    self.uniforms.set_f32(2, width.to_double())
    self.uniforms.set_f32(3, height.to_double())
    self.dirty = true
  }
}

///|
pub fn ShaderSurfaceNode::set_progress(
  self : ShaderSurfaceNode,
  progress : Double,
) -> Unit {
  self.progress = progress
  self.uniforms.set_f32(1, progress)
  self.dirty = true
}

///|
pub fn ShaderSurfaceNode::set_uniform_f32(
  self : ShaderSurfaceNode,
  name : String,
  value : Double,
) -> Bool {
  match self.slot_map.get(name) {
    Some(slot) => {
      self.uniforms.set_f32(slot.word_offset, value)
      self.dirty = true
      true
    }
    None => false
  }
}

///|
pub fn ShaderSurfaceNode::set_uniform_rgba(
  self : ShaderSurfaceNode,
  name : String,
  r : Double,
  g : Double,
  b : Double,
  a : Double,
) -> Bool {
  match self.slot_map.get(name) {
    Some(slot) => {
      self.uniforms.set_vec4(slot.word_offset, r, g, b, a)
      self.dirty = true
      true
    }
    None => false
  }
}

///|
/// Prepare and optionally upload an off-commit `SubmitGpuFrame` without
/// touching the UI view tree. Returns `None` while `Backgrounded` or `Disposed`
/// (enforcing 0 GPU submits while backgrounded).
pub fn ShaderSurfaceNode::submit_gpu(
  self : ShaderSurfaceNode,
  time_s : Double,
  executor~ : &GpuExecutor? = None,
  uniform_buffer~ : UInt32? = None,
) -> SubmitGpuFrame? raise GpuError {
  if self.lifecycle != Active || self.width == 0U || self.height == 0U {
    return None
  }
  if !self.paused {
    self.uniforms.set_f32(0, time_s)
  }
  self.serial += 1UL
  self.dirty = false
  let payload = self.uniforms.to_bytes()
  match (executor, uniform_buffer) {
    (Some(exec), Some(buf_id)) => exec.write_buffer(buf_id, 0UL, payload[:])
    _ => ()
  }
  Some({
    surface_id: self.spec.node_id,
    region_handle: self.region_handle,
    serial: self.serial,
    time_s,
    width: self.width,
    height: self.height,
    vertex_entry: self.resolved_vertex,
    fragment_entry: self.resolved_fragment,
    uniform_bytes: payload,
    paused: self.paused,
  })
}

///|
/// Queue collecting off-commit `SubmitGPU` frames across active shader surfaces.
pub struct ShaderSubmitQueue {
  pending : Array[SubmitGpuFrame]
  mut submitted_count : UInt64
  mut backgrounded : Bool
}

///|
pub fn ShaderSubmitQueue::new() -> ShaderSubmitQueue {
  { pending: [], submitted_count: 0UL, backgrounded: false, }
}

///|
pub fn ShaderSubmitQueue::set_backgrounded(
  self : ShaderSubmitQueue,
  bg : Bool,
) -> Unit {
  self.backgrounded = bg
}

///|
pub fn ShaderSubmitQueue::submit(
  self : ShaderSubmitQueue,
  node : ShaderSurfaceNode,
  time_s : Double,
  executor~ : &GpuExecutor? = None,
  uniform_buffer~ : UInt32? = None,
) -> Bool raise GpuError {
  if self.backgrounded {
    return false
  }
  match node.submit_gpu(time_s, executor~, uniform_buffer~) {
    Some(frame) => {
      self.pending.push(frame)
      self.submitted_count += 1UL
      true
    }
    None => false
  }
}

///|
pub fn ShaderSubmitQueue::drain(
  self : ShaderSubmitQueue,
) -> Array[SubmitGpuFrame] {
  let out = self.pending.copy()
  self.pending.clear()
  out
}
