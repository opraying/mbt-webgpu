///|
/// - **Overlay**: sum-view
/// Native handle a WebGPU surface is created from, for a
/// `ViewKind::GpuSurface`
#derive(Eq, Debug)
pub(all) enum GpuSurfaceSource {
  MetalLayer(UInt64) // CAMetalLayer*
  AndroidNativeWindow(UInt64) // ANativeWindow*
  WindowsHwnd(UInt64, UInt64) // HINSTANCE, HWND
  WaylandSurface(UInt64, UInt64) // wl_display*, wl_surface*
  XlibWindow(UInt64, UInt64) // Display*, Window
  WindowsSwapChainPanel(UInt64) // ISwapChainPanelNative* (WinUI 3, DX12)
  Readback // host takes RGBA8 premultiplied pixels
  WebCanvas // browser owns WebGPU
}

///|
/// Platform side of a `GpuSurface` view, implemented by each backend host.
pub(open) trait GpuSurfaceHost {
  fn gpu_surface_source(Self, id : Int32) -> GpuSurfaceSource?
  /// Physical pixel size of the laid-out view.
  fn gpu_surface_size(Self, id : Int32) -> (Int32, Int32)
  fn present_readback(
    Self,
    id : Int32,
    width : Int32,
    height : Int32,
    rgba : Bytes,
  ) -> Unit
}
