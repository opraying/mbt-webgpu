///|
let sample_wgsl : String =
  #|struct Uniforms { time: f32, progress: f32, w: f32, h: f32, intensity: f32 }
  #|@vertex fn vs_main(@builtin(vertex_index) idx: u32) -> @builtin(position) vec4<f32> {
  #|  return vec4<f32>(0.0, 0.0, 0.0, 1.0);
  #|}
  #|@fragment fn fs_main() -> @location(0) vec4<f32> {
  #|  return vec4<f32>(1.0, 0.0, 0.0, 1.0);
  #|}

///|
test "ShaderSurfaceNode resolves entry points, packs uniforms, and honors backgrounded gating" {
  let spec = ShaderSurfaceSpec::new(42, sample_wgsl, width=320U, height=240U, slots=[
    { name: "intensity", word_offset: 4, kind: F32, },
  ])
  let node = ShaderSurfaceNode::new(spec, region_handle=9001U)
  assert_eq(node.resolved_vertex, "vs_main")
  assert_eq(node.resolved_fragment, "fs_main")
  assert_true(node.set_uniform_f32("intensity", 0.75))
  assert_false(node.set_uniform_f32("missing", 1.0))

  let exec = FakeExecutor::new()
  let gpu_exec : &GpuExecutor = exec
  gpu_exec.create_buffer(10U, {
    label: Some("ubo"),
    size: 32UL,
    usage: BUFFER_UNIFORM | BUFFER_COPY_DST,
  })
  let q = ShaderSubmitQueue::new()
  assert_true(
    q.submit(node, 1.5, executor=Some(gpu_exec), uniform_buffer=Some(10U)),
  )
  assert_eq(q.submitted_count, 1UL)
  let drained = q.drain()
  assert_eq(drained.length(), 1)
  assert_eq(drained[0].uniform_bytes.length(), 20)
  // verify FakeExecutor received buffer write off-commit
  let buf = gpu_exec.read_buffer(10U, 0UL, 20UL)
  assert_eq(buf.length(), 20)

  // Backgrounded prevents SubmitGPU
  q.set_backgrounded(true)
  assert_false(
    q.submit(node, 2.0, executor=Some(gpu_exec), uniform_buffer=Some(10U)),
  )
  assert_eq(q.submitted_count, 1UL)

  q.set_backgrounded(false)
  node.set_lifecycle(Backgrounded)
  assert_false(q.submit(node, 2.5))
  node.set_lifecycle(Active)
  assert_true(q.submit(node, 3.0))
  assert_eq(q.submitted_count, 2UL)
}
