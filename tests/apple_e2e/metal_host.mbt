///|
/// Portable Apple `GpuSurfaceHost` backed by real `opraying/objc2`
/// `QuartzCore.CAMetalLayer` + `Metal.MTLDevice`. Works identically on
/// macOS (`macos-aarch64`) and iOS Simulator (`ios-aarch64-simulator`).

///|
pub struct MetalLayerHost {
  layers : Map[Int32, @QuartzCore.CAMetalLayer]
  sizes : Map[Int32, (Int32, Int32)]
}

///|
pub fn MetalLayerHost::new(
  nodes : ArrayView[(Int32, UInt32, UInt32)],
) -> MetalLayerHost {
  let mtl_dev = match @Metal.mtl_system_default_device() {
    Some(obj) => Some(@Metal.MTLDevice::from_object(obj))
    None => None
  }
  let layers : Map[Int32, @QuartzCore.CAMetalLayer] = Map([])
  let sizes : Map[Int32, (Int32, Int32)] = Map([])
  for entry in nodes {
    let (id, w, h) = entry
    let layer = @QuartzCore.CAMetalLayer::new()
    layer.set_device(mtl_dev)
    layer.set_framebuffer_only(false)
    layer.set_drawable_size(
      @CoreFoundation.CGSize::new(w.to_double(), h.to_double()),
    )
    layers[id] = layer
    sizes[id] = (w.reinterpret_as_int(), h.reinterpret_as_int())
  }
  { layers, sizes, }
}

///|
pub fn MetalLayerHost::resize(
  self : MetalLayerHost,
  id : Int32,
  w : UInt32,
  h : UInt32,
) -> Unit {
  self.sizes[id] = (w.reinterpret_as_int(), h.reinterpret_as_int())
  match self.layers.get(id) {
    Some(layer) =>
      layer.set_drawable_size(
        @CoreFoundation.CGSize::new(w.to_double(), h.to_double()),
      )
    None => ()
  }
}

///|
pub fn MetalLayerHost::layer_of(
  self : MetalLayerHost,
  id : Int32,
) -> @QuartzCore.CAMetalLayer? {
  self.layers.get(id)
}

///|
pub impl @gpu.GpuSurfaceHost for MetalLayerHost with fn gpu_surface_source(
  self,
  id,
) {
  match self.layers.get(id) {
    Some(layer) => {
      let cf = @Objc2Runtime.bridge_to_cf(layer)
      let raw = @Objc2Runtime.ptr_addr(cf.as_cftype().as_ptr()).reinterpret_as_uint64()
      Some(@gpu.GpuSurfaceSource::MetalLayer(raw))
    }
    None => None
  }
}

///|
pub impl @gpu.GpuSurfaceHost for MetalLayerHost with fn gpu_surface_size(
  self,
  id,
) {
  self.sizes.get(id).unwrap_or((0, 0))
}

///|
pub impl @gpu.GpuSurfaceHost for MetalLayerHost with fn present_readback(
  _self,
  _id,
  _width,
  _height,
  _rgba,
) {
  ()
}

///|
test "Apple Metal + real CAMetalLayer runs full 17/17 W3C WebGPU conformance suite" {
  let host = MetalLayerHost::new([(1, 16U, 16U), (2, 16U, 16U)])
  let runtime = @native.WgpuRuntime::new(host)
  defer runtime.destroy()
  let ctx = runtime.context()
  assert_eq(ctx.facts().backend, "metal")
  let summary = @conf.run_conformance_blocking(ctx, canvas_nodes=[1, 2], on_resize=fn(
    id,
    w,
    h,
  ) {
    host.resize(id, w, h)
  })
  println("apple-native-metal: " + summary.to_json_string())
  if !summary.is_ok() {
    fail("apple native conformance failed: " + summary.to_json_string())
  }
  assert_eq(summary.passed, 17)
  assert_eq(summary.failed, 0)

  // Also explicitly verify direct CAMetalLayer swapchain path (":direct").
  let dev = ctx.device()
  host.resize(1, 32U, 32U)
  let c = dev.get_canvas_context(1, width=32U, height=32U)
  let paths = runtime.region_paths()
  assert_true(paths.length() == 1)
  assert_true(paths[0].contains(":direct"))
  let view = c.get_current_texture_view()
  let enc = dev.create_command_encoder()
  let pass = enc.begin_render_pass([
    Some(@gpu.color_attachment(view, clear={ r: 0.0, g: 1.0, b: 0.0, a: 1.0, })),
  ])
  pass.end()
  ignore(dev.submit([enc.finish()]))
  ctx.present_frame()
  view.release()
  c.unconfigure()
}
