///|
struct FakeGpuHost {
  presented : Array[(Int32, Int32, Int32, Int32)]
}

///|
impl @WebGPU.GpuSurfaceHost for FakeGpuHost with fn gpu_surface_source(_, id) {
  if id == 1 {
    Some(@WebGPU.MetalLayer(0xABCDUL))
  } else {
    None
  }
}

///|
impl @WebGPU.GpuSurfaceHost for FakeGpuHost with fn gpu_surface_size(_, _) {
  (200, 100)
}

///|
impl @WebGPU.GpuSurfaceHost for FakeGpuHost with fn present_readback(
  self,
  id,
  width,
  height,
  rgba,
) {
  self.presented.push((id, width, height, rgba.length()))
}

///|
fn[H : @WebGPU.GpuSurfaceHost] drive(host : H) -> @WebGPU.GpuSurfaceSource? {
  let (w, h) = host.gpu_surface_size(1)
  host.present_readback(1, w, h, Bytes::make(w * h * 4, 0))
  host.gpu_surface_source(1)
}

///|
test "GpuSurfaceHost is implementable outside core" {
  let host = { presented: [], }
  assert_eq(drive(host), Some(@WebGPU.MetalLayer(0xABCDUL)))
  assert_eq(host.presented, [(1, 200, 100, 80000)])
  assert_eq(@WebGPU.GpuSurfaceHost::gpu_surface_source(host, 2), None)
}
