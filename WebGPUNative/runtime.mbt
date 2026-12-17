///|
/// - **Overlay**: raii-async
/// One guest's WebGPU: the backend-free [@gpu.GpuState], the executor that
/// owns the device, and the platform surface host regions present to.
pub struct WgpuRuntime {
  priv state : @gpu.GpuState
  priv executor : WgpuExecutor
}

///|
/// Creates the instance, adapter, device and queue. Fails when the platform
/// has no adapter or device. Optional `backend` pins a specific native backend
/// (`"metal"`, `"vulkan"`, `"dx12"`, `"gl"`).
pub fn[H : @gpu.GpuSurfaceHost] WgpuRuntime::new(
  host : H,
  backend? : String,
) -> WgpuRuntime raise {
  let executor = WgpuExecutor::new(host=host as &@gpu.GpuSurfaceHost, backend?)
  let state = @gpu.GpuState::new()
  // Metal and DX12 layers/swapchains prefer bgra8unorm: a canvas in the
  // preferred format renders straight into the surface.
  if executor.facts.backend == "metal" || executor.facts.backend == "dx12" {
    state.set_canvas_format(BGRA8Unorm)
  }
  { state, executor, }
}

///|
priv struct HeadlessSurfaceHost {}

///|
impl @gpu.GpuSurfaceHost for HeadlessSurfaceHost with fn gpu_surface_source(
  _self,
  _id,
) {
  None
}

///|
impl @gpu.GpuSurfaceHost for HeadlessSurfaceHost with fn gpu_surface_size(
  _self,
  _id,
) {
  (0, 0)
}

///|
impl @gpu.GpuSurfaceHost for HeadlessSurfaceHost with fn present_readback(
  _self,
  _id,
  _width,
  _height,
  _rgba,
) {
  ()
}

///|
/// Creates a headless `WgpuRuntime` with no platform window host (ideal for
/// compute workloads, offscreen rendering, CLI tools, and automated tests).
pub fn WgpuRuntime::headless(backend? : String) -> WgpuRuntime raise {
  WgpuRuntime::new(HeadlessSurfaceHost::{ }, backend?)
}

///|
/// Return the underlying `WgpuExecutor` shared by this runtime.
pub fn WgpuRuntime::executor(self : WgpuRuntime) -> WgpuExecutor {
  self.executor
}

///|
/// Create a high-level `@WebGPU.GpuContext` backed by this runtime's shared
/// `WgpuExecutor`, allowing native MoonBit views and JS/TS guests to share one
/// GPU device.
pub fn WgpuRuntime::context(self : WgpuRuntime) -> @gpu.GpuContext {
  @gpu.GpuContext::new(self.executor)
}

///|
/// Device pixels per layout point. Existing node-bound regions are resized
/// to that scale; offscreen regions keep their buckets.
pub fn WgpuRuntime::set_density(self : WgpuRuntime, density : UInt32) -> Unit {
  self.state.set_density(self.executor, density)
}

///|
/// One `Gpu.dispatch(op, args, bytes?)` call.
pub fn WgpuRuntime::dispatch(
  self : WgpuRuntime,
  op : String,
  args : String,
  bytes : BytesView,
) -> @gpu.DispatchReply {
  if self.executor.released {
    return Str(@gpu.error_json("gpu.\{op}: the GPU runtime was destroyed"))
  }
  @gpu.dispatch(self.state, self.executor, op, args, bytes)
}

///|
/// The frame boundary: one submission of the frame's deferred command
/// buffers, then every surface region is presented and its frame views
/// dropped.
pub fn WgpuRuntime::end_frame(self : WgpuRuntime) -> Unit {
  if self.executor.released {
    return
  }
  self.state.flush_deferred(self.executor)
  self.executor.present_frame()
  @webgpu.drain_callbacks() |> ignore
}

///|
/// Present one surface region now and drop its frame views; the other
/// regions wait for `end_frame`. For a renderer that shares the device with
/// a guest (`GpuCanvasContext::region_handle`): presenting its own view must
/// not present or invalidate the guest's half-drawn frame.
pub fn WgpuRuntime::present_region(self : WgpuRuntime, region : UInt32) -> Unit {
  if self.executor.released {
    return
  }
  self.state.flush_deferred(self.executor)
  self.executor.present_region(region)
  @webgpu.drain_callbacks() |> ignore
}

///|
/// How each node region reaches its view, ascending by handle, as
/// `<handle>:node=<id>:<w>x<h>:<path>`: `direct` draws into the acquired
/// surface texture, `copy` renders offscreen and `end_frame` copies it in,
/// `readback` hands the host pixels, `pending` has no surface yet. A
/// `-occluded` suffix: the surface handed out no texture on the last
/// acquire (window not visible), so that frame was not presented.
/// Offscreen regions are left out.
pub fn WgpuRuntime::region_paths(self : WgpuRuntime) -> Array[String] {
  let handles = self.executor.regions.keys().collect()
  handles.sort()
  let out = []
  for region in handles {
    guard self.executor.regions.get(region) is Some(slot) else { continue }
    guard slot.target is Surface(node_id~) else { continue }
    let path = match slot.surface {
      Some(surface) => {
        let path = if surface.direct && slot.texture is None {
          "direct"
        } else {
          "copy"
        }
        if surface.occluded {
          path + "-occluded"
        } else {
          path
        }
      }
      None => if slot.readback { "readback" } else { "pending" }
    }
    out.push("\{region}:node=\{node_id}:\{slot.width}x\{slot.height}:\{path}")
  }
  out
}

///|
/// Submit what is pending, release every native object, then the device.
pub fn WgpuRuntime::destroy(self : WgpuRuntime) -> Unit {
  if self.executor.released {
    return
  }
  self.state.submit_pending(self.executor)
  self.executor.release_all()
}

///|
/// Release every native wgpu resource owned by this executor, then the device.
pub fn WgpuExecutor::destroy(self : WgpuExecutor) -> Unit {
  if self.released {
    return
  }
  self.release_all()
}

///|
fn WgpuExecutor::release_all(self : WgpuExecutor) -> Unit {
  self.released = true
  self.abandon_all_recordings()
  for region in self.regions.keys().collect() {
    self.release_region(region)
  }
  for _, native in self.frame_views {
    native.release()
  }
  self.frame_views.clear()
  self.frame_view_handles.clear()
  for id in self.maps.keys().collect() {
    @gpu.GpuExecutor::map_read_cancel(self, id)
  }
  self.maps.clear()
  for entry in self.staging_pool {
    entry.0.destroy()
    entry.0.release()
  }
  self.staging_pool.clear()
  for _, slot in self.views {
    if slot is Native(native) {
      native.release()
    }
  }
  self.views.clear()
  for _, buffer in self.buffers {
    buffer.destroy()
    buffer.release()
  }
  self.buffers.clear()
  for _, entry in self.textures {
    entry.0.destroy()
    entry.0.release()
  }
  self.textures.clear()
  for _, sampler in self.samplers {
    sampler.release()
  }
  self.samplers.clear()
  for _, module_ in self.shaders {
    module_.release()
  }
  self.shaders.clear()
  for _, group in self.bind_groups {
    group.release()
  }
  self.bind_groups.clear()
  self.surface_groups.clear()
  self.storage_group_regions.clear()
  for _, layout in self.bind_group_layouts {
    layout.release()
  }
  self.bind_group_layouts.clear()
  for _, layout in self.pipeline_layouts {
    layout.release()
  }
  self.pipeline_layouts.clear()
  for _, pipeline in self.render_pipelines {
    pipeline.release()
  }
  self.render_pipelines.clear()
  for _, pipeline in self.compute_pipelines {
    pipeline.release()
  }
  self.compute_pipelines.clear()
  for _, set in self.query_sets {
    set.release()
  }
  self.query_sets.clear()
  for _, buffer in self.command_buffers {
    buffer.release()
  }
  self.command_buffers.clear()
  for _, blit in self.blits {
    blit.0.release()
    blit.1.release()
  }
  self.blits.clear()
  let _ = self.device.poll(true)
  let _ = @webgpu.drain_callbacks()
  self.queue.release()
  self.device.release()
  let _ = @webgpu.drain_callbacks()
  self.device_tokens.unregister()
  self.adapter.release()
  self.instance.release()
}
