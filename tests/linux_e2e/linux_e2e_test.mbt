///|
/// Linux Desktop E2E test: real `opraying/linux` GTK4 top-level windows backed
/// by `GdkX11` (`XlibWindow`) or `GdkWayland` (`WaylandSurface`) running all
/// 17/17 W3C WebGPU conformance suites against real Vulkan (Mesa Lavapipe or
/// hardware GPU) via `WgpuRuntime`.

///|
struct LinuxGtkHost {
  windows : Map[Int32, @Gtk.Window]
  sizes : Map[Int32, (Int32, Int32)]
}

///|
fn LinuxGtkHost::new(
  nodes : ArrayView[(Int32, UInt32, UInt32)],
) -> LinuxGtkHost {
  let windows : Map[Int32, @Gtk.Window] = Map([])
  let sizes : Map[Int32, (Int32, Int32)] = Map([])
  for entry in nodes {
    let (id, w, h) = entry
    let wi = w.reinterpret_as_int()
    let hi = h.reinterpret_as_int()
    let win = @Gtk.Window::new()
    win.set_default_size(wi, hi)
    win.present()
    windows[id] = win
    sizes[id] = (wi, hi)
  }
  for _i = 0; _i < 16; _i = _i + 1 {
    let _ = @LinuxRuntime.main_iterate_pending()
  }
  { windows, sizes, }
}

///|
fn LinuxGtkHost::resize(
  self : LinuxGtkHost,
  id : Int32,
  w : UInt32,
  h : UInt32,
) -> Unit {
  let wi = w.reinterpret_as_int()
  let hi = h.reinterpret_as_int()
  self.sizes[id] = (wi, hi)
  match self.windows.get(id) {
    Some(win) => {
      win.set_default_size(wi, hi)
      for _i = 0; _i < 4; _i = _i + 1 {
        let _ = @LinuxRuntime.main_iterate_pending()
      }
    }
    None => ()
  }
}

///|
fn LinuxGtkHost::destroy(self : LinuxGtkHost) -> Unit {
  for _, win in self.windows {
    win.destroy()
  }
  self.windows.clear()
  let _ = @LinuxRuntime.main_iterate_pending()
}

///|
impl @gpu.GpuSurfaceHost for LinuxGtkHost with fn gpu_surface_source(self, id) {
  guard self.windows.get(id) is Some(win) else { return None }
  guard win.surface() is Some(surf) else { return None }
  let disp = surf.display()
  if @GdkX11.X11Surface::cast(surf) is Some(x11_surf) &&
    @GdkX11.X11Display::cast(disp) is Some(x11_disp) {
    let xdisp = @GdkX11.display_get_xdisplay(x11_disp)
    let xid = @GdkX11.surface_get_xid(x11_surf)
    if xdisp != 0UL && xid != 0UL {
      return Some(@gpu.GpuSurfaceSource::XlibWindow(xdisp, xid))
    }
  }
  if @GdkWayland.WaylandSurface::cast(surf) is Some(wl_surf) &&
    @GdkWayland.WaylandDisplay::cast(disp) is Some(wl_disp) {
    let wdisp = @GdkWayland.display_get_wl_display(wl_disp)
    let wsurf = @GdkWayland.surface_get_wl_surface(wl_surf)
    if wdisp != 0UL && wsurf != 0UL {
      return Some(@gpu.GpuSurfaceSource::WaylandSurface(wdisp, wsurf))
    }
  }
  None
}

///|
impl @gpu.GpuSurfaceHost for LinuxGtkHost with fn gpu_surface_size(self, id) {
  self.sizes.get(id).unwrap_or((0, 0))
}

///|
impl @gpu.GpuSurfaceHost for LinuxGtkHost with fn present_readback(
  _self,
  _id,
  _width,
  _height,
  _rgba,
) {
  ()
}

///|
test "Linux GTK4 + Xlib/Wayland surface runs full 17/17 W3C WebGPU conformance on Vulkan" {
  assert_true(@Gtk.init_check())
  let host = LinuxGtkHost::new([(1, 16U, 16U), (2, 16U, 16U)])
  defer host.destroy()
  let runtime = @native.WgpuRuntime::new(host)
  defer runtime.destroy()
  let ctx = runtime.context()
  let facts = ctx.facts()
  println(
    "linux-vulkan-device: backend=" +
    facts.backend +
    " desc=" +
    facts.adapter_info.description,
  )
  assert_eq(facts.backend, "vulkan")

  let summary = @conf.run_conformance_blocking(ctx, canvas_nodes=[1, 2], on_resize=fn(
    id,
    w,
    h,
  ) {
    host.resize(id, w, h)
  })
  println("linux-gtk4-vulkan: " + summary.to_json_string())
  if !summary.is_ok() {
    fail("linux GTK4 Vulkan conformance failed: " + summary.to_json_string())
  }
  assert_eq(summary.passed, 17)
  assert_eq(summary.failed, 0)

  // Verify real native Xlib/Wayland Vulkan surface swapchain path (":direct" or ":copy", never ":readback"/":pending").
  let dev = ctx.device()
  host.resize(1, 32U, 32U)
  let c = dev.get_canvas_context(
    1,
    width=32U,
    height=32U,
    format=@gpu.TextureFormat::BGRA8Unorm,
  )
  let paths = runtime.region_paths()
  println("linux-region-paths: " + paths.join(","))
  assert_true(paths.length() == 1)
  assert_true(paths[0].contains(":direct") || paths[0].contains(":copy"))
  c.unconfigure()
}
