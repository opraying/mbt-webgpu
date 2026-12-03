///|
/// Standalone watchOS Simulator window rendering live WebGPU WGSL scenes
/// directly onto a `CAMetalLayer` via `opraying/webgpu/WebGPUNative.WgpuRuntime`,
/// hosted inside a Watch-only SwiftUI WindowGroup scene with a compact HUD.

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
fn parse_headless_frames() -> Int32 {
  let args = @env.args()
  let mut frames = 0
  let mut i = 1
  while i < args.length() {
    if args[i] == "--headless-frames" && i + 1 < args.length() {
      i += 1
      frames = parse_nonneg_int(args[i]).unwrap_or(20)
    }
    i += 1
  }
  frames
}

///|
fn run_watchos_headless_smoke(frames : Int32) -> Unit {
  let renderer = @showcase.ShowcaseRenderer::new(416U, 496U, scale=2.0)
  defer renderer.destroy()
  let mut t = 0.0
  for i = 0; i < frames; i = i + 1 {
    if i == frames / 3 {
      renderer.set_scene(1)
    } else if i == frames * 2 / 3 {
      renderer.set_scene(2)
    }
    renderer.render_frame(t, 208.0, 248.0, 2.0)
    t += 1.0 / 60.0
  }
  println("watchos-headless: " + renderer.one_line_status())
  if renderer.error_count() > 0 {
    abort(
      "watchos-headless smoke saw GPU errors: " + renderer.one_line_status(),
    )
  }
}

///|
priv struct WatchLiveState {
  mut window : @UIKit.UIWindow?
  mut vc : @UIKit.UIViewController?
  mut timer : @Foundation.NSTimer?
  mut retry_timer : @Foundation.NSTimer?
  mut scene_observer : @Foundation.NSObject?
  mut renderer : @showcase.ShowcaseRenderer?
  mut hud_label : @UIKit.UILabel?
  subs : Array[@Objc2Runtime.Subscription]
  mut ticks : Int32
}

///|
let watch_state : WatchLiveState = {
  window: None,
  vc: None,
  timer: None,
  retry_timer: None,
  scene_observer: None,
  renderer: None,
  hud_label: None,
  subs: [],
  ticks: 0,
}

///|
fn keep_watch_objects_alive() -> Unit {
  ignore(watch_state.window)
  ignore(watch_state.vc)
  ignore(watch_state.timer)
  ignore(watch_state.retry_timer)
  ignore(watch_state.scene_observer)
}

///|
fn refresh_watch_hud() -> Unit {
  keep_watch_objects_alive()
  match (watch_state.renderer, watch_state.hud_label) {
    (Some(r), Some(lbl)) => lbl.set_text_string(r.compact_hud_summary())
    _ => ()
  }
}

///|
fn build_watchos_window(ws : @UIKit.UIWindowScene) -> Unit {
  if watch_state.renderer is Some(_) {
    return
  }
  let win = @UIKit.UIWindow::new_with_window_scene(ws)
  // Never touch UIScreen on watchOS — read UIWindow bounds directly.
  let wb = win.as_uiview().bounds()
  let bw = if wb.size.width > 10.0 { wb.size.width } else { 208.0 }
  let bh = if wb.size.height > 10.0 { wb.size.height } else { 248.0 }
  let scale = 2.0
  let rect = @CoreFoundation.CGRect::new(0.0, 0.0, bw, bh)
  win.as_uiview().set_frame(rect)

  let vc = @UIKit.UIViewController::new()
  let root_view = @UIKit.UIView::new_with_frame(rect)
  root_view.set_background_rgba(0.03, 0.04, 0.09, 1.0)

  let px_w = (bw * scale + 0.5).to_int().reinterpret_as_uint()
  let px_h = (bh * scale + 0.5).to_int().reinterpret_as_uint()
  let renderer = @showcase.ShowcaseRenderer::new(px_w, px_h, scale~)
  let metal_layer = renderer.layer().as_calayer()
  metal_layer.set_frame(rect)
  root_view.layer().add_sublayer(metal_layer)

  // Compact translucent HUD dock at bottom of the Apple Watch display
  let card_w = bw - 12.0
  let card_h = 88.0
  let hud_card = @UIKit.UIView::new_with_frame(
    @CoreFoundation.CGRect::new(6.0, bh - card_h - 6.0, card_w, card_h),
  )
  hud_card.set_background_rgba(0.05, 0.07, 0.14, 0.78)
  hud_card.layer().set_corner_radius(12.0)

  let hud_label = match
    @UIKit.UILabel::with_text(renderer.compact_hud_summary()) {
    Some(lbl) => {
      lbl
      .as_uiview()
      .set_frame(@CoreFoundation.CGRect::new(8.0, 4.0, card_w - 16.0, 54.0))
      lbl.set_number_of_lines(0L)
      match @UIKit.UIColor::white() {
        Some(c) => lbl.set_text_color(c)
        None => ()
      }
      match @UIKit.UIFont::system(9.5) {
        Some(f) => lbl.set_font(f)
        None => ()
      }
      hud_card.add_subview(lbl.as_uiview())
      Some(lbl)
    }
    None => None
  }

  let btn_w = (card_w - 22.0) / 2.0
  let normal_state : @Objc2Runtime.Bitflags[@UIKit.UIControlState] = @Objc2Runtime.Bitflags::new(
    0L,
  )

  let next_btn = @UIKit.UIButton::new_with_frame(
    @CoreFoundation.CGRect::new(8.0, 60.0, btn_w, 24.0),
  )
  next_btn.as_uiview().set_background_rgba(0.16, 0.48, 0.96, 0.92)
  next_btn.as_uiview().layer().set_corner_radius(7.0)
  next_btn.set_title(
    title=@Foundation.NSString::of("Next"),
    for_state=normal_state,
  )
  match @UIKit.UIColor::white() {
    Some(c) => next_btn.set_title_color(color=c, for_state=normal_state)
    None => ()
  }
  let sub_next = next_btn.on_click(fn(_) {
    renderer.next_scene()
    refresh_watch_hud()
  })
  watch_state.subs.push(sub_next)
  hud_card.add_subview(next_btn.as_uiview())

  let pause_btn = @UIKit.UIButton::new_with_frame(
    @CoreFoundation.CGRect::new(14.0 + btn_w, 60.0, btn_w, 24.0),
  )
  pause_btn.as_uiview().set_background_rgba(0.24, 0.28, 0.38, 0.92)
  pause_btn.as_uiview().layer().set_corner_radius(7.0)
  pause_btn.set_title(
    title=@Foundation.NSString::of("Pause"),
    for_state=normal_state,
  )
  match @UIKit.UIColor::white() {
    Some(c) => pause_btn.set_title_color(color=c, for_state=normal_state)
    None => ()
  }
  let sub_pause = pause_btn.on_click(fn(_) {
    ignore(renderer.toggle_animate())
    refresh_watch_hud()
  })
  watch_state.subs.push(sub_pause)
  hud_card.add_subview(pause_btn.as_uiview())

  root_view.add_subview(hud_card)
  vc.set_view(Some(root_view))
  win.set_root_view_controller(Some(vc))
  win.set_window_level(10.0)
  win.make_key_and_visible()

  watch_state.window = Some(win)
  watch_state.vc = Some(vc)
  watch_state.renderer = Some(renderer)
  watch_state.hud_label = hud_label

  // Render first frame immediately
  renderer.render_frame(uptime(), bw, bh, scale)
  refresh_watch_hud()

  let timer = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    1.0 / 60.0,
    true,
    block=fn(_t) {
      watch_state.ticks += 1
      let cur = win.as_uiview().bounds()
      let cw = if cur.size.width > 10.0 { cur.size.width } else { bw }
      let ch = if cur.size.height > 10.0 { cur.size.height } else { bh }
      let cur_rect = @CoreFoundation.CGRect::new(0.0, 0.0, cw, ch)
      root_view.set_frame(cur_rect)
      metal_layer.set_frame(cur_rect)
      renderer.render_frame(uptime(), cw, ch, scale)
      if watch_state.ticks <= 2 || watch_state.ticks % 15 == 0 {
        refresh_watch_hud()
      }
    },
  )
  let rl = @Foundation.NSRunLoop::main_run_loop()
  match @Foundation.NSRunLoop::common_modes() {
    Some(mode) => rl.add_timer(timer, for_mode=mode)
    None => ()
  }
  watch_state.timer = Some(timer)
}

///|
fn on_watchos_scene_ready() -> Unit {
  if watch_state.renderer is Some(_) {
    return
  }
  match @UIKit.UIApplication::shared_application() {
    Some(app) =>
      for sc in app.connected_scenes().to_array() {
        match @UIKit.UIWindowScene::cast(sc) {
          Some(ws) => {
            build_watchos_window(ws)
            return
          }
          None => ()
        }
      }
    None => ()
  }
  // Scene may still be connecting; retry once after 50ms.
  let retry = @Foundation.NSTimer::scheduled_timer_with_time_interval_repeats(
    0.05,
    false,
    block=fn(_t) { on_watchos_scene_ready() },
  )
  watch_state.retry_timer = Some(retry)
}

///|
fn main {
  let headless_frames = parse_headless_frames()
  if headless_frames > 0 {
    run_watchos_headless_smoke(headless_frames)
    return
  }
  if !@UIKit.is_uikit_available() {
    println(
      "watchos-window: SKIP (UIKit/WatchOS runtime unavailable on this host)",
    )
    return
  }
  let observer = @Foundation.NSNotificationCenter::default_center().add_observer_for_name(
    Some(@Foundation.NSString::from_view("MbtWatchSceneReady"[:])),
    object=None,
    queue=Some(@Foundation.NSOperationQueue::main_queue()),
    using_block=fn(_note) { on_watchos_scene_ready() },
  )
  watch_state.scene_observer = Some(observer)
  match @Objc2Runtime.Class::lookup_str("MbtWatchSwiftBridge") {
    Some(cls) =>
      @Objc2Runtime.msg_send_void_class(
        cls,
        @Objc2Runtime.Sel::from_string("startApp"),
      )
    None => println("watchos-window: SKIP (requires watchOS Simulator runtime)")
  }
}
