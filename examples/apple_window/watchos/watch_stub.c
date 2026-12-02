#include <TargetConditionals.h>
#include <stdio.h>

static void (*g_watchos_ready_cb)(void) = 0;

void mbt_register_watchos_scene_ready_cb(void (*cb)(void)) {
  g_watchos_ready_cb = cb;
}

void mbt_watchos_scene_ready(void) {
  if (g_watchos_ready_cb) {
    g_watchos_ready_cb();
  }
}

#if !TARGET_OS_WATCH
void mbt_start_watchos_swiftui_app(void) {
  puts("watchos-window: SKIP (requires watchOS Simulator runtime)");
}
#endif
