///|
/// - **Overlay**: higher-order
/// A [GpuExecutor] with no GPU, for tests and for running the protocol
/// without a backend. It records every call in `calls` (one readable line
/// each), keeps buffer contents so reads see writes, and captures the typed
/// descriptors the dispatcher produced.
pub struct FakeExecutor {
  facts : DeviceFacts
  calls : Array[String]
  buffers : Map[UInt32, FixedArray[Byte]]
  shaders : Map[UInt32, String]
  regions : Map[UInt32, RegionAllocation]
  textures : Map[UInt32, CreateTextureRequest]
  samplers : Map[UInt32, SamplerDescriptor]
  bind_group_layouts : Map[UInt32, BindGroupLayoutDescriptor]
  bind_groups : Map[UInt32, BindGroupDescriptor]
  render_pipelines : Map[UInt32, RenderPipelineDescriptor]
  compute_pipelines : Map[UInt32, ComputePipelineDescriptor]
  render_passes : Array[RenderPassDescriptor]
  /// Render and compute commands in replay order.
  commands : Array[PassCommand]
  copies : Array[CopyCommand]
  submits : Array[(Array[UInt32], UInt64)]
  /// Staged `mapReadBegin` ranges; ready once `map_ready` is set.
  maps : Map[UInt32, Bytes]
  mut map_ready : Bool
  /// Errors the next op's error scope reports (then cleared).
  scope_errors : Array[GpuErrorReport]
  pending_scope_reads : Map[UInt32, Array[GpuErrorReport]]
  pending_comp_reads : Map[UInt32, Array[CompilationMessage]]
  uncaptured : Array[GpuErrorReport]
  mut completed : UInt64
  mut last_submitted : UInt64
  mut presented_frames : Int32
  compilation_messages : Map[UInt32, Array[CompilationMessage]]
}

///|
pub fn FakeExecutor::new(features~ : Array[String] = []) -> FakeExecutor {
  let limits = GpuLimits::default()
  {
    facts: {
      backend: "fake",
      features,
      limits,
      adapter_features: features,
      adapter_limits: limits,
      adapter_info: {
        vendor: "0",
        architecture: "",
        device: "0",
        description: "fake",
        subgroup_min_size: 4,
        subgroup_max_size: 64,
      },
      wgsl_language_features: ["pointer_composite_access"],
    },
    calls: [],
    buffers: {},
    shaders: {},
    regions: {},
    textures: {},
    samplers: {},
    bind_group_layouts: {},
    bind_groups: {},
    render_pipelines: {},
    compute_pipelines: {},
    render_passes: [],
    commands: [],
    copies: [],
    submits: [],
    maps: {},
    map_ready: true,
    scope_errors: [],
    pending_scope_reads: {},
    pending_comp_reads: {},
    uncaptured: [],
    completed: 0,
    last_submitted: 0,
    presented_frames: 0,
    compilation_messages: {},
  }
}

///|
fn FakeExecutor::log(self : FakeExecutor, line : String) -> Unit {
  self.calls.push(line)
}

///|
fn FakeExecutor::buffer(
  self : FakeExecutor,
  handle : UInt32,
) -> FixedArray[Byte] raise GpuError {
  match self.buffers.get(handle) {
    Some(data) => data
    None => fail("fake: no buffer \{handle}")
  }
}

///|
fn FakeExecutor::copy_out(
  self : FakeExecutor,
  handle : UInt32,
  offset : UInt64,
  size : UInt64,
) -> Bytes raise GpuError {
  let data = self.buffer(handle)
  let start = offset.to_int()
  let end = (offset + size).to_int()
  ensure(end <= data.length(), "fake: read past buffer \{handle}")
  Bytes::makei(end - start, fn(i) { data[start + i] })
}

///|
pub impl GpuExecutor for FakeExecutor with fn device_facts(self) {
  self.facts
}

///|
pub impl GpuExecutor for FakeExecutor with fn begin_error_scope(_self) {
  ()
}

///|
pub impl GpuExecutor for FakeExecutor with fn end_error_scope(self) {
  let caught = self.scope_errors.copy()
  self.scope_errors.clear()
  caught
}

///|
pub impl GpuExecutor for FakeExecutor with fn pop_error_scope_begin(self, id) {
  let caught = self.scope_errors.copy()
  self.scope_errors.clear()
  self.pending_scope_reads[id] = caught
}

///|
pub impl GpuExecutor for FakeExecutor with fn pop_error_scope_poll(self, id) {
  match self.pending_scope_reads.get(id) {
    Some(errs) => {
      self.pending_scope_reads.remove(id)
      Some(errs)
    }
    None => Some([])
  }
}

///|
/// The fake GPU finishes everything it was handed on the next poll.
pub impl GpuExecutor for FakeExecutor with fn poll(self) {
  self.completed = self.last_submitted
}

///|
pub impl GpuExecutor for FakeExecutor with fn wait_async(self, on_done) {
  self.completed = self.last_submitted
  on_done()
}

///|
pub impl GpuExecutor for FakeExecutor with fn take_uncaptured_errors(self) {
  let errors = self.uncaptured.copy()
  self.uncaptured.clear()
  errors
}

///|
pub impl GpuExecutor for FakeExecutor with fn region_allocate(
  self,
  region,
  desc,
) {
  self.log(
    "region_allocate \{region} \{desc.width}x\{desc.height} \{desc.format.name()}",
  )
  self.regions[region] = desc
}

///|
pub impl GpuExecutor for FakeExecutor with fn region_release(self, region) {
  self.log("region_release \{region}")
  self.regions.remove(region)
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_region_view(
  self,
  view,
  region,
  desc,
) {
  self.log(
    "create_region_view \{view} region=\{region} descriptor=\{desc is Some(_)}",
  )
}

///|
pub impl GpuExecutor for FakeExecutor with fn read_region_rgba8(
  self,
  region,
  width,
  height,
) {
  self.log("read_region_rgba8 \{region}")
  Bytes::make((width * height * 4).reinterpret_as_int(), b'\x7f')
}

///|
pub impl GpuExecutor for FakeExecutor with fn read_region_rgba8_begin(
  self,
  id,
  region,
  width,
  height,
) {
  self.log("read_region_rgba8_begin \{id} region=\{region}")
  self.maps[id] = Bytes::make(
    (width * height * 4).reinterpret_as_int(),
    b'\x7f',
  )
}

///|
pub impl GpuExecutor for FakeExecutor with fn read_region_pixel(
  self,
  region,
  x,
  y,
) {
  self.log("read_region_pixel \{region} \{x},\{y}")
  b"\x01\x02\x03\xff"
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_shader(
  self,
  handle,
  label,
  code,
) {
  self.log("create_shader \{handle} label=\{label.unwrap_or("")}")
  self.shaders[handle] = code
}

///|
pub impl GpuExecutor for FakeExecutor with fn shader_compilation_info(
  self,
  handle,
) {
  self.compilation_messages.get(handle).unwrap_or([])
}

///|
pub impl GpuExecutor for FakeExecutor with fn shader_compilation_info_begin(
  self,
  id,
  handle,
) {
  self.pending_comp_reads[id] = self.compilation_messages
    .get(handle)
    .unwrap_or([])
}

///|
pub impl GpuExecutor for FakeExecutor with fn shader_compilation_info_poll(
  self,
  id,
) {
  match self.pending_comp_reads.get(id) {
    Some(msgs) => {
      self.pending_comp_reads.remove(id)
      Some(msgs)
    }
    None => Some([])
  }
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_bind_group_layout(
  self,
  handle,
  desc,
) {
  self.log(
    "create_bind_group_layout \{handle} entries=\{desc.entries.length()}",
  )
  self.bind_group_layouts[handle] = desc
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_pipeline_layout(
  self,
  handle,
  desc,
) {
  self.log(
    "create_pipeline_layout \{handle} groups=\{uints(desc.bind_group_layouts)}",
  )
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_bind_group(
  self,
  handle,
  desc,
) {
  self.log("create_bind_group \{handle} layout=\{desc.layout}")
  self.bind_groups[handle] = desc
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_render_pipeline(
  self,
  handle,
  desc,
) {
  self.log("create_render_pipeline \{handle} vertex=\{desc.vertex_entry_point}")
  self.render_pipelines[handle] = desc
}

///|
pub impl GpuExecutor for FakeExecutor with fn render_pipeline_bind_group_layout(
  self,
  pipeline,
  index,
  layout_handle,
) {
  self.log(
    "render_pipeline_bind_group_layout \{pipeline}[\{index}] -> \{layout_handle}",
  )
  self.bind_group_layouts[layout_handle] = { label: None, entries: [], }
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_compute_pipeline(
  self,
  handle,
  desc,
) {
  self.log("create_compute_pipeline \{handle} entry=\{desc.entry_point}")
  self.compute_pipelines[handle] = desc
}

///|
pub impl GpuExecutor for FakeExecutor with fn compute_pipeline_bind_group_layout(
  self,
  pipeline,
  index,
  layout_handle,
) {
  self.log(
    "compute_pipeline_bind_group_layout \{pipeline}[\{index}] -> \{layout_handle}",
  )
  self.bind_group_layouts[layout_handle] = { label: None, entries: [], }
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_buffer(self, handle, desc) {
  self.log("create_buffer \{handle} size=\{desc.size} usage=\{desc.usage}")
  self.buffers[handle] = FixedArray::make(desc.size.to_int(), b'\x00')
}

///|
pub impl GpuExecutor for FakeExecutor with fn write_buffer(
  self,
  handle,
  offset,
  data,
) {
  self.log("write_buffer \{handle} offset=\{offset} bytes=\{data.length()}")
  let target = self.buffer(handle)
  let buf_len = target.length().to_uint64()
  let data_len = data.length().to_uint64()
  if offset > buf_len || data_len > buf_len - offset {
    raise GpuError(
      "write_buffer: range \{offset}..+\{data.length()} out of bounds for buffer \{handle} (size \{target.length()})",
    )
  }
  let start = offset.to_int()
  for i, byte in data {
    target[start + i] = byte
  }
}

///|
pub impl GpuExecutor for FakeExecutor with fn read_buffer(
  self,
  handle,
  offset,
  size,
) {
  self.log("read_buffer \{handle} offset=\{offset} size=\{size}")
  self.copy_out(handle, offset, size)
}

///|
pub impl GpuExecutor for FakeExecutor with fn map_read_begin(
  self,
  id,
  buffer,
  offset,
  size,
) {
  self.log(
    "map_read_begin \{id} buffer=\{buffer} offset=\{offset} size=\{size}",
  )
  self.maps[id] = self.copy_out(buffer, offset, size)
}

///|
pub impl GpuExecutor for FakeExecutor with fn map_read_poll(self, id) {
  match self.maps.get(id) {
    Some(bytes) if self.map_ready => Ready(bytes)
    Some(_) => Pending
    None => Failed
  }
}

///|
pub impl GpuExecutor for FakeExecutor with fn map_read_cancel(self, id) {
  self.log("map_read_cancel \{id}")
  self.maps.remove(id)
}

///|
pub impl GpuExecutor for FakeExecutor with fn destroy_buffer(self, handle) {
  self.log("destroy_buffer \{handle}")
  self.buffers.remove(handle)
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_texture(self, handle, desc) {
  self.log(
    "create_texture \{handle} \{desc.width}x\{desc.height} \{desc.format.name()}",
  )
  self.textures[handle] = desc
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_texture_view(
  self,
  view,
  texture,
  desc,
) {
  self.log(
    "create_texture_view \{view} texture=\{texture} descriptor=\{desc is Some(_)}",
  )
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_view(self, view) {
  self.log("release_view \{view}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn destroy_texture(self, handle) {
  self.log("destroy_texture \{handle}")
  self.textures.remove(handle)
}

///|
pub impl GpuExecutor for FakeExecutor with fn write_texture(self, desc, data) {
  self.log(
    "write_texture \{desc.texture} \{desc.width}x\{desc.height} bytes=\{data.length()}",
  )
}

///|
pub impl GpuExecutor for FakeExecutor with fn read_texture_rgba8(
  self,
  texture,
  width,
  height,
) {
  self.log("read_texture_rgba8 \{texture}")
  Bytes::make((width * height * 4).reinterpret_as_int(), b'\x00')
}

///|
pub impl GpuExecutor for FakeExecutor with fn read_texture_rgba8_begin(
  self,
  id,
  texture,
  _mip_level,
  _array_layer,
  width,
  height,
) {
  self.log("read_texture_rgba8_begin \{id} texture=\{texture}")
  self.maps[id] = Bytes::make(
    (width * height * 4).reinterpret_as_int(),
    b'\x00',
  )
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_sampler(self, handle, desc) {
  self.log("create_sampler \{handle}")
  self.samplers[handle] = desc
}

///|
pub impl GpuExecutor for FakeExecutor with fn create_query_set(
  self,
  handle,
  desc,
) {
  self.log("create_query_set \{handle} count=\{desc.count}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn destroy_query_set(self, handle) {
  self.log("destroy_query_set \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn begin_encoder(
  self,
  encoder,
  label,
) {
  self.log("begin_encoder \{encoder} label=\{label.unwrap_or("")}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn encode_copy(self, encoder, copy) {
  self.log("encode_copy \{encoder}")
  self.copies.push(copy)
  match copy {
    BufferToBuffer(
      source~,
      source_offset~,
      destination~,
      destination_offset~,
      size~,
    ) => {
      let bytes = self.copy_out(source, source_offset, size)
      let dst = self.buffer(destination)
      let dst_len = dst.length().to_uint64()
      if destination_offset > dst_len || size > dst_len - destination_offset {
        raise GpuError(
          "copy_buffer_to_buffer: destination range out of bounds for buffer \{destination}",
        )
      }
      let start = destination_offset.to_int()
      for i = 0; i < bytes.length(); i = i + 1 {
        dst[start + i] = bytes[i]
      }
    }
    ClearBuffer(buffer~, offset~, size~) => {
      let dst = self.buffer(buffer)
      let dst_len = dst.length().to_uint64()
      if offset > dst_len {
        raise GpuError(
          "clear_buffer: offset \{offset} out of bounds for buffer \{buffer}",
        )
      }
      let clear_len = match size {
        Some(s) => {
          if s > dst_len - offset {
            raise GpuError(
              "clear_buffer: size \{s} out of bounds for buffer \{buffer}",
            )
          }
          s.to_int()
        }
        None => (dst_len - offset).to_int()
      }
      let start = offset.to_int()
      for i = 0; i < clear_len; i = i + 1 {
        dst[start + i] = b'\x00'
      }
    }
    _ => ()
  }
}

///|
pub impl GpuExecutor for FakeExecutor with fn begin_render_pass(
  self,
  encoder,
  desc,
) {
  self.log(
    "begin_render_pass \{encoder} colors=\{desc.color_attachments.length()}",
  )
  self.render_passes.push(desc)
}

///|
pub impl GpuExecutor for FakeExecutor with fn render_command(
  self,
  encoder,
  command,
) {
  self.log("render_command \{encoder} \{command_label(command)}")
  self.commands.push(command)
}

///|
pub impl GpuExecutor for FakeExecutor with fn end_render_pass(self, encoder) {
  self.log("end_render_pass \{encoder}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn begin_compute_pass(
  self,
  encoder,
  desc,
) {
  self.log("begin_compute_pass \{encoder} label=\{desc.label.unwrap_or("")}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn compute_command(
  self,
  encoder,
  command,
) {
  self.log("compute_command \{encoder} \{command_label(command)}")
  self.commands.push(command)
}

///|
pub impl GpuExecutor for FakeExecutor with fn end_compute_pass(self, encoder) {
  self.log("end_compute_pass \{encoder}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn resolve_query_set(
  self,
  encoder,
  query_set,
  first_query,
  query_count,
  destination,
  destination_offset,
) {
  self.log(
    "resolve_query_set \{encoder} set=\{query_set} \{first_query}+\{query_count} -> \{destination}@\{destination_offset}",
  )
}

///|
pub impl GpuExecutor for FakeExecutor with fn encoder_debug_marker(
  self,
  encoder,
  marker,
) {
  self.log("encoder_debug_marker \{encoder} \{command_label(marker)}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn finish_encoder(
  self,
  encoder,
  command_buffer,
) {
  self.log("finish_encoder \{encoder} -> \{command_buffer}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn queue_submit(
  self,
  command_buffers,
  serial,
) {
  self.log("queue_submit \{uints(command_buffers)} serial=\{serial}")
  self.submits.push((command_buffers, serial))
  self.last_submitted = serial
}

///|
pub impl GpuExecutor for FakeExecutor with fn completed_serial(self) {
  self.completed
}

///|
pub impl GpuExecutor for FakeExecutor with fn present_frame(self) {
  self.log("present_frame")
  self.presented_frames = self.presented_frames + 1
}

///|
/// The WebGPU method name of a command, for call logs.
pub fn command_label(command : PassCommand) -> String {
  match command {
    SetPipeline(handle) => "setPipeline(\{handle})"
    SetBindGroup(index~, group~, ..) => "setBindGroup(\{index}, \{group})"
    SetVertexBuffer(slot~, buffer~, ..) => "setVertexBuffer(\{slot}, \{buffer})"
    SetIndexBuffer(buffer~, format~, ..) =>
      "setIndexBuffer(\{buffer}, \{format.name()})"
    Draw(vertex_count~, ..) => "draw(\{vertex_count})"
    DrawIndexed(index_count~, ..) => "drawIndexed(\{index_count})"
    DrawIndirect(indexed~, ..) =>
      if indexed {
        "drawIndexedIndirect"
      } else {
        "drawIndirect"
      }
    SetViewport(..) => "setViewport"
    SetScissorRect(..) => "setScissorRect"
    SetBlendConstant(_) => "setBlendConstant"
    SetStencilReference(reference) => "setStencilReference(\{reference})"
    ExecuteBundles(bundles) => "executeBundles(\{uints(bundles)})"
    DispatchWorkgroups(x~, y~, z~) => "dispatchWorkgroups(\{x}, \{y}, \{z})"
    DispatchWorkgroupsIndirect(..) => "dispatchWorkgroupsIndirect"
    PushDebugGroup(label) => "pushDebugGroup(\{label})"
    PopDebugGroup => "popDebugGroup"
    InsertDebugMarker(label) => "insertDebugMarker(\{label})"
    BeginOcclusionQuery(index) => "beginOcclusionQuery(\{index})"
    EndOcclusionQuery => "endOcclusionQuery"
    End => "end"
  }
}

///|
fn uints(values : Array[UInt32]) -> String {
  "[" + values.map(fn(v) { v.to_string() }).join(",") + "]"
}

///|
/// Whether a staged `mapReadBegin` is finished when polled.
pub fn FakeExecutor::set_map_ready(self : FakeExecutor, ready : Bool) -> Unit {
  self.map_ready = ready
}

///|
/// Make the next op's error scope catch `report` (an invalid-object op).
pub fn FakeExecutor::fail_next_op(
  self : FakeExecutor,
  report : GpuErrorReport,
) -> Unit {
  self.scope_errors.push(report)
}

///|
/// An error no scope caught, as a device callback would deliver it.
pub fn FakeExecutor::raise_uncaptured(
  self : FakeExecutor,
  report : GpuErrorReport,
) -> Unit {
  self.uncaptured.push(report)
}

///|
pub fn FakeExecutor::set_compilation_messages(
  self : FakeExecutor,
  shader : UInt32,
  messages : Array[CompilationMessage],
) -> Unit {
  self.compilation_messages[shader] = messages
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_shader(self, handle) {
  self.shaders.remove(handle)
  self.compilation_messages.remove(handle)
  self.log("releaseShader \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_sampler(self, handle) {
  self.samplers.remove(handle)
  self.log("releaseSampler \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_bind_group_layout(
  self,
  handle,
) {
  self.bind_group_layouts.remove(handle)
  self.log("releaseBindGroupLayout \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_pipeline_layout(
  self,
  handle,
) {
  self.log("releasePipelineLayout \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_bind_group(self, handle) {
  self.bind_groups.remove(handle)
  self.log("releaseBindGroup \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_render_pipeline(
  self,
  handle,
) {
  self.render_pipelines.remove(handle)
  self.log("releaseRenderPipeline \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn release_compute_pipeline(
  self,
  handle,
) {
  self.compute_pipelines.remove(handle)
  self.log("releaseComputePipeline \{handle}")
}

///|
pub impl GpuExecutor for FakeExecutor with fn region_set_preserve_drawing_buffer(
  self,
  region,
  preserve,
) {
  self.log("regionPreserveDrawingBuffer \{region} \{preserve}")
}
