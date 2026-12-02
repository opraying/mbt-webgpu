///|
/// Standalone macOS AppKit window rendering live WebGPU WGSL scenes (including
/// a real GPU compute particle simulation) directly onto a `CAMetalLayer` via
/// `opraying/webgpu/WebGPUNative.WgpuRuntime`, with a live GPU telemetry HUD.

///|
fn[T] expect(value : T?, what : String) -> T {
  match value {
    Some(x) => x
    None => abort("missing \{what}")
  }
}

///|
fn ns(text : String) -> @Foundation.NSString {
  @Foundation.NSString::of(text)
}

///|
fn uptime() -> Double {
  @Foundation.NSProcessInfo::process_info().system_uptime()
}

///|
fn parse_nonneg_int(text : String) -> Int32? {
  if text.length() == 0 {
    return None
  }
  let mut n = 0
  for c in text {
    let d = c.to_int() - '0'.to_int()
    if d < 0 || d > 9 {
      return None
    }
    n = n * 10 + d
  }
  Some(n)
}

///|
struct LaunchOpts {
  frames : Int32
  initial_scene : Int32
  multi_view : Bool
}

///|
fn parse_launch_opts() -> LaunchOpts {
  let mut frames = match @env.get_env_var("WEBGPU_WINDOW_FRAMES") {
    Some(s) => parse_nonneg_int(s).unwrap_or(0)
    None => 0
  }
  let mut initial_scene = 0
  let mut multi_view = false
  let args = @env.args()
  let mut i = 1
  while i < args.length() {
    if args[i] == "--frames" && i + 1 < args.length() {
      i += 1
      frames = parse_nonneg_int(args[i]).unwrap_or(frames)
    } else if args[i] == "--scene" && i + 1 < args.length() {
      i += 1
      initial_scene = parse_nonneg_int(args[i]).unwrap_or(0)
    } else if args[i] == "--multi-view" {
      multi_view = true
    }
    i += 1
  }
  { frames, initial_scene, multi_view, }
}

///|
const PIN_TOP : UInt64 = 8UL

///|
const PIN_BOTTOM : UInt64 = 32UL

///|
const STRETCH_WH : UInt64 = 18UL

///|
const STRETCH_H : UInt64 = 16UL

///|
fn place(
  view : @AppKit.NSView,
  frame : @CoreFoundation.CGRect,
  mask : UInt64,
) -> Unit {
  view.set_translates_autoresizing_mask_into_constraints(true)
  view.set_frame(frame)
  view.set_autoresizing_mask(
    @Objc2Runtime.Bitflags::new(mask.reinterpret_as_int64()),
  )
}

///|
fn wake_app() -> Unit {
  let app = @AppKit.ns_app()
  match
    @AppKit.NSEvent::other_event_with_type(
      @AppKit.NSEventTypeApplicationDefined,
      location=@CoreFoundation.CGPoint::new(0.0, 0.0),
      modifier_flags=@Objc2Runtime.Bitflags::new(0L),
      timestamp=0.0,
      window_number=0L,
      context=None,
      subtype=0,
      data1=0L,
      data2=0L,
    ) {
    Some(event) => app.post_event(event, at_start=true)
    None => ()
  }
}

///|
fn stop_app() -> Unit {
  @AppKit.ns_app().stop()
  wake_app()
}

///|
fn install_menu(app : @AppKit.NSApplication) -> @AppKit.NSMenu {
  let bar = @AppKit.NSMenu::new()
  let app_item = @AppKit.NSMenuItem::new()
  bar.add_item(app_item)
  let menu = @AppKit.NSMenu::new()
  let quit = @AppKit.NSMenuItem::alloc().init_with_title(
    ns("Quit WebGPU Showcase"),
    action=Some(@Objc2Runtime.sel_register(b"terminate:")),
    key_equivalent=ns("q"),
  )
  menu.add_item(quit)
  app_item.set_submenu(Some(menu))
  app.set_main_menu(Some(bar))
  bar
}

///|
struct MacDemo {
  renderer : @showcase.ShowcaseRenderer
  window : @AppKit.NSWindow
  metal_view : @AppKit.NSView
  hud_label : @AppKit.NSTextField
  budget : Int32
  ticks : Ref[Int32]
  timer : Ref[@Foundation.NSTimer?]
}

///|
fn refresh_hud(demo : MacDemo) -> Unit {
  let text = demo.renderer.hud_summary("macOS AppKit")
  demo.hud_label.as_nscontrol().set_string_value(ns(text))
}

///|
fn layout_metal_layers(demo : MacDemo) -> Unit {
  let bounds = demo.metal_view.bounds()
  let w = bounds.size.width
  let h = bounds.size.height
  if demo.renderer.is_multi_view() {
    let hw = w / 2.0
    let hh = h / 2.0
    let gap = 2.0
    demo.renderer
    .layer_at(1)
    .as_calayer()
    .set_frame(@CoreFoundation.CGRect::new(0.0, hh + gap, hw - gap, hh - gap))
    demo.renderer
    .layer_at(2)
    .as_calayer()
    .set_frame(
      @CoreFoundation.CGRect::new(hw + gap, hh + gap, hw - gap, hh - gap),
    )
    demo.renderer
    .layer_at(3)
    .as_calayer()
    .set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, hw - gap, hh - gap))
    demo.renderer
    .layer_at(4)
    .as_calayer()
    .set_frame(@CoreFoundation.CGRect::new(hw + gap, 0.0, hw - gap, hh - gap))
    for id = 1; id <= 4; id = id + 1 {
      demo.renderer.layer_at(id).as_calayer().set_hidden(false)
    }
  } else {
    demo.renderer
    .layer_at(1)
    .as_calayer()
    .set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, w, h))
    demo.renderer.layer_at(1).as_calayer().set_hidden(false)
    for id = 2; id <= 4; id = id + 1 {
      demo.renderer.layer_at(id).as_calayer().set_hidden(true)
    }
  }
}

///|
fn on_tick(demo : MacDemo) -> Unit {
  demo.ticks.val += 1
  layout_metal_layers(demo)
  let bounds = demo.metal_view.bounds()
  let scale = {
    let s = demo.window.backing_scale_factor()
    if s > 0.0 {
      s
    } else {
      2.0
    }
  }
  demo.renderer.render_frame(
    uptime(),
    bounds.size.width,
    bounds.size.height,
    scale,
  )
  if demo.ticks.val <= 2 || demo.ticks.val % 15 == 0 {
    refresh_hud(demo)
  }
  if demo.budget > 0 && demo.renderer.total_frames() >= demo.budget {
    println("macos-window: " + demo.renderer.one_line_status())
    stop_app()
  }
}

///|
fn make_controller(demo : MacDemo) -> @Foundation.NSObject {
  let decl = @Objc2Runtime.ClassDecl::new("MbtWebGpuMacController")
    .action("tick:", fn(_me, _sender) { on_tick(demo) })
    .action("selectScene0:", fn(_me, _sender) {
      demo.renderer.set_scene(0)
      refresh_hud(demo)
    })
    .action("selectScene1:", fn(_me, _sender) {
      demo.renderer.set_scene(1)
      refresh_hud(demo)
    })
    .action("selectScene2:", fn(_me, _sender) {
      demo.renderer.set_scene(2)
      refresh_hud(demo)
    })
    .action("speedChanged:", fn(_me, sender) {
      match sender {
        Some(obj) => {
          let v = @AppKit.NSControl::from_object(obj).double_value()
          demo.renderer.set_speed(v)
          refresh_hud(demo)
        }
        None => ()
      }
    })
    .action("animateChanged:", fn(_me, sender) {
      match sender {
        Some(obj) => {
          let on = @AppKit.NSButton::from_object(obj).state() == 1L
          demo.renderer.set_animate(on)
          refresh_hud(demo)
        }
        None => ()
      }
    })
    .action("toggleMultiView:", fn(_me, _sender) {
      ignore(demo.renderer.toggle_multi_view())
      layout_metal_layers(demo)
      refresh_hud(demo)
    })
    .action("resetTime:", fn(_me, _sender) {
      demo.renderer.reset_time()
      refresh_hud(demo)
    })
    |> @AppKit.NSWindowDelegate::on_window_will_close(fn(_me, _note) {
      stop_app()
    })
    |> @AppKit.NSApplicationDelegate::on_application_did_finish_launching(fn(
      _me,
      _note,
    ) {
      @AppKit.ns_app().activate_ignoring_other_apps(true)
    })
  @Foundation.NSObject::from_object(expect(decl.instance(), "controller"))
}

///|
fn schedule_tick(controller : @Objc2Runtime.Object) -> @Foundation.NSTimer {
  let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_target(
    1.0 / 60.0,
    @Foundation.NSObject::from_object(controller),
    selector=@Objc2Runtime.sel_register(b"tick:"),
    user_info=None,
    repeats=true,
  )
  let rl = @Foundation.NSRunLoop::main_run_loop()
  match @Foundation.NSRunLoop::common_modes() {
    Some(mode) => rl.add_timer(timer, for_mode=mode)
    None => ()
  }
  wake_app()
  timer
}

///|
fn main {
  let opts = parse_launch_opts()
  let app = @AppKit.ns_app()
  ignore(
    app.set_activation_policy(@AppKit.NSApplicationActivationPolicy::regular()),
  )
  let _menu = install_menu(app)

  let root_w = 1040.0
  let root_h = 660.0
  let side_w = 340.0
  let style = @AppKit.NSWindowStyleMask::titled() |
    @AppKit.NSWindowStyleMask::closable() |
    @AppKit.NSWindowStyleMask::miniaturizable() |
    @AppKit.NSWindowStyleMask::resizable()
  let win = @AppKit.NSWindow::buffered_rect(
    @CoreFoundation.CGRect::new(120.0, 120.0, root_w, root_h),
    style,
  )
  win.set_title("mbt-webgpu — macOS Metal Live GPU Showcase")
  win.set_content_min_size(@CoreFoundation.CGSize::new(820.0, 520.0))

  let scale = {
    let s = win.backing_scale_factor()
    if s > 0.0 {
      s
    } else {
      2.0
    }
  }
  let view_w = root_w - side_w
  let renderer = @showcase.ShowcaseRenderer::new(
    (view_w * scale).to_int().reinterpret_as_uint(),
    (root_h * scale).to_int().reinterpret_as_uint(),
    scale~,
  )
  renderer.set_scene(opts.initial_scene)
  renderer.set_multi_view(opts.multi_view)
  // Secondary layers disable independent displaySync on macOS so 4 simultaneous
  // CAMetalLayers never serialize 4x VSync waits on the main thread.
  for id = 2; id <= 4; id = id + 1 {
    renderer.layer_at(id).set_display_sync_enabled(false)
  }

  let content = expect(win.content_view(), "contentView")
  let bounds = content.bounds()
  let cw = bounds.size.width
  let ch = bounds.size.height
  let rect = fn(x, y, w, h) { @CoreFoundation.CGRect::new(x, y, w, h) }

  let sidebar = @AppKit.NSView::with_frame(rect(0.0, 0.0, side_w, ch))
  place(sidebar, rect(0.0, 0.0, side_w, ch), STRETCH_H)

  let pad = 16.0
  let iw = side_w - pad * 2.0

  let title = @AppKit.NSTextField::label("mbt-webgpu")
  title
  .as_nscontrol()
  .set_font(Some(@AppKit.NSFont::system_font_of_size_weight(20.0, 0.4)))
  place(title.as_nsview(), rect(pad, ch - 44.0, iw, 28.0), PIN_TOP)

  let subtitle = @AppKit.NSTextField::label(
    "Standalone Native WebGPU · Metal :direct",
  )
  subtitle
  .as_nscontrol()
  .set_font(Some(@AppKit.NSFont::system_font_of_size(12.0)))
  subtitle.set_text_color(Some(@AppKit.NSColor::secondary_label_color()))
  place(subtitle.as_nsview(), rect(pad, ch - 66.0, iw, 18.0), PIN_TOP)

  let hud_label = @AppKit.NSTextField::label(
    renderer.hud_summary("macOS AppKit"),
  )
  hud_label
  .as_nscontrol()
  .set_font(
    Some(@AppKit.NSFont::monospaced_system_font_of_size(11.0, weight=0.0)),
  )
  place(hud_label.as_nsview(), rect(pad, ch - 270.0, iw, 192.0), PIN_TOP)

  let scenes_hdr = @AppKit.NSTextField::label("WGSL Scenes")
  scenes_hdr
  .as_nscontrol()
  .set_font(Some(@AppKit.NSFont::system_font_of_size_weight(12.0, 0.3)))
  place(scenes_hdr.as_nsview(), rect(pad, ch - 302.0, iw, 18.0), PIN_TOP)

  let btn0 = @AppKit.NSButton::button_with_title(
    ns("1 · Compute Particle Vortex"),
    action=@Objc2Runtime.sel_register(b"selectScene0:"),
  )
  btn0.set_bezel_style(@AppKit.NSBezelStyleRounded)
  place(btn0.as_nsview(), rect(pad, ch - 338.0, iw, 30.0), PIN_TOP)

  let btn1 = @AppKit.NSButton::button_with_title(
    ns("2 · Raymarched SDF Crystal"),
    action=@Objc2Runtime.sel_register(b"selectScene1:"),
  )
  btn1.set_bezel_style(@AppKit.NSBezelStyleRounded)
  place(btn1.as_nsview(), rect(pad, ch - 374.0, iw, 30.0), PIN_TOP)

  let btn2 = @AppKit.NSButton::button_with_title(
    ns("3 · Neon Wave Prism"),
    action=@Objc2Runtime.sel_register(b"selectScene2:"),
  )
  btn2.set_bezel_style(@AppKit.NSBezelStyleRounded)
  place(btn2.as_nsview(), rect(pad, ch - 410.0, iw, 30.0), PIN_TOP)

  let btn_mv = @AppKit.NSButton::button_with_title(
    ns("4x Multi-GPU Grid (Toggle)"),
    action=@Objc2Runtime.sel_register(b"toggleMultiView:"),
  )
  btn_mv.set_bezel_style(@AppKit.NSBezelStyleRounded)
  place(btn_mv.as_nsview(), rect(pad, ch - 446.0, iw, 30.0), PIN_TOP)

  let speed_lbl = @AppKit.NSTextField::label("Speed")
  speed_lbl
  .as_nscontrol()
  .set_font(Some(@AppKit.NSFont::system_font_of_size(12.0)))
  place(speed_lbl.as_nsview(), rect(pad, 114.0, iw, 16.0), PIN_BOTTOM)

  let slider = @AppKit.NSSlider::slider_with_value(
    1.0,
    min_value=0.2,
    max_value=3.0,
    action=@Objc2Runtime.sel_register(b"speedChanged:"),
  )
  slider.as_nscontrol().set_continuous(true)
  place(slider.as_nsview(), rect(pad, 88.0, iw, 24.0), PIN_BOTTOM)

  let animate = @AppKit.NSButton::checkbox_with_title(
    ns("Animate"),
    action=@Objc2Runtime.sel_register(b"animateChanged:"),
  )
  animate.set_state(1L)
  place(animate.as_nsview(), rect(pad, 58.0, iw, 22.0), PIN_BOTTOM)

  let reset = @AppKit.NSButton::button_with_title(
    ns("Reset Simulation"),
    action=@Objc2Runtime.sel_register(b"resetTime:"),
  )
  reset.set_bezel_style(@AppKit.NSBezelStyleRounded)
  place(reset.as_nsview(), rect(pad, 18.0, iw, 30.0), PIN_BOTTOM)

  sidebar.add_subview(title.as_nsview())
  sidebar.add_subview(subtitle.as_nsview())
  sidebar.add_subview(hud_label.as_nsview())
  sidebar.add_subview(scenes_hdr.as_nsview())
  sidebar.add_subview(btn0.as_nsview())
  sidebar.add_subview(btn1.as_nsview())
  sidebar.add_subview(btn2.as_nsview())
  sidebar.add_subview(btn_mv.as_nsview())
  sidebar.add_subview(speed_lbl.as_nsview())
  sidebar.add_subview(slider.as_nsview())
  sidebar.add_subview(animate.as_nsview())
  sidebar.add_subview(reset.as_nsview())

  let metal_view = @AppKit.NSView::with_frame(
    rect(side_w, 0.0, cw - side_w, ch),
  )
  place(metal_view, rect(side_w, 0.0, cw - side_w, ch), STRETCH_WH)
  metal_view.set_wants_layer(true)
  metal_view.set_layer_contents_redraw_policy(
    @AppKit.NSViewLayerContentsRedrawNever,
  )
  match metal_view.layer() {
    Some(root_layer) =>
      for id = 1; id <= 4; id = id + 1 {
        root_layer.add_sublayer(renderer.layer_at(id).as_calayer())
      }
    None => ()
  }

  content.add_subview(sidebar)
  content.add_subview(metal_view)

  let demo : MacDemo = {
    renderer,
    window: win,
    metal_view,
    hud_label,
    budget: opts.frames,
    ticks: { val: 0, },
    timer: { val: None, },
  }
  let controller = make_controller(demo)
  let obj = controller.as_object()
  win.set_delegate(Some(@AppKit.NSWindowDelegate::from_object(obj)))
  app.set_delegate(Some(@AppKit.NSApplicationDelegate::from_object(obj)))
  let target = Some(controller)
  btn0.as_nscontrol().set_target(target)
  btn1.as_nscontrol().set_target(target)
  btn2.as_nscontrol().set_target(target)
  btn_mv.as_nscontrol().set_target(target)
  slider.as_nscontrol().set_target(target)
  animate.as_nscontrol().set_target(target)
  reset.as_nscontrol().set_target(target)
  layout_metal_layers(demo)

  win.make_key_and_order_front()
  @Dispatch.DispatchQueue::async_main(fn() {
    demo.timer.val = Some(schedule_tick(controller.as_object()))
  })
  app.run()
  match demo.timer.val {
    Some(t) => t.invalidate()
    None => ()
  }
  demo.renderer.destroy()
  ignore(_menu)
  ignore(controller)
}
