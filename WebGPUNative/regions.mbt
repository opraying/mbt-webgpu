///|
/// - **Overlay**: raii-async
/// Regions: an offscreen texture, or the platform surface of a `gpuSurface`
/// node. A surface region renders straight into the acquired texture when
/// the surface has the canvas format and the view's pixel size; otherwise it
/// renders offscreen and `end_frame` copies the frame into the surface.

///|
/// The formats a surface may be configured with directly.
fn surface_native(format : @gpu.TextureFormat) -> Bool {
  format
  is (BGRA8Unorm | BGRA8UnormSrgb | RGBA8Unorm | RGBA8UnormSrgb | RGBA16Float)
}

///|
fn WgpuExecutor::host_source(
  self : WgpuExecutor,
  node : Int32,
) -> @gpu.GpuSurfaceSource? {
  match self.host {
    Some(host) => host.gpu_surface_source(node)
    None => None
  }
}

///|
fn WgpuExecutor::host_size(
  self : WgpuExecutor,
  node : Int32,
) -> (UInt32, UInt32) {
  match self.host {
    Some(host) => {
      let (w, h) = host.gpu_surface_size(node)
      if w > 0 && h > 0 {
        (w.reinterpret_as_uint(), h.reinterpret_as_uint())
      } else {
        (0, 0)
      }
    }
    None => (0, 0)
  }
}

///|
fn create_surface_on_instance(
  instance : @webgpu.Instance,
  source : @gpu.GpuSurfaceSource,
) -> @webgpu.Surface? {
  let chained : @webgpu.Chained? = match source {
    MetalLayer(layer) =>
      Some(
        SurfaceSourceMetalLayer(@webgpu.SurfaceSourceMetalLayer::new(layer~)),
      )
    AndroidNativeWindow(window) =>
      Some(
        SurfaceSourceAndroidNativeWindow(
          @webgpu.SurfaceSourceAndroidNativeWindow::new(window~),
        ),
      )
    WindowsHwnd(hinstance, hwnd) =>
      Some(
        SurfaceSourceWindowsHWND(
          @webgpu.SurfaceSourceWindowsHWND::new(hinstance~, hwnd~),
        ),
      )
    WaylandSurface(display, surface) =>
      Some(
        SurfaceSourceWaylandSurface(
          @webgpu.SurfaceSourceWaylandSurface::new(display~, surface~),
        ),
      )
    XlibWindow(display, window) =>
      Some(
        SurfaceSourceXlibWindow(
          @webgpu.SurfaceSourceXlibWindow::new(display~, window~),
        ),
      )
    WindowsSwapChainPanel(panel_native) =>
      Some(
        SurfaceSourceSwapChainPanel(
          @webgpu.SurfaceSourceSwapChainPanel::new(panel_native~),
        ),
      )
    Readback | WebCanvas => None
  }
  match chained {
    Some(link) =>
      instance.create_surface(
        @webgpu.SurfaceDescriptor::new(label="webgpu region", next_in_chain=[
          link,
        ]),
      )
    None => None
  }
}

///|
/// `Instance::create_surface` for a platform source; `None` for a host that
/// takes pixels or owns WebGPU itself.
fn WgpuExecutor::create_surface(
  self : WgpuExecutor,
  source : @gpu.GpuSurfaceSource,
) -> @webgpu.Surface? {
  create_surface_on_instance(self.instance, source)
}

///|
fn WgpuExecutor::query_surface_capabilities(
  self : WgpuExecutor,
  node_id : Int32,
) -> @gpu.SurfaceCapabilities {
  let mut existing_surface : @webgpu.Surface? = None
  for _, slot in self.regions {
    if slot.target is Surface(node_id=id) && id == node_id {
      if slot.surface is Some(s) {
        existing_surface = Some(s.surface)
        break
      }
    }
  }
  let mut temp_surface : @webgpu.Surface? = None
  let target_surface : @webgpu.Surface? = match existing_surface {
    Some(s) => Some(s)
    None =>
      match self.host_source(node_id) {
        Some(source) => {
          temp_surface = self.create_surface(source)
          temp_surface
        }
        None => None
      }
  }
  defer (if temp_surface is Some(s) { s.release() })
  match target_surface {
    Some(surf) =>
      match surf.get_capabilities(self.adapter) {
        Some(caps) => {
          let formats : Array[@gpu.TextureFormat] = []
          for f in caps.formats {
            if from_wgpu_format(f) is Some(gf) && !formats.contains(gf) {
              formats.push(gf)
            }
          }
          let formats = canvas_formats_first(formats)
          let present_modes : Array[@gpu.PresentMode] = []
          for pm in caps.present_modes {
            if from_wgpu_present_mode(pm) is Some(gpm) &&
              !present_modes.contains(gpm) {
              present_modes.push(gpm)
            }
          }
          if present_modes.is_empty() {
            present_modes.push(Fifo)
          }
          {
            formats,
            present_modes,
            alpha_opaque_supported: caps.alpha_modes.contains(Opaque),
            alpha_premultiplied_supported: caps.alpha_modes.contains(
              Premultiplied,
            ),
            usages: caps.usages.bits().to_uint(),
          }
        }
        None =>
          {
            formats: [],
            present_modes: [Fifo],
            alpha_opaque_supported: true,
            alpha_premultiplied_supported: false,
            usages: @gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
          }
      }
    None =>
      {
        formats: [],
        present_modes: [Fifo],
        alpha_opaque_supported: true,
        alpha_premultiplied_supported: false,
        usages: @gpu.TEXTURE_USAGE_RENDER_ATTACHMENT,
      }
  }
}

///|
fn WgpuExecutor::create_region_texture(
  self : WgpuExecutor,
  slot : RegionSlot,
) -> @webgpu.Texture raise @gpu.GpuError {
  let view_formats = slot.view_formats.copy()
  let twin = unorm_twin(slot.format)
  if twin != slot.format && !view_formats.contains(twin) {
    view_formats.push(twin)
  }
  created(
    self.device.create_texture(
      @webgpu.TextureDescriptor::new(
        label="webgpu region",
        usage=texture_usage(slot.usage),
        dimension=N2D,
        size=@webgpu.Extent3D::new(width=slot.width, height=slot.height),
        format=texture_format(slot.format),
        view_formats=texture_formats(view_formats),
      ),
    ),
    "create_texture",
  )
}

///|
/// Configure `surface` for a frame of `format` and `width`×`height`.
fn WgpuExecutor::configure_surface(
  self : WgpuExecutor,
  surface : RegionSurface,
  format : @webgpu.TextureFormat,
  view_formats : Array[@webgpu.TextureFormat],
  usage : UInt32,
  width : UInt32,
  height : UInt32,
  alpha_opaque : Bool,
  preserve_drawing_buffer : Bool,
  requested_present_mode : @gpu.PresentMode,
) -> Unit {
  if width == 0 || height == 0 {
    surface.config = None
    return
  }
  let caps = surface.surface.get_capabilities(self.adapter)
  let alpha_modes = caps.map(fn(c) { c.alpha_modes }).unwrap_or([])
  let alpha_mode : @webgpu.CompositeAlphaMode = if alpha_opaque &&
    alpha_modes.contains(Opaque) {
    Opaque
  } else if alpha_modes.contains(Premultiplied) {
    Premultiplied
  } else {
    Auto
  }
  let allowed = caps.map(fn(c) { c.usages.bits() }).unwrap_or(0x10UL)
  // Only force COPY_SRC when preserve_drawing_buffer is enabled so Metal
  // keeps CAMetalLayer framebufferOnly = YES and Vulkan swapchains avoid
  // extra transfer flags when snapshots are disabled.
  let copy_bit = if preserve_drawing_buffer {
    @webgpu.TextureUsage::copy_src().bits()
  } else {
    0UL
  }
  let usage = (
      usage.to_uint64() |
      @webgpu.TextureUsage::render_attachment().bits() |
      copy_bit
    ) &
    allowed
  let present_modes = caps.map(fn(c) { c.present_modes }).unwrap_or([])
  let present_mode = negotiate_present_mode(
    requested_present_mode, present_modes,
  )
  let config = @webgpu.SurfaceConfiguration::new(
    device=self.device,
    format~,
    usage=@webgpu.TextureUsage(usage),
    width~,
    height~,
    view_formats~,
    alpha_mode~,
    present_mode~,
  )
  surface.surface.configure(config)
  surface.config = Some(config)
  surface.needs_reconfigure = false
  release_stand_in(surface)
  release_snapshot(surface)
}

///|
fn release_stand_in(surface : RegionSurface) -> Unit {
  if surface.stand_in is Some(texture) {
    texture.destroy()
    texture.release()
    surface.stand_in = None
  }
}

///|
fn release_snapshot(surface : RegionSurface) -> Unit {
  if surface.snapshot is Some(texture) {
    texture.destroy()
    texture.release()
    surface.snapshot = None
    surface.snapshot_width = 0U
    surface.snapshot_height = 0U
  }
}

///|
fn release_region_blit_cache(slot : RegionSlot) -> Unit {
  if slot.blit_group is Some((group, _, _)) {
    group.release()
    slot.blit_group = None
  }
  if slot.blit_view is Some(view) {
    view.release()
    slot.blit_view = None
  }
}

///|
/// Copy `surface.current` into `surface.snapshot` so `readRegion*` can
/// still see the pixels after present. An occluded frame leaves the last
/// successful copy; a failed copy does not replace it with an empty texture.
fn WgpuExecutor::copy_current_to_snapshot(
  self : WgpuExecutor,
  surface : RegionSurface,
) -> Unit raise @gpu.GpuError {
  guard surface.current is Some(source) && !surface.skipping else { return }
  guard surface.config is Some(config) else { return }
  guard (surface.usages & @webgpu.TextureUsage::copy_src().bits()) != 0 else {
    return
  }
  let reuse = surface.snapshot is Some(_) &&
    surface.snapshot_width == config.width &&
    surface.snapshot_height == config.height &&
    surface.snapshot_format == config.format
  let dest = if reuse {
    surface.snapshot.unwrap()
  } else {
    created(
      self.device.create_texture(
        @webgpu.TextureDescriptor::new(
          label="webgpu region snapshot",
          usage=@webgpu.TextureUsage::copy_src() |
            @webgpu.TextureUsage::copy_dst(),
          dimension=N2D,
          size=@webgpu.Extent3D::new(width=config.width, height=config.height),
          format=config.format,
        ),
      ),
      "create_texture",
    )
  }
  let encoder = created(
    self.device.create_command_encoder_unlabeled(),
    "create_command_encoder",
  )
  encoder.copy_texture_to_texture(
    @webgpu.TexelCopyTextureInfo::new(texture=source, aspect=All),
    @webgpu.TexelCopyTextureInfo::new(texture=dest, aspect=All),
    @webgpu.Extent3D::new(width=config.width, height=config.height),
  )
  self.submit_encoder(encoder) catch {
    error => {
      if !reuse {
        dest.destroy()
        dest.release()
      }
      gpu_fail(error.message())
    }
  }
  if !reuse {
    release_snapshot(surface)
    surface.snapshot = Some(dest)
    surface.snapshot_width = config.width
    surface.snapshot_height = config.height
    surface.snapshot_format = config.format
  }
}

///|
/// Hand the acquired texture to the compositor and drop this frame's views
/// of it. When `preserve_drawing_buffer` is enabled, the drawable is copied
/// into `surface.snapshot` before present; otherwise present runs directly
/// with zero extra VRAM or queue submission overhead.
fn WgpuExecutor::present_surface(
  self : WgpuExecutor,
  region : UInt32,
  surface : RegionSurface,
) -> Unit {
  guard surface.current is Some(_) || surface.skipping else { return }
  let stale = []
  for view, native in self.frame_views {
    if self.view_regions.get(view) == Some(region) {
      native.release()
      stale.push(view)
    }
  }
  for view in stale {
    self.frame_views.remove(view)
  }
  surface.skipping = false
  guard surface.current is Some(texture) else { return }
  let preserve = match self.regions.get(region) {
    Some(slot) => slot.preserve_drawing_buffer
    None => true
  }
  if preserve {
    self.copy_current_to_snapshot(surface) catch {
      error =>
        self.uncaptured.push({
          kind: Internal,
          message: "snapshot region \{region}: \{error.message()}",
        })
    }
  }
  let _ = surface.surface.present()
  texture.release()
  surface.current = None
}

///|
/// wgpu-native's `WGPUSurfaceGetCurrentTextureStatus_Occluded` (Metal: the
/// window is not visible).
const STATUS_OCCLUDED : UInt32 = 0x00030001

///|
/// The surface's texture for this frame, acquired on first use. An outdated
/// or lost surface is reconfigured once. An occluded or timed-out one
/// hands out the stand-in texture and the frame is not presented.
fn WgpuExecutor::acquire(
  self : WgpuExecutor,
  surface : RegionSurface,
) -> @webgpu.Texture raise @gpu.GpuError {
  if surface.current is Some(texture) {
    return texture
  }
  if surface.skipping && surface.stand_in is Some(texture) {
    return texture
  }
  if surface.needs_reconfigure && surface.config is Some(config) {
    surface.needs_reconfigure = false
    let (host_w, host_h) = self.host_size(surface.node_id)
    let next_w = if host_w > 0 && host_h > 0 { host_w } else { config.width }
    let next_h = if host_w > 0 && host_h > 0 { host_h } else { config.height }
    if next_w > 0 && next_h > 0 {
      let next_config = @webgpu.SurfaceConfiguration::new(
        device=self.device,
        format=config.format,
        usage=config.usage,
        width=next_w,
        height=next_h,
        view_formats=config.view_formats,
        alpha_mode=config.alpha_mode,
        present_mode=config.present_mode,
      )
      surface.surface.configure(next_config)
      surface.config = Some(next_config)
      release_stand_in(surface)
      release_snapshot(surface)
    }
  }
  let mut acquired = surface.surface.get_current_texture_fast()
  if acquired.status is (Outdated | Lost) && surface.config is Some(config) {
    if acquired.texture is Some(texture) {
      texture.release()
    }
    let (host_w, host_h) = self.host_size(surface.node_id)
    let next_w = if host_w > 0 && host_h > 0 { host_w } else { config.width }
    let next_h = if host_w > 0 && host_h > 0 { host_h } else { config.height }
    if next_w > 0 && next_h > 0 {
      let next_config = @webgpu.SurfaceConfiguration::new(
        device=self.device,
        format=config.format,
        usage=config.usage,
        width=next_w,
        height=next_h,
        view_formats=config.view_formats,
        alpha_mode=config.alpha_mode,
        present_mode=config.present_mode,
      )
      surface.surface.configure(next_config)
      surface.config = Some(next_config)
      surface.needs_reconfigure = false
      release_stand_in(surface)
      release_snapshot(surface)
    }
    acquired = surface.surface.get_current_texture_fast()
  }
  match (acquired.status, acquired.texture) {
    (SuccessOptimal, Some(texture)) => {
      surface.current = Some(texture)
      surface.occluded = false
      texture
    }
    (SuccessSuboptimal, Some(texture)) => {
      surface.current = Some(texture)
      surface.occluded = false
      surface.needs_reconfigure = true
      texture
    }
    (status, texture) if (
        status is Timeout || status.to_uint() == STATUS_OCCLUDED
      ) &&
      surface.config is Some(config) => {
      if texture is Some(texture) {
        texture.release()
      }
      let stand_in = match surface.stand_in {
        Some(stand_in) => stand_in
        None => {
          let stand_in = created(
            self.device.create_texture(
              @webgpu.TextureDescriptor::new(
                label="webgpu region (not presented)",
                usage=config.usage,
                dimension=N2D,
                size=@webgpu.Extent3D::new(
                  width=config.width,
                  height=config.height,
                ),
                format=config.format,
                view_formats=config.view_formats,
              ),
            ),
            "create_texture",
          )
          surface.stand_in = Some(stand_in)
          stand_in
        }
      }
      surface.skipping = true
      surface.occluded = true
      stand_in
    }
    (status, texture) => {
      if texture is Some(texture) {
        texture.release()
      }
      gpu_fail("surface texture unavailable (status \{status.to_uint()})")
    }
  }
}

///|
/// The texture the region's pixels live in this frame.
fn WgpuExecutor::frame_texture(
  self : WgpuExecutor,
  slot : RegionSlot,
) -> @webgpu.Texture raise @gpu.GpuError {
  match (slot.texture, slot.surface) {
    (Some(texture), _) => texture
    (None, Some(surface)) => {
      slot.dirty = true
      self.acquire(surface)
    }
    (None, None) => gpu_fail("region has no texture")
  }
}

///|
/// (Re)build a region for `desc`: a resize or configure keeps the surface
/// and reconfigures it.
fn WgpuExecutor::allocate_region(
  self : WgpuExecutor,
  region : UInt32,
  desc : @gpu.RegionAllocation,
) -> Unit raise @gpu.GpuError {
  let existing = self.regions.get(region)
  let mut surface = match existing {
    Some(slot) => slot.surface
    None => None
  }
  let mut readback = match existing {
    Some(slot) => slot.readback
    None => false
  }
  let mut created_surface = false
  if desc.target is Surface(node_id~) && surface is None {
    match self.host_source(node_id) {
      Some(Readback) => readback = true
      Some(source) =>
        if self.create_surface(source) is Some(s) {
          surface = Some({
            surface: s,
            node_id,
            direct: false,
            usages: 0,
            config: None,
            current: None,
            stand_in: None,
            snapshot: None,
            snapshot_width: 0U,
            snapshot_height: 0U,
            snapshot_format: Undefined,
            skipping: false,
            occluded: false,
            needs_reconfigure: false,
          })
          created_surface = true
        }
      None => ()
    }
  }
  let mut next_direct = false
  let mut next_usages : UInt64 = 0
  match (desc.target, surface) {
    (Surface(node_id~), Some(s)) => {
      let (host_w, host_h) = self.host_size(node_id)
      let sized = (host_w == 0 && host_h == 0) ||
        (host_w == desc.width && host_h == desc.height)
      let caps = s.surface.get_capabilities(self.adapter)
      let formats = caps.map(fn(c) { c.formats }).unwrap_or([])
      next_usages = caps.map(fn(c) { c.usages.bits() }).unwrap_or(0x10)
      next_direct = sized &&
        surface_native(desc.format) &&
        formats.contains(texture_format(desc.format))
    }
    _ => ()
  }
  let next_texture : @webgpu.Texture? = if next_direct {
    None
  } else {
    let candidate : RegionSlot = {
      target: desc.target,
      width: desc.width,
      height: desc.height,
      format: desc.format,
      usage: desc.usage,
      view_formats: desc.view_formats,
      alpha_opaque: desc.alpha_opaque,
      preserve_drawing_buffer: existing
      .map(fn(s) { s.preserve_drawing_buffer })
      .unwrap_or(true),
      present_mode: existing
      .map(fn(s) { s.present_mode })
      .unwrap_or(@gpu.PresentMode::AutoVsync),
      texture: None,
      blit_view: None,
      blit_group: None,
      surface,
      readback,
      dirty: false,
    }
    let texture = {
      errdefer (if created_surface && surface is Some(s) {
        s.surface.release()
      })
      self.create_region_texture(candidate)
    }
    Some(texture)
  }
  if surface is Some(s) {
    self.present_surface(region, s)
    s.usages = next_usages
    s.direct = next_direct
    if next_direct {
      let preserve = existing
        .map(fn(slot) { slot.preserve_drawing_buffer })
        .unwrap_or(true)
      let pmode = existing
        .map(fn(slot) { slot.present_mode })
        .unwrap_or(@gpu.PresentMode::AutoVsync)
      self.configure_surface(
        s,
        texture_format(desc.format),
        texture_formats(desc.view_formats),
        desc.usage,
        desc.width,
        desc.height,
        desc.alpha_opaque,
        preserve,
        pmode,
      )
    } else {
      s.config = None
    }
  }
  match existing {
    Some(slot) => {
      release_region_blit_cache(slot)
      if slot.texture is Some(old_texture) {
        old_texture.destroy()
        old_texture.release()
      }
      slot.width = desc.width
      slot.height = desc.height
      slot.format = desc.format
      slot.usage = desc.usage
      slot.view_formats = desc.view_formats
      slot.alpha_opaque = desc.alpha_opaque
      slot.texture = next_texture
      slot.surface = surface
      slot.readback = readback
    }
    None =>
      self.regions[region] = {
        target: desc.target,
        width: desc.width,
        height: desc.height,
        format: desc.format,
        usage: desc.usage,
        view_formats: desc.view_formats,
        alpha_opaque: desc.alpha_opaque,
        preserve_drawing_buffer: true,
        present_mode: @gpu.PresentMode::AutoVsync,
        texture: next_texture,
        blit_view: None,
        blit_group: None,
        surface,
        readback,
        dirty: false,
      }
  }
}

///|
/// Move a direct surface region to an offscreen texture that `end_frame`
/// copies in: a binding needs a usage (`usage` bits) the surface's textures
/// lack (Metal drawables cannot be sampled). Views of the region are remade
/// over the new texture, so guest view handles stay valid.
fn WgpuExecutor::demote_region(
  self : WgpuExecutor,
  region : UInt32,
) -> Unit raise @gpu.GpuError {
  let slot = lookup(self.regions, region, "region")
  guard slot.surface is Some(surface) && slot.texture is None else { return }
  self.present_surface(region, surface)
  surface.direct = false
  release_snapshot(surface)
  release_region_blit_cache(slot)
  let texture = self.create_region_texture(slot)
  slot.texture = Some(texture)
  let moved = []
  for view, entry in self.views {
    if entry is SurfaceFrame(region=r, desc~) && r == region {
      moved.push((view, desc))
    }
  }
  for entry in moved {
    let (view, desc) = entry
    self.views[view] = Native(
      created(
        texture.create_view(descriptor?=view_descriptor(desc)),
        "Texture::create_view",
      ),
    )
  }
}

///|
fn WgpuExecutor::release_region(self : WgpuExecutor, region : UInt32) -> Unit {
  guard self.regions.get(region) is Some(slot) else { return }
  self.regions.remove(region)
  release_region_blit_cache(slot)
  if slot.texture is Some(texture) {
    texture.destroy()
    texture.release()
  }
  if slot.surface is Some(surface) {
    self.present_surface(region, surface)
    if surface.config is Some(_) {
      surface.surface.unconfigure()
    }
    release_stand_in(surface)
    release_snapshot(surface)
    surface.surface.release()
  }
}

///|
const BLIT_WGSL : String =
  #|@group(0) @binding(0) var source: texture_2d<f32>;
  #|@vertex
  #|fn vs(@builtin(vertex_index) index: u32) -> @builtin(position) vec4f {
  #|  let xy = array(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
  #|  return vec4f(xy[index], 0.0, 1.0);
  #|}
  #|@fragment
  #|fn fs(@builtin(position) at: vec4f) -> @location(0) vec4f {
  #|  let size = vec2i(textureDimensions(source)) - vec2i(1, 1);
  #|  let texel = textureLoad(source, min(vec2i(at.xy), size), 0);
  #|  return OUTPUT;
  #|}

///|
/// The pipeline that copies a region texture into a surface of `format`,
/// texel for texel from the top-left (the region may be bucketed larger than
/// the view), forcing alpha to 1 for an opaque canvas.
fn WgpuExecutor::blit_pipeline(
  self : WgpuExecutor,
  format : @webgpu.TextureFormat,
  opaque_alpha : Bool,
) -> (@webgpu.RenderPipeline, @webgpu.BindGroupLayout) raise @gpu.GpuError {
  let key = "\{format.to_uint()}/\{opaque_alpha}"
  if self.blits.get(key) is Some(cached) {
    return cached
  }
  let output = if opaque_alpha { "vec4f(texel.rgb, 1.0)" } else { "texel" }
  let module_ = created(
    self.device.create_shader_module_wgsl(
      BLIT_WGSL.replace(old="OUTPUT", new=output),
      label="webgpu region present",
    ),
    "create_shader_module",
  )
  defer module_.release()
  let layout = created(
    self.device.create_bind_group_layout(
      @webgpu.BindGroupLayoutDescriptor::new(entries=[
        @webgpu.BindGroupLayoutEntry::new(
          binding=0,
          visibility=@webgpu.ShaderStage::fragment(),
          texture=@webgpu.TextureBindingLayout::new(
            sample_type=UnfilterableFloat,
            view_dimension=N2D,
          ),
        ),
      ]),
    ),
    "create_bind_group_layout",
  )
  let mut layout_stored = false
  defer (if !layout_stored { layout.release() })
  let pipeline_layout = created(
    self.device.create_pipeline_layout(
      @webgpu.PipelineLayoutDescriptor::new(bind_group_layouts=[layout]),
    ),
    "create_pipeline_layout",
  )
  defer pipeline_layout.release()
  let pipeline = created(
    self.device.create_render_pipeline(
      @webgpu.RenderPipelineDescriptor::new(
        label="webgpu region present",
        layout=Some(pipeline_layout),
        vertex=@webgpu.VertexState::new(module_~, entry_point=Some("vs")),
        primitive=@webgpu.PrimitiveState::new(topology=TriangleList),
        fragment=Some(
          @webgpu.FragmentState::new(module_~, entry_point=Some("fs"), targets=[
            @webgpu.ColorTargetState::new(format~),
          ]),
        ),
      ),
    ),
    "create_render_pipeline",
  )
  self.blits[key] = (pipeline, layout)
  layout_stored = true
  (pipeline, layout)
}

///|
/// Copy an offscreen region into its surface and present it.
fn WgpuExecutor::present_staged(
  self : WgpuExecutor,
  slot : RegionSlot,
  node : Int32,
  surface : RegionSurface,
  texture : @webgpu.Texture,
) -> Unit raise @gpu.GpuError {
  let (host_w, host_h) = self.host_size(node)
  let (width, height) = if host_w == 0 || host_h == 0 {
    (slot.width, slot.height)
  } else {
    (host_w, host_h)
  }
  if width == 0 || height == 0 {
    return
  }
  // The blit copies the region's bytes verbatim: the source is viewed
  // through its unorm twin (no sRGB decode), so the target must be the
  // unorm twin as well — an sRGB swapchain would encode the already
  // encoded bytes a second time (washed-out, lifted blacks).
  let preferred = texture_format(unorm_twin(slot.format))
  let format = match surface.config {
    Some(config) if config.width == width &&
      config.height == height &&
      config.format == preferred => config.format
    _ => {
      let formats = surface.surface
        .get_capabilities(self.adapter)
        .map(fn(c) { c.formats })
        .unwrap_or([])
      let format : @webgpu.TextureFormat = if formats.contains(preferred) {
        preferred
      } else if formats.contains(BGRA8Unorm) || formats.is_empty() {
        BGRA8Unorm
      } else if formats.contains(RGBA8Unorm) {
        RGBA8Unorm
      } else {
        formats[0]
      }
      self.configure_surface(
        surface,
        format,
        [],
        0x10,
        width,
        height,
        slot.alpha_opaque,
        slot.preserve_drawing_buffer,
        slot.present_mode,
      )
      format
    }
  }
  let target = self.acquire(surface)
  if surface.skipping {
    surface.skipping = false
    return
  }
  defer {
    target.release()
    surface.current = None
  }
  let (pipeline, layout) = self.blit_pipeline(format, slot.alpha_opaque)
  let source = match slot.blit_view {
    Some(view) => view
    None => {
      let view = created(
        texture.create_view(
          descriptor=@webgpu.TextureViewDescriptor::new(
            format=texture_format(unorm_twin(slot.format)),
          ),
        ),
        "Texture::create_view",
      )
      slot.blit_view = Some(view)
      view
    }
  }
  let fmt_id = format.to_uint()
  let group = match slot.blit_group {
    Some((cached_group, cached_fmt, cached_opaque)) if cached_fmt == fmt_id &&
      cached_opaque == slot.alpha_opaque => cached_group
    old => {
      if old is Some((old_group, _, _)) {
        old_group.release()
        slot.blit_group = None
      }
      let next_group = created(
        self.device.create_bind_group(
          @webgpu.BindGroupDescriptor::new(layout~, entries=[
            @webgpu.BindGroupEntry::new(binding=0, texture_view=Some(source)),
          ]),
        ),
        "create_bind_group",
      )
      slot.blit_group = Some((next_group, fmt_id, slot.alpha_opaque))
      next_group
    }
  }
  let target_view = created(target.create_view(), "Texture::create_view")
  defer target_view.release()
  let encoder = created(
    self.device.create_command_encoder_unlabeled(),
    "create_command_encoder",
  )
  let mut encoder_submitted = false
  defer (if !encoder_submitted { encoder.release() })
  let pass = created(
    encoder.begin_render_pass_1color(
      target_view,
      None,
      Clear,
      Store,
      0.0,
      0.0,
      0.0,
      0.0,
    ),
    "begin_render_pass",
  )
  pass.set_pipeline(pipeline)
  pass.set_bind_group_slice(0, Some(group), [][:])
  pass.draw(3, 1, 0, 0)
  pass.end()
  pass.release()
  encoder_submitted = true
  self.submit_encoder(encoder)
  let _ = surface.surface.present()
}

///|
/// The frame boundary after the guest work is submitted: present every
/// acquired surface, copy dirty offscreen node regions to their surface or
/// host, and drop the frame's surface views.
pub fn WgpuExecutor::present_frame(self : WgpuExecutor) -> Unit {
  if self.released {
    return
  }
  let region_count = self.regions.length()
  if region_count == 1 {
    for region, slot in self.regions {
      self.present_region_slot(region, slot)
    }
  } else if region_count > 1 {
    let handles = self.regions.keys().collect()
    handles.sort()
    for region in handles {
      guard self.regions.get(region) is Some(slot) else { continue }
      self.present_region_slot(region, slot)
    }
  }
  for _, native in self.frame_views {
    native.release()
  }
  self.frame_views.clear()
  // Swapchain views from `get_current_texture_view` live for one frame only.
  if !self.frame_view_handles.is_empty() {
    for view in self.frame_view_handles {
      @gpu.GpuExecutor::release_view(self, view)
    }
    self.frame_view_handles.clear()
  }
  let _ = self.device.poll_fast(false)
  self.frame = self.frame + 1
}

///|
/// `WgpuRuntime::present_region`: `present_frame` for one region.
fn WgpuExecutor::present_region(self : WgpuExecutor, region : UInt32) -> Unit {
  guard self.regions.get(region) is Some(slot) else { return }
  self.present_region_slot(region, slot)
  let mine = []
  let rest = []
  for view in self.frame_view_handles {
    if self.view_regions.get(view) is Some(r) && r == region {
      mine.push(view)
    } else {
      rest.push(view)
    }
  }
  if !mine.is_empty() {
    for view in mine {
      @gpu.GpuExecutor::release_view(self, view)
    }
    self.frame_view_handles.clear()
    self.frame_view_handles.push_iter(rest.iter())
  }
  let _ = self.device.poll_fast(false)
}

///|
fn WgpuExecutor::present_region_slot(
  self : WgpuExecutor,
  region : UInt32,
  slot : RegionSlot,
) -> Unit {
  let dirty = slot.dirty
  slot.dirty = false
  guard slot.target is Surface(node_id~) else { return }
  match (slot.texture, slot.surface) {
    (None, Some(surface)) => self.present_surface(region, surface)
    (Some(texture), _) if dirty => {
      if slot.surface is None && !slot.readback {
        // The node's layer may have been mounted after the region.
        match self.host_source(node_id) {
          Some(Readback) => slot.readback = true
          Some(source) =>
            if self.create_surface(source) is Some(surface) {
              slot.surface = Some({
                surface,
                node_id,
                direct: false,
                usages: 0,
                config: None,
                current: None,
                stand_in: None,
                snapshot: None,
                snapshot_width: 0U,
                snapshot_height: 0U,
                snapshot_format: Undefined,
                skipping: false,
                occluded: false,
                needs_reconfigure: false,
              })
            }
          None => ()
        }
      }
      if slot.readback {
        self.present_readback(slot, node_id, texture)
      } else if slot.surface is Some(surface) {
        self.present_staged(slot, node_id, surface, texture) catch {
          error =>
            self.uncaptured.push({
              kind: Internal,
              message: "present region \{region}: \{error.message()}",
            })
        }
      }
    }
    _ => ()
  }
}

///|
fn WgpuExecutor::present_readback(
  self : WgpuExecutor,
  slot : RegionSlot,
  node : Int32,
  texture : @webgpu.Texture,
) -> Unit {
  guard self.host is Some(host) else { return }
  let texels = self.read_rows(
    texture,
    0,
    slot.width,
    slot.height,
    bytes_per_texel(slot.format),
  ) catch {
    error => {
      self.uncaptured.push({
        kind: Internal,
        message: "readback present: \{error.message()}",
      })
      return
    }
  }
  host.present_readback(
    node,
    slot.width.reinterpret_as_int(),
    slot.height.reinterpret_as_int(),
    to_rgba8(slot.format, texels, slot.width, slot.height, slot.alpha_opaque),
  )
}
