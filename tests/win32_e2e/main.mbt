///|
/// Windows 11 Native E2E runner: real `opraying/win32` `Winuser::WindowClass` +
/// `Winuser::Window` (`HWND`) + `Libloaderapi::get_module_handle` (`HINSTANCE`)
/// wired into `WgpuRuntime` (`GpuSurfaceSource::WindowsHwnd`) running all 16/16
/// W3C WebGPU conformance suites on real D3D12 hardware.

///|
#cfg(platform="windows")
struct Win32HwndHost {
  cls : @Winuser.WindowClass
  hinstance : UInt64
  windows : Map[Int32, @Winuser.Window]
  sizes : Map[Int32, (Int32, Int32)]
}

///|
#cfg(platform="windows")
fn Win32HwndHost::new(
  nodes : ArrayView[(Int32, UInt32, UInt32)],
) -> Win32HwndHost raise @Win32Runtime.Win32Failure {
  let cls = @Winuser.WindowClass::register("MbtWebGpuWin32E2EClass", fn(
    _hwnd,
    _msg,
    _wparam,
    _lparam,
  ) {
    @Win32Runtime.WNDPROC_DEFAULT
  })
  let hinstance = @Libloaderapi.get_module_handle()
  let windows : Map[Int32, @Winuser.Window] = Map([])
  let sizes : Map[Int32, (Int32, Int32)] = Map([])
  for entry in nodes {
    let (id, w, h) = entry
    let wi = w.reinterpret_as_int()
    let hi = h.reinterpret_as_int()
    let win = @Winuser.Window::new(
      cls,
      "mbt-webgpu-e2e-\{id}",
      rect=@Win32Runtime.Rect::new(0, 0, wi, hi),
    )
    windows[id] = win
    sizes[id] = (wi, hi)
  }
  let _ = @Winuser.pump_messages()
  { cls, hinstance, windows, sizes, }
}

///|
#cfg(platform="windows")
fn Win32HwndHost::resize(
  self : Win32HwndHost,
  id : Int32,
  w : UInt32,
  h : UInt32,
) -> Unit {
  let wi = w.reinterpret_as_int()
  let hi = h.reinterpret_as_int()
  self.sizes[id] = (wi, hi)
  match self.windows.get(id) {
    Some(win) => {
      win.set_bounds(@Win32Runtime.Rect::new(0, 0, wi, hi)) catch {
        _ => ()
      }
      let _ = @Winuser.pump_messages()
    }
    None => ()
  }
}

///|
#cfg(platform="windows")
fn Win32HwndHost::destroy(self : Win32HwndHost) -> Unit {
  for _, win in self.windows {
    win.close() catch {
      _ => ()
    }
  }
  self.windows.clear()
  let _ = @Winuser.pump_messages()
  self.cls.unregister() catch {
    _ => ()
  }
}

///|
#cfg(platform="windows")
impl @gpu.GpuSurfaceHost for Win32HwndHost with fn gpu_surface_source(self, id) {
  match self.windows.get(id) {
    Some(win) => {
      let hwnd = win.hwnd()
      if hwnd != 0UL {
        Some(@gpu.GpuSurfaceSource::WindowsHwnd(self.hinstance, hwnd))
      } else {
        None
      }
    }
    None => None
  }
}

///|
#cfg(platform="windows")
impl @gpu.GpuSurfaceHost for Win32HwndHost with fn gpu_surface_size(self, id) {
  self.sizes.get(id).unwrap_or((0, 0))
}

///|
#cfg(platform="windows")
impl @gpu.GpuSurfaceHost for Win32HwndHost with fn present_readback(
  _self,
  _id,
  _width,
  _height,
  _rgba,
) {
  ()
}

///|
#cfg(platform="windows")
fn run_for_backend(want_backend : String, test_hwnd~ : Bool) -> Unit {
  let host = Win32HwndHost::new([(1, 16U, 16U), (2, 16U, 16U)]) catch {
    err => {
      println("win32-e2e error creating HWND host: \{err}")
      abort("win32-e2e host init failed")
    }
  }
  defer host.destroy()
  let runtime = @native.WgpuRuntime::new(host, backend=want_backend) catch {
    @gpu.GpuError::GpuError(msg) => {
      println("win32-e2e error creating WgpuRuntime(\{want_backend}): " + msg)
      abort("win32-e2e WgpuRuntime::new failed: " + msg)
    }
    _ => abort("win32-e2e WgpuRuntime::new failed")
  }
  defer runtime.destroy()
  let ctx = runtime.context()
  let facts = ctx.facts()
  println(
    "win32-device: backend=" +
    facts.backend +
    " desc=" +
    facts.adapter_info.description,
  )
  if facts.backend != want_backend {
    abort(
      "win32-e2e expected backend " + want_backend + ", got " + facts.backend,
    )
  }
  let nodes : Array[Int32] = if test_hwnd { [1, 2] } else { [] }
  let summary = @conf.run_conformance_blocking(ctx, canvas_nodes=nodes, on_resize=fn(
    id,
    w,
    h,
  ) {
    host.resize(id, w, h)
  })
  println("win32-native-\{want_backend}: " + summary.to_json_string())
  if !summary.is_ok() || summary.passed != 16 || summary.failed != 0 {
    abort("win32-e2e conformance failed: " + summary.to_json_string())
  }

  if test_hwnd {
    // Explicitly verify direct HWND swapchain path (":direct").
    let dev = ctx.device()
    host.resize(1, 32U, 32U)
    let c = dev.get_canvas_context(
      1,
      width=32U,
      height=32U,
      format=@gpu.TextureFormat::BGRA8Unorm,
    ) catch {
      @gpu.GpuError::GpuError(msg) =>
        abort("win32-e2e get_canvas_context failed: " + msg)
    }
    let paths = runtime.region_paths()
    println("win32-region-paths(\{want_backend}): " + paths.join(","))
    if paths.length() != 1 || !paths[0].contains(":direct") {
      abort(
        "win32-e2e expected :direct HWND swapchain path, got " + paths.join(","),
      )
    }
    c.unconfigure()
    println("win32-e2e(\{want_backend}): ok (16/16 + :direct HWND swapchain)")
  } else {
    println("win32-e2e(\{want_backend}): ok (16/16)")
  }
}

///|
#cfg(platform="windows")
fn run_windows_e2e() -> Unit {
  // Vulkan exercises real Winuser HWND :direct swapchain even over headless SSH.
  run_for_backend("vulkan", test_hwnd=true)
  // DX12 exercises all 16/16 W3C GPU conformance suites on native Direct3D 12
  // (DXGI flip-model HWND swapchains require an interactive DWM session).
  run_for_backend("dx12", test_hwnd=false)
}

///|
#cfg(not(platform="windows"))
fn run_windows_e2e() -> Unit {
  let _ = fn(_ : @gpu.GpuContext) { () }
  let _ = fn(_ : @native.WgpuRuntime) { () }
  let _ = fn(_ : @conf.ConformanceSummary) { () }
  let _ = @Win32Runtime.WNDPROC_DEFAULT
  let _ = @Winuser.pump_messages
  let _ = fn() raise { @Libloaderapi.get_module_handle() }
  println("win32-e2e: skipped on non-windows host")
}

///|
fn main {
  run_windows_e2e()
}
