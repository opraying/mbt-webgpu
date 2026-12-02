# Standalone Android Emulator Windowed WebGPU Showcase (`arm64-v8a` Vulkan)

Pure-MoonBit Android `Activity` rendering live WebGPU WGSL scenes onto a real Android `SurfaceView` (`ANativeWindow*`) through `opraying/webgpu` (`WgpuRuntime` Vulkan `:direct`) + `opraying/jni`, with an on-screen GPU telemetry HUD and touch buttons.

## Run

```bash
# Build & sign arm64-v8a APK only
./examples/android_window/run.sh --build-only

# Build APK, boot LabPlay35 Android Emulator (-gpu host -feature GuestAngle -no-snapshot) if needed, install & launch
./examples/android_window/run.sh --run
```
