# Standalone Apple Windowed WebGPU Showcase (`macOS` + `iOS` + `visionOS` + `tvOS` + `watchOS Simulator`)

Pure-MoonBit live WebGPU showcase built directly on `opraying/webgpu` (`WgpuRuntime` over `wgpu-native` Metal `:direct` swapchain) + `opraying/objc2` (`AppKit` on macOS, `UIKit` on iOS/visionOS/tvOS/watchOS Simulator) with zero JavaScript runtime.

> **Note on watchOS**: Physical `WatchOS.sdk` omits public `Metal.framework` headers/TBDs for App Store device builds, whereas the watchOS Simulator runtime ships `Metal.framework` alongside `CAMetalLayer`. The `--watchos-sim` target renders live Metal `:direct` WebGPU frames on Apple Watch Simulator (staged via a minimal SwiftUI `WindowGroup` scene bootstrapper).

## Features

- **3 interactive WGSL GPU scenes**:
  1. **Compute Particle Vortex**: `@compute @workgroup_size(64)` WGSL simulation updating 512 particles in a storage buffer every frame + instanced additive `@vertex`/`@fragment` glow rendering.
  2. **Raymarched SDF Crystal**: Real-time 3D signed-distance-field crystal + orbiting torus with smooth union, normals, Fresnel iridescence, and specular lighting.
  3. **Neon Wave Prism**: Animated perspective synthwave grid + harmonic energy wave shader.
- **Live On-Screen GPU Telemetry HUD**:
  - Active platform, WebGPU backend (`metal`), swapchain path (`:direct`), hardware GPU adapter & architecture, backing pixel resolution & Retina scale, texture format (`bgra8unorm`), live FPS / frame time (ms), frame & compute dispatch counters, and uncaptured GPU error count.

## Run

```bash
# Launch visible macOS AppKit window
./examples/apple_window/run.sh --macos

# Launch visible iOS Simulator UIKit app
./examples/apple_window/run.sh --ios-sim

# Launch visible visionOS Simulator (Apple Vision Pro) spatial window
./examples/apple_window/run.sh --visionos-sim

# Launch visible tvOS Simulator (Apple TV 4K) window
./examples/apple_window/run.sh --tvos-sim

# Launch visible watchOS Simulator (Apple Watch) window
./examples/apple_window/run.sh --watchos-sim

# Launch all 5 Apple platform windows live
./examples/apple_window/run.sh --all-apple

# Non-interactive 20-frame real-GPU smoke check across all available Apple platforms
./examples/apple_window/run.sh --smoke
```
