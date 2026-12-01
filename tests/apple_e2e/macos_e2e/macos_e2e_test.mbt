///|
/// macOS-specific E2E tests:
/// 1. Native AppKit `NSWindow` + layer-hosting `NSView` + `CAMetalLayer` -> `WgpuRuntime` (`:direct`).
/// 2. Native WebKit `WKWebView` executing the compiled `--target js` MoonBit
///    `WebGpuExecutor` bundle against real Apple WebKit `navigator.gpu` -> Metal.

///|
test "macOS AppKit NSWindow + NSView + CAMetalLayer runs full 17/17 W3C conformance" {
  let app = @AppKit.ns_app()
  let _ = app.set_activation_policy(
    @AppKit.NSApplicationActivationPolicyProhibited,
  )
  let host = @apple.MetalLayerHost::new([(1, 16U, 16U), (2, 16U, 16U)])
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, 64.0, 64.0)
  let win = @AppKit.NSWindow::buffered_rect(
    rect,
    @AppKit.NSWindowStyleMask::borderless(),
  )
  win.set_alpha_value(0.0)
  win.set_ignores_mouse_events(true)
  let root_view = @AppKit.NSView::with_frame(rect)
  root_view.set_wants_layer(true)
  let v1 = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(0.0, 0.0, 32.0, 32.0),
  )
  let v2 = @AppKit.NSView::with_frame(
    @CoreFoundation.CGRect::new(32.0, 0.0, 32.0, 32.0),
  )
  v1.set_wants_layer(true)
  v2.set_wants_layer(true)
  match host.layer_of(1) {
    Some(l1) => v1.set_layer(Some(l1.as_calayer()))
    None => fail("missing layer 1")
  }
  match host.layer_of(2) {
    Some(l2) => v2.set_layer(Some(l2.as_calayer()))
    None => fail("missing layer 2")
  }
  root_view.add_subview(v1)
  root_view.add_subview(v2)
  win.set_view(view=root_view)
  win.order_front_regardless()
  @AppKit.pump_main_run_loop_once()

  let runtime = @native.WgpuRuntime::new(host)
  defer {
    runtime.destroy()
    win.close()
  }
  let ctx = runtime.context()
  let summary = @conf.run_conformance_blocking(ctx, canvas_nodes=[1, 2], on_resize=fn(
    id,
    w,
    h,
  ) {
    host.resize(id, w, h)
    @AppKit.pump_main_run_loop_once()
  })
  println("macos-appkit-nswindow: " + summary.to_json_string())
  if !summary.is_ok() {
    fail(
      "macOS AppKit NSWindow conformance failed: " + summary.to_json_string(),
    )
  }
  assert_eq(summary.passed, 17)
  assert_eq(summary.failed, 0)
}

///|
test "macOS WKWebView runs compiled --target js WebGpuExecutor 17/17 W3C conformance on Metal" {
  let bundle_path = match @env.get_env_var("MBT_WEBGPU_JS_BUNDLE") {
    Some(p) if p.length() > 0 => p
    _ =>
      fail(
        "MBT_WEBGPU_JS_BUNDLE env var must point to compiled js_e2e_client.js",
      )
  }
  let js_src = @Foundation.NSString::string_with_contents_of_file_encoding(
    bundle_path,
    @Foundation.NSUTF8StringEncoding,
  )
  @Objc2Runtime.run_async(async fn() {
    let cfg = @WebKit.WKWebViewConfiguration::non_persistent(
      application_name="mbt-webgpu-e2e",
      allows_content_javascript=true,
    )
    let _ = cfg.add_user_script(js_src, at_end=true)
    let view = match
      @WebKit.WKWebView::with_frame(
        @CoreFoundation.CGRect::new(0.0, 0.0, 128.0, 128.0),
        configuration=cfg,
      ) {
      Some(v) => v
      None => fail("WKWebView::with_frame returned None")
    }
    let _ = view.load_html(
      "<!doctype html><html><body><canvas id=\"gpu-canvas-1\" width=\"16\" height=\"16\"></canvas><canvas id=\"gpu-canvas-2\" width=\"16\" height=\"16\"></canvas></body></html>",
      base_url="https://localhost/",
    )
    // Wait until document + injected MoonBit JS bundle has installed __mbtWebgpuRunE2E.
    let mut ready = false
    for _i = 0; _i < 100 && !ready; _i = _i + 1 {
      @Objc2Runtime.pump_main_run_loop_ms(30)
      let probe = view.evaluate_js_string_async(
        "typeof globalThis.__mbtWebgpuRunE2E",
      ) catch {
        _ => None
      }
      if probe == Some("function") {
        ready = true
      }
    }
    assert_true(ready)
    let res_obj = view.call_async_java_script_async(
      "return await globalThis.__mbtWebgpuRunE2E();",
      arguments=None,
      in_frame=None,
      in_content_world=@WebKit.WKContentWorld::page_world(),
    )
    let json_str = match res_obj {
      Some(obj) =>
        @Foundation.NSString::from_object(obj.as_object()).to_string()
      None => fail("WKWebView __mbtWebgpuRunE2E returned None")
    }
    println("macos-wkwebview-js: " + json_str)
    let parsed = @json.parse(json_str)
    match parsed {
      Object(map) => {
        assert_eq(map.get("ok"), Some(Json::boolean(true)))
        assert_eq(map.get("backend"), Some(Json::string("webgpu")))
        assert_eq(map.get("passed"), Some(Json::number(17.0)))
        assert_eq(map.get("failed"), Some(Json::number(0.0)))
      }
      _ => fail("unexpected WKWebView JSON: " + json_str)
    }
  })
}
