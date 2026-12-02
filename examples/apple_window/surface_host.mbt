///|
/// Portable Apple `GpuSurfaceHost` backed by 4 independent `QuartzCore.CAMetalLayer`
/// surfaces (`node_id = 1..4`) sharing one `Metal.MTLDevice`. Shared across macOS,
/// iOS, visionOS, tvOS, and watchOS Simulator.
pub struct AppleMetalHost {
  priv layers : Array[@QuartzCore.CAMetalLayer]
  priv widths_px : Array[UInt32]
  priv heights_px : Array[UInt32]
  priv device_name : String
  priv mut scale : Double
}

///|
/// Create 4 `CAMetalLayer` surfaces configured for direct WebGPU Metal presentation.
pub fn AppleMetalHost::new(
  width_px : UInt32,
  height_px : UInt32,
  scale~ : Double = 2.0,
) -> AppleMetalHost {
  let w = if width_px > 0U { width_px } else { 1U }
  let h = if height_px > 0U { height_px } else { 1U }
  let s = if scale > 0.0 { scale } else { 1.0 }
  let (mtl_dev, device_name) = match @Metal.mtl_system_default_device() {
    Some(obj) => {
      let dev = @Metal.MTLDevice::from_object(obj)
      let name = dev.name()
      (Some(dev), if name.length() > 0 { name } else { "Apple Metal GPU" })
    }
    None => (None, "Apple Metal GPU")
  }
  let layers : Array[@QuartzCore.CAMetalLayer] = []
  let widths_px : Array[UInt32] = []
  let heights_px : Array[UInt32] = []
  for _i = 0; _i < 4; _i = _i + 1 {
    let layer = @QuartzCore.CAMetalLayer::new()
    layer.set_device(mtl_dev)
    layer.set_framebuffer_only(true)
    layer.as_calayer().set_contents_scale(s)
    layer.set_drawable_size(
      @CoreFoundation.CGSize::new(w.to_double(), h.to_double()),
    )
    layers.push(layer)
    widths_px.push(w)
    heights_px.push(h)
  }
  { layers, widths_px, heights_px, device_name, scale: s, }
}

///|
/// Primary `CAMetalLayer` (`node_id = 1`) to attach to an `NSView` or `UIView`.
pub fn AppleMetalHost::layer(self : AppleMetalHost) -> @QuartzCore.CAMetalLayer {
  self.layers[0]
}

///|
/// `CAMetalLayer` for surface slot `id` (`1..4`).
pub fn AppleMetalHost::layer_at(
  self : AppleMetalHost,
  id : Int32,
) -> @QuartzCore.CAMetalLayer {
  let idx = if id >= 1 && id <= 4 { id - 1 } else { 0 }
  self.layers[idx]
}

///|
/// Hardware Metal device name reported by `MTLDevice.name`.
pub fn AppleMetalHost::device_name(self : AppleMetalHost) -> String {
  self.device_name
}

///|
/// Current backing pixel width of primary surface slot 1.
pub fn AppleMetalHost::width_px(self : AppleMetalHost) -> UInt32 {
  self.widths_px[0]
}

///|
/// Current backing pixel height of primary surface slot 1.
pub fn AppleMetalHost::height_px(self : AppleMetalHost) -> UInt32 {
  self.heights_px[0]
}

///|
/// Current Retina contents scale factor.
pub fn AppleMetalHost::scale(self : AppleMetalHost) -> Double {
  self.scale
}

///|
/// Update drawable pixel dimensions and Retina scale for slot `id` (`1..4`).
/// Returns `true` when the backing pixel dimensions changed.
pub fn AppleMetalHost::resize_slot(
  self : AppleMetalHost,
  id : Int32,
  width_px : UInt32,
  height_px : UInt32,
  scale : Double,
) -> Bool {
  let idx = if id >= 1 && id <= 4 { id - 1 } else { 0 }
  let w = if width_px > 0U { width_px } else { 1U }
  let h = if height_px > 0U { height_px } else { 1U }
  let s = if scale > 0.0 { scale } else { 1.0 }
  if (s - self.scale).abs() > 0.01 {
    self.scale = s
    for l in self.layers {
      l.as_calayer().set_contents_scale(s)
    }
  }
  if w != self.widths_px[idx] || h != self.heights_px[idx] {
    self.widths_px[idx] = w
    self.heights_px[idx] = h
    self.layers[idx].set_drawable_size(
      @CoreFoundation.CGSize::new(w.to_double(), h.to_double()),
    )
    true
  } else {
    false
  }
}

///|
/// Update primary slot (`id = 1`) drawable pixel dimensions and Retina scale.
pub fn AppleMetalHost::resize(
  self : AppleMetalHost,
  width_px : UInt32,
  height_px : UInt32,
  scale : Double,
) -> Bool {
  self.resize_slot(1, width_px, height_px, scale)
}

///|
pub impl @gpu.GpuSurfaceHost for AppleMetalHost with fn gpu_surface_source(
  self,
  id,
) {
  if id >= 1 && id <= 4 {
    let cf = @Objc2Runtime.bridge_to_cf(self.layers[id - 1])
    let raw = @Objc2Runtime.ptr_addr(cf.as_cftype().as_ptr()).reinterpret_as_uint64()
    Some(@gpu.GpuSurfaceSource::MetalLayer(raw))
  } else {
    None
  }
}

///|
pub impl @gpu.GpuSurfaceHost for AppleMetalHost with fn gpu_surface_size(
  self,
  id,
) {
  if id >= 1 && id <= 4 {
    (
      self.widths_px[id - 1].reinterpret_as_int(),
      self.heights_px[id - 1].reinterpret_as_int(),
    )
  } else {
    (0, 0)
  }
}

///|
pub impl @gpu.GpuSurfaceHost for AppleMetalHost with fn present_readback(
  _self,
  _id,
  _width,
  _height,
  _rgba,
) {
  ()
}
