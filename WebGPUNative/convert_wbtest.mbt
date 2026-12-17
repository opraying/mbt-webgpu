///|
test "surface formats list the non-sRGB canvas formats first, like getPreferredCanvasFormat" {
  // wgpu-core's order on Metal: sRGB first.
  let wgpu_order : Array[@gpu.TextureFormat] = [
    BGRA8UnormSrgb,
    BGRA8Unorm,
    RGBA16Float,
    RGBA8UnormSrgb,
    RGBA8Unorm,
  ]
  let formats = canvas_formats_first(wgpu_order)
  assert_eq(formats.length(), wgpu_order.length())
  assert_true(formats[0] is BGRA8Unorm)
  assert_true(formats[1] is RGBA8Unorm)
  // The rest keep the driver's relative order.
  assert_true(formats[2] is BGRA8UnormSrgb)
  assert_true(formats[3] is RGBA16Float)
  assert_true(formats[4] is RGBA8UnormSrgb)
}

///|
test "surface formats without a non-sRGB canvas format keep their order" {
  let formats = canvas_formats_first([RGBA16Float, BGRA8UnormSrgb])
  assert_true(formats[0] is RGBA16Float)
  assert_true(formats[1] is BGRA8UnormSrgb)
  assert_eq(canvas_formats_first([]).length(), 0)
}
