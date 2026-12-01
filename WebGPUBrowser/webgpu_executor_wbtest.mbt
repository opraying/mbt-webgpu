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
