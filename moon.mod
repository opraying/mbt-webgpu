// Cross-target WebGPU stack for MoonBit (`native + js`):
// backend-independent WebGPU IR & ergonomic API (`WebGPU`), spec-generated
// `wgpu-native` C FFI (`WebGPUWgpuFfi`), native Metal/Vulkan/DX12 executor
// (`WebGPUNative`), and browser `navigator.gpu` executor (`WebGPUBrowser`).

name = "opraying/webgpu"

version = "0.5.0"

repository = "https://github.com/opraying/mbt-webgpu"

readme = "README.md"

license = "Apache-2.0"

keywords = [
  "webgpu",
  "wgpu",
  "gpu",
  "graphics",
  "compute",
  "wgsl",
  "moonbit",
]

preferred_target = "native"

supported_targets = "native+js"

description = "Cross-target WebGPU for MoonBit (native wgpu-native + browser navigator.gpu): backend-independent IR, typed W3C-style API, C FFI bindings, and native/JS executors"

import {
  "opraying/js@0.2.0",
}

options(
  "--moonbit-unstable-prebuild": "prebuild.mbtx",
)
