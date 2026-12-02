///|
/// Standalone iOS Simulator UIKit window rendering live WebGPU WGSL scenes
/// directly onto a `CAMetalLayer` via `opraying/webgpu/WebGPUNative.WgpuRuntime`,
/// with an on-screen GPU telemetry HUD and touch scene controls.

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
fn parse_headless_opts() -> (Int32, String, Bool) {
  let args = @env.args()
  let mut frames = 0
  let mut platform_kind = "ios"
  let mut multi_view = false
  let mut i = 1
  while i < args.length() {
    if args[i] == "--headless-frames" && i + 1 < args.length() {
      i += 1
      frames = parse_nonneg_int(args[i]).unwrap_or(20)
    } else if args[i] == "--visionos" {
      platform_kind = "visionos"
    } else if args[i] == "--tvos" {
      platform_kind = "tvos"
    } else if args[i] == "--multi-view" {
      multi_view = true
    }
    i += 1
  }
  (frames, platform_kind, multi_view)
}

///|
fn run_headless_smoke(
  frames : Int32,
  platform_kind : String,
  multi_view : Bool,
) -> Unit {
  let (w_px, h_px, pts_w, pts_h, scale, base_tag) = if platform_kind ==
    "visionos" {
    (2560U, 1440U, 1280.0, 720.0, 2.0, "visionos-headless")
  } else if platform_kind == "tvos" {
    (3840U, 2160U, 1920.0, 1080.0, 2.0, "tvos-headless")
  } else {
    (780U, 1688U, 260.0, 562.6667, 3.0, "ios-headless")
  }
  let tag = if multi_view { "\{base_tag}-4x" } else { base_tag }
  let renderer = @showcase.ShowcaseRenderer::new(w_px, h_px, scale~)
  defer renderer.destroy()
  renderer.set_multi_view(multi_view)
  let mut t = 0.0
  for i = 0; i < frames; i = i + 1 {
    if i == frames / 3 {
      renderer.set_scene(1)
    } else if i == frames * 2 / 3 {
      renderer.set_scene(2)
    }
    renderer.render_frame(t, pts_w, pts_h, scale)
    t += 1.0 / 60.0
  }
  println("\{tag}: " + renderer.one_line_status())
  if renderer.error_count() > 0 {
    abort("\{tag} smoke saw GPU errors: " + renderer.one_line_status())
  }
}

///|
struct IosLiveState {
  mut window : @UIKit.UIWindow?
  mut vc : @UIKit.UIViewController?
  mut timer : @Foundation.NSTimer?
  mut renderer : @showcase.ShowcaseRenderer?
  mut hud_label : @UIKit.UILabel?
  mut platform_label : String
  subs : Array[@Objc2Runtime.Subscription]
  mut ticks : Int32
}

///|
let live_state : IosLiveState = {
  window: None,
  vc: None,
  timer: None,
  renderer: None,
  hud_label: None,
  platform_label: "iOS Simulator UIKit",
  subs: [],
  ticks: 0,
}

///|
fn keep_ios_objects_alive() -> Unit {
  ignore(live_state.window)
  ignore(live_state.vc)
  ignore(live_state.timer)
}

///|
fn refresh_ios_hud() -> Unit {
  keep_ios_objects_alive()
  match (live_state.renderer, live_state.hud_label) {
    (Some(r), Some(lbl)) =>
      lbl.set_text_string(r.hud_summary(live_state.platform_label))
    _ => ()
  }
}

///|
fn build_ios_window(ws : @UIKit.UIWindowScene) -> Unit {
  if live_state.renderer is Some(_) {
    return
  }
  let bundle_id = @Foundation.NSBundle::main_bundle()
    .bundle_identifier()
    .unwrap_or("")
  let is_visionos = bundle_id.contains("visionos")
  let is_tvos = bundle_id.contains("tvos")
  let win = @UIKit.UIWindow::new_with_window_scene(ws)
  let (bw, bh, scale, platform_label, header_title) = if is_visionos {
    // Do NOT touch UIScreen on visionOS — UIScreen is unavailable on visionOS.
    let wb = win.as_uiview().bounds()
    let w = if wb.size.width > 1.0 { wb.size.width } else { 1280.0 }
    let h = if wb.size.height > 1.0 { wb.size.height } else { 720.0 }
    (
      w, h, 2.0, "visionOS Simulator (Vision Pro)", "mbt-webgpu · visionOS Live GPU",
    )
  } else if is_tvos {
    let screen = ws.screen()
    let bounds = screen.bounds()
    let w = if bounds.size.width > 1.0 { bounds.size.width } else { 1920.0 }
    let h = if bounds.size.height > 1.0 { bounds.size.height } else { 1080.0 }
    let s = {
      let raw = screen.scale()
      if raw > 0.0 {
        raw
      } else {
        2.0
      }
    }
    (w, h, s, "tvOS Simulator (Apple TV 4K)", "mbt-webgpu · Apple TV Live GPU")
  } else {
    let screen = ws.screen()
    let bounds = screen.bounds()
    let w = if bounds.size.width > 1.0 { bounds.size.width } else { 393.0 }
    let h = if bounds.size.height > 1.0 { bounds.size.height } else { 852.0 }
    let s = {
      let raw = screen.scale()
      if raw > 0.0 {
        raw
      } else {
        3.0
      }
    }
    (w, h, s, "iOS Simulator UIKit", "mbt-webgpu · iOS Live GPU")
  }
  live_state.platform_label = platform_label
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, bw, bh)
  win.as_uiview().set_frame(rect)

  let vc = @UIKit.UIViewController::new()
  let root_view = @UIKit.UIView::new_with_frame(rect)
  root_view.set_background_rgba(0.03, 0.04, 0.09, 1.0)

  let px_w = (bw * scale + 0.5).to_int().reinterpret_as_uint()
  let px_h = (bh * scale + 0.5).to_int().reinterpret_as_uint()
  let renderer = @showcase.ShowcaseRenderer::new(px_w, px_h, scale~)
  for id = 1; id <= 4; id = id + 1 {
    let l = renderer.layer_at(id).as_calayer()
    l.set_frame(rect)
    l.set_hidden(id > 1)
    root_view.layer().add_sublayer(l)
  }
  let layout_ios_layers = fn(cw : Double, ch : Double) {
    if renderer.is_multi_view() {
      let hw = cw / 2.0
      let hh = ch / 2.0
      let gap = 2.0
      renderer
      .layer_at(1)
      .as_calayer()
      .set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, hw - gap, hh - gap))
      renderer
      .layer_at(2)
      .as_calayer()
      .set_frame(@CoreFoundation.CGRect::new(hw + gap, 0.0, hw - gap, hh - gap))
      renderer
      .layer_at(3)
      .as_calayer()
      .set_frame(@CoreFoundation.CGRect::new(0.0, hh + gap, hw - gap, hh - gap))
      renderer
      .layer_at(4)
      .as_calayer()
      .set_frame(
        @CoreFoundation.CGRect::new(hw + gap, hh + gap, hw - gap, hh - gap),
      )
      for id = 1; id <= 4; id = id + 1 {
        renderer.layer_at(id).as_calayer().set_hidden(false)
      }
    } else {
      renderer
      .layer_at(1)
      .as_calayer()
      .set_frame(@CoreFoundation.CGRect::new(0.0, 0.0, cw, ch))
      renderer.layer_at(1).as_calayer().set_hidden(false)
      for id = 2; id <= 4; id = id + 1 {
        renderer.layer_at(id).as_calayer().set_hidden(true)
      }
    }
  }

  // Translucent dark HUD overlay card
  let (card_x, card_y, card_w, card_h, hdr_font, body_font, btn_h) = if is_tvos {
    (60.0, 54.0, 560.0, 264.0, 18.0, 13.5, 40.0)
  } else if is_visionos {
    let w = if bw > 500.0 { 440.0 } else { bw - 48.0 }
    (24.0, 24.0, w, 228.0, 15.0, 11.5, 34.0)
  } else {
    (16.0, 62.0, bw - 32.0, 228.0, 15.0, 11.5, 34.0)
  }
  let hud_card = @UIKit.UIView::new_with_frame(
    @CoreFoundation.CGRect::new(card_x, card_y, card_w, card_h),
  )
  hud_card.set_background_rgba(0.05, 0.07, 0.14, 0.80)
  hud_card.layer().set_corner_radius(16.0)

  match @UIKit.UILabel::with_text(header_title) {
    Some(hdr) => {
      hdr
      .as_uiview()
      .set_frame(
        @CoreFoundation.CGRect::new(16.0, 10.0, card_w - 32.0, hdr_font + 8.0),
      )
      match @UIKit.UIColor::white() {
        Some(c) => hdr.set_text_color(c)
        None => ()
      }
      match @UIKit.UIFont::bold_system(hdr_font) {
        Some(f) => hdr.set_font(f)
        None => ()
      }
      hud_card.add_subview(hdr.as_uiview())
    }
    None => ()
  }

  let body_y = if is_tvos { 38.0 } else { 34.0 }
  let body_h = card_h - body_y - btn_h - 18.0
  let hud_label = match
    @UIKit.UILabel::with_text(renderer.hud_summary(platform_label)) {
    Some(lbl) => {
      lbl
      .as_uiview()
      .set_frame(
        @CoreFoundation.CGRect::new(16.0, body_y, card_w - 32.0, body_h),
      )
      lbl.set_number_of_lines(0L)
      match @UIKit.UIColor::white() {
        Some(c) => lbl.set_text_color(c)
        None => ()
      }
      match @UIKit.UIFont::system(body_font) {
        Some(f) => lbl.set_font(f)
        None => ()
      }
      hud_card.add_subview(lbl.as_uiview())
      Some(lbl)
    }
    None => None
  }

  let btn_w = (card_w - 48.0) / 3.0
  let btn_y = card_h - btn_h - 12.0
  let normal_state : @Objc2Runtime.Bitflags[@UIKit.UIControlState] = @Objc2Runtime.Bitflags::new(
    0L,
  )
  let tv_primary : @Objc2Runtime.Bitflags[@UIKit.UIControlEvents] = @Objc2Runtime.Bitflags::new(
    1L << 13,
  )

  let next_btn = @UIKit.UIButton::new_with_frame(
    @CoreFoundation.CGRect::new(16.0, btn_y, btn_w, btn_h),
  )
  next_btn.as_uiview().set_background_rgba(0.16, 0.48, 0.96, 0.92)
  next_btn.as_uiview().layer().set_corner_radius(9.0)
  next_btn.set_title(
    title=@Foundation.NSString::of("Next"),
    for_state=normal_state,
  )
  match @UIKit.UIColor::white() {
    Some(c) => next_btn.set_title_color(color=c, for_state=normal_state)
    None => ()
  }
  let sub_next = if is_tvos {
    next_btn
    .as_uicontrol()
    .on_event(tv_primary, fn(_ctrl) {
      renderer.next_scene()
      refresh_ios_hud()
    })
  } else {
    next_btn.on_click(fn(_) {
      renderer.next_scene()
      refresh_ios_hud()
    })
  }
  live_state.subs.push(sub_next)
  hud_card.add_subview(next_btn.as_uiview())

  let mv_btn = @UIKit.UIButton::new_with_frame(
    @CoreFoundation.CGRect::new(24.0 + btn_w, btn_y, btn_w, btn_h),
  )
  mv_btn.as_uiview().set_background_rgba(0.14, 0.62, 0.52, 0.92)
  mv_btn.as_uiview().layer().set_corner_radius(9.0)
  mv_btn.set_title(
    title=@Foundation.NSString::of("4x Views"),
    for_state=normal_state,
  )
  match @UIKit.UIColor::white() {
    Some(c) => mv_btn.set_title_color(color=c, for_state=normal_state)
    None => ()
  }
  let sub_mv = if is_tvos {
    mv_btn
    .as_uicontrol()
    .on_event(tv_primary, fn(_ctrl) {
      let mv = renderer.toggle_multi_view()
      mv_btn.set_title(
        title=@Foundation.NSString::of(if mv { "1x View" } else { "4x Views" }),
        for_state=normal_state,
      )
      let cur = win.as_uiview().bounds()
      layout_ios_layers(cur.size.width, cur.size.height)
      refresh_ios_hud()
    })
  } else {
    mv_btn.on_click(fn(_) {
      let mv = renderer.toggle_multi_view()
      mv_btn.set_title(
        title=@Foundation.NSString::of(if mv { "1x View" } else { "4x Views" }),
        for_state=normal_state,
      )
      let cur = win.as_uiview().bounds()
      layout_ios_layers(cur.size.width, cur.size.height)
      refresh_ios_hud()
    })
  }
  live_state.subs.push(sub_mv)
  hud_card.add_subview(mv_btn.as_uiview())

  let pause_btn = @UIKit.UIButton::new_with_frame(
    @CoreFoundation.CGRect::new(32.0 + btn_w * 2.0, btn_y, btn_w, btn_h),
  )
  pause_btn.as_uiview().set_background_rgba(0.24, 0.28, 0.38, 0.92)
  pause_btn.as_uiview().layer().set_corner_radius(9.0)
  pause_btn.set_title(
    title=@Foundation.NSString::of("Pause"),
    for_state=normal_state,
  )
  match @UIKit.UIColor::white() {
    Some(c) => pause_btn.set_title_color(color=c, for_state=normal_state)
    None => ()
  }
  let sub_pause = if is_tvos {
    pause_btn
    .as_uicontrol()
    .on_event(tv_primary, fn(_ctrl) {
      ignore(renderer.toggle_animate())
      refresh_ios_hud()
    })
  } else {
    pause_btn.on_click(fn(_) {
      ignore(renderer.toggle_animate())
      refresh_ios_hud()
    })
  }
  live_state.subs.push(sub_pause)
  hud_card.add_subview(pause_btn.as_uiview())

  root_view.add_subview(hud_card)
  vc.set_view(Some(root_view))
  win.set_root_view_controller(Some(vc))
  win.make_key_and_visible()

  live_state.window = Some(win)
  live_state.vc = Some(vc)
  live_state.renderer = Some(renderer)
  live_state.hud_label = hud_label

  // Render first frame immediately
  renderer.render_frame(uptime(), bw, bh, scale)
  refresh_ios_hud()

  let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    1.0 / 60.0,
    true,
    block=fn(_t) {
      live_state.ticks += 1
      let cur = win.as_uiview().bounds()
      let cw = if cur.size.width > 1.0 { cur.size.width } else { bw }
      let ch = if cur.size.height > 1.0 { cur.size.height } else { bh }
      let cur_rect = @CoreFoundation.CGRect::new(0.0, 0.0, cw, ch)
      root_view.set_frame(cur_rect)
      layout_ios_layers(cw, ch)
      renderer.render_frame(uptime(), cw, ch, scale)
      if live_state.ticks <= 2 || live_state.ticks % 15 == 0 {
        refresh_ios_hud()
      }
    },
  )
  let rl = @Foundation.NSRunLoop::main_run_loop()
  match @Foundation.NSRunLoop::common_modes() {
    Some(mode) => rl.add_timer(timer, for_mode=mode)
    None => ()
  }
  live_state.timer = Some(timer)
}

///|
fn main {
  let (headless_frames, platform_kind, multi_view) = parse_headless_opts()
  if headless_frames > 0 {
    run_headless_smoke(headless_frames, platform_kind, multi_view)
    return
  }
  if !@UIKit.is_uikit_available() {
    println("ios-window: SKIP (UIKit runtime unavailable on this host)")
    return
  }
  let scene_decl = @Objc2Runtime.ClassDecl::new("MbtWebGpuSceneDelegate").conform(
      "UIWindowSceneDelegate",
    )
    |> @UIKit.UISceneDelegate::on_will_connect_to_session(fn(
      _me,
      scene,
      _session,
      _opts,
    ) {
      match @UIKit.UIWindowScene::cast(scene) {
        Some(ws) => build_ios_window(ws)
        None => ()
      }
    })
    |> @UIKit.UIWindowSceneDelegate::on_window(fn(_me) { live_state.window })
    |> @UIKit.UIWindowSceneDelegate::on_set_window(fn(_me, w) {
      live_state.window = w
    })
  ignore(scene_decl.register())
  let app_decl = @Objc2Runtime.ClassDecl::new("MbtWebGpuIosAppDelegate").conform(
      "UIApplicationDelegate",
    )
    |> @UIKit.UIApplicationDelegate::on_did_finish_launching_with_options(fn(
      _me,
      _app,
      _opts,
    ) {
      true
    })
  ignore(app_decl.register())
  ignore(@UIKit.run_app(delegate_class=Some("MbtWebGpuIosAppDelegate"))) catch {
    err => println("ios-window: UIApplicationMain error: \{err}")
  }
}
