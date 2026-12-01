///|
/// Android `android-aarch64` NDK E2E binary & `ANativeWindow` surface host.
/// Wires `ANativeWindow*` pointers (from `opraying/jni/JniRuntime::native_window_from_surface`
/// or NDK Java/Kotlin Activity callbacks) into `GpuSurfaceSource::AndroidNativeWindow`
/// and runs the full 16/16 W3C WebGPU conformance suite against real Android
/// Vulkan via `WgpuRuntime`.

///|
pub struct AndroidSurfaceHost {
  windows : Map[Int32, UInt64]
  sizes : Map[Int32, (Int32, Int32)]
}

///|
pub fn AndroidSurfaceHost::new() -> AndroidSurfaceHost {
  { windows: Map([]), sizes: Map([]), }
}

///|
pub fn AndroidSurfaceHost::attach_native_window(
  self : AndroidSurfaceHost,
  id : Int32,
  native_window_ptr : UInt64,
  width : Int32,
  height : Int32,
) -> Unit {
  self.windows[id] = native_window_ptr
  self.sizes[id] = (width, height)
}

///|
pub fn AndroidSurfaceHost::resize(
  self : AndroidSurfaceHost,
  id : Int32,
  w : UInt32,
  h : UInt32,
) -> Unit {
  self.sizes[id] = (w.reinterpret_as_int(), h.reinterpret_as_int())
}

///|
pub impl @gpu.GpuSurfaceHost for AndroidSurfaceHost with fn gpu_surface_source(
  self,
  id,
) {
  match self.windows.get(id) {
    Some(ptr) if ptr != 0UL =>
      Some(@gpu.GpuSurfaceSource::AndroidNativeWindow(ptr))
    _ => None
  }
}

///|
pub impl @gpu.GpuSurfaceHost for AndroidSurfaceHost with fn gpu_surface_size(
  self,
  id,
) {
  self.sizes.get(id).unwrap_or((0, 0))
}

///|
pub impl @gpu.GpuSurfaceHost for AndroidSurfaceHost with fn present_readback(
  _self,
  _id,
  _width,
  _height,
  _rgba,
) {
  ()
}

///|
fn main {
  let host = AndroidSurfaceHost::new()
  let _ = AndroidSurfaceHost::attach_native_window
  let runtime = @native.WgpuRuntime::new(host) catch {
    err => {
      println("android-e2e WgpuRuntime::new failed: \{err}")
      abort("android-e2e init failed")
    }
  }
  defer runtime.destroy()
  let ctx = runtime.context()
  let facts = ctx.facts()
  println(
    "android-gpu-device: backend=" +
    facts.backend +
    " desc=" +
    facts.adapter_info.description,
  )
  let summary = @conf.run_conformance_blocking(ctx, canvas_nodes=[1, 2], on_resize=fn(
    id,
    w,
    h,
  ) {
    host.resize(id, w, h)
  })
  println("android-native: " + summary.to_json_string())
  if !summary.is_ok() || summary.passed != 16 || summary.failed != 0 {
    abort("android-e2e conformance failed: " + summary.to_json_string())
  }
  println("android-e2e: ok (16/16)")
}
