///|
/// - **Overlay**: raii-async
/// Command encoder and render/compute pass validation state helpers.
// ---- encoders and passes ---------------------------------------------------

///|
fn GpuState::encoder(
  self : GpuState,
  encoder : UInt32,
) -> EncoderRecord raise GpuError {
  match self.encoders.items.get(encoder) {
    Some(record) => record
    None => fail("unknown command encoder handle \{encoder}")
  }
}

///|
fn GpuState::render_pass(
  self : GpuState,
  encoder : UInt32,
  index : UInt32,
) -> RenderPassRecord raise GpuError {
  let record = self.encoder(encoder)
  match record.ops.get(index.reinterpret_as_int()) {
    Some(RenderOp(pass)) if index.reinterpret_as_int() >= 0 => {
      if pass.finished {
        raise GpuError("render pass \{index} already ended")
      }
      pass
    }
    Some(_) if index.reinterpret_as_int() >= 0 =>
      fail("\{index} is not a render pass")
    _ => fail("unknown render pass \{index}")
  }
}

///|
fn GpuState::compute_pass(
  self : GpuState,
  encoder : UInt32,
  index : UInt32,
) -> ComputePassRecord raise GpuError {
  let record = self.encoder(encoder)
  match record.ops.get(index.reinterpret_as_int()) {
    Some(ComputeOp(pass)) if index.reinterpret_as_int() >= 0 => {
      if pass.finished {
        raise GpuError("compute pass \{index} already ended")
      }
      pass
    }
    Some(_) if index.reinterpret_as_int() >= 0 =>
      fail("\{index} is not a compute pass")
    _ => fail("unknown compute pass \{index}")
  }
}

///|
fn GpuState::begin_render_pass(
  self : GpuState,
  request : BeginRenderPassRequest,
) -> UInt32 raise GpuError {
  for attachment in request.color_attachments {
    if attachment is Some(attachment) {
      self.views.get(attachment.view) |> ignore
      if attachment.resolve_target is Some(resolve) {
        self.views.get(resolve) |> ignore
      }
    }
  }
  if request.depth_stencil_attachment is Some(depth) {
    self.views.get(depth.view) |> ignore
  }
  if request.timestamp_writes is Some(writes) {
    self.query_sets.get(writes.query_set) |> ignore
  }
  if request.occlusion_query_set is Some(query_set) {
    ensure(
      self.query_sets.get(query_set).type_ == Occlusion,
      "occlusionQuerySet needs an occlusion query set",
    )
  }
  let record = self.encoder(request.encoder)
  let index = record.ops.length()
  record.ops.push(
    RenderOp({
      label: request.label,
      color_attachments: request.color_attachments,
      depth_stencil_attachment: request.depth_stencil_attachment,
      timestamp_writes: request.timestamp_writes,
      occlusion_query_set: request.occlusion_query_set,
      finished: false,
      commands: [],
    }),
  )
  index.reinterpret_as_uint()
}

///|
fn GpuState::begin_compute_pass(
  self : GpuState,
  request : BeginComputePassRequest,
) -> UInt32 raise GpuError {
  if request.timestamp_writes is Some(writes) {
    self.query_sets.get(writes.query_set) |> ignore
  }
  let record = self.encoder(request.encoder)
  let index = record.ops.length()
  record.ops.push(
    ComputeOp({
      label: request.label,
      timestamp_writes: request.timestamp_writes,
      finished: false,
      commands: [],
    }),
  )
  index.reinterpret_as_uint()
}

///|
fn GpuState::record_copy(
  self : GpuState,
  encoder : UInt32,
  copy : CopyCommand,
) -> Unit raise GpuError {
  match copy {
    BufferToBuffer(
      source~,
      source_offset~,
      destination~,
      destination_offset~,
      size~,
    ) => {
      ensure(size > 0, "copyBufferToBuffer size must be nonzero")
      let from = self.buffer_with(
        source,
        BUFFER_COPY_SRC,
        "",
        "was not created with COPY_SRC",
      )
      if !(source_offset + size <= from.size) {
        raise GpuError(
          "copyBufferToBuffer source range \{source_offset}+\{size} exceeds its \{from.size} bytes",
        )
      }
      let to = self.buffer_with(
        destination,
        BUFFER_COPY_DST,
        "",
        "was not created with COPY_DST",
      )
      if !(destination_offset + size <= to.size) {
        raise GpuError(
          "copyBufferToBuffer destination range \{destination_offset}+\{size} exceeds its \{to.size} bytes",
        )
      }
    }
    BufferToTexture(
      buffer~,
      bytes_per_row~,
      texture~,
      origin~,
      width~,
      height~,
      ..
    ) => {
      self.buffer_with(
        buffer,
        BUFFER_COPY_SRC,
        "copyBufferToTexture: ",
        "was not created with COPY_SRC",
      )
      |> ignore
      self.check_texture_copy(
        texture,
        TEXTURE_COPY_DST,
        "copyBufferToTexture",
        origin,
        width,
        height,
      )
      check_rows_layout(bytes_per_row, height, "copyBufferToTexture")
    }
    TextureToBuffer(
      texture~,
      origin~,
      width~,
      height~,
      buffer~,
      bytes_per_row~,
      ..
    ) => {
      self.check_texture_copy(
        texture,
        TEXTURE_COPY_SRC,
        "copyTextureToBuffer",
        origin,
        width,
        height,
      )
      self.buffer_with(
        buffer,
        BUFFER_COPY_DST,
        "copyTextureToBuffer: ",
        "was not created with COPY_DST",
      )
      |> ignore
      check_rows_layout(bytes_per_row, height, "copyTextureToBuffer")
    }
    TextureToTexture(
      source~,
      source_origin~,
      destination~,
      destination_origin~,
      width~,
      height~,
      ..
    ) => {
      self.check_texture_copy(
        source,
        TEXTURE_COPY_SRC,
        "copyTextureToTexture source",
        source_origin,
        width,
        height,
      )
      self.check_texture_copy(
        destination,
        TEXTURE_COPY_DST,
        "copyTextureToTexture destination",
        destination_origin,
        width,
        height,
      )
    }
    ClearBuffer(buffer~, offset~, size~) => {
      let target = self.buffer_with(
        buffer,
        BUFFER_COPY_DST,
        "clearBuffer: ",
        "was not created with COPY_DST",
      )
      let end = match size {
        Some(size) => offset + size
        None => target.size
      }
      if !(end <= target.size) {
        raise GpuError(
          "clearBuffer range \{offset}..\{end} exceeds buffer \{buffer} (\{target.size} bytes)",
        )
      }
      if !(offset % 4 == 0) {
        raise GpuError("clearBuffer offset \{offset} must be a multiple of 4")
      }
    }
  }
  self.encoder(encoder).ops.push(CopyOp(copy))
}

///|
fn GpuState::resolve_query_set(
  self : GpuState,
  request : ResolveQuerySetRequest,
) -> Unit raise GpuError {
  let {
    query_set,
    first_query,
    query_count,
    destination,
    destination_offset,
    ..
  } = request
  ensure(query_count > 0, "resolveQuerySet needs at least one query")
  let set = self.query_sets.get(query_set)
  if !(first_query.to_uint64() + query_count.to_uint64() <=
    set.count.to_uint64()) {
    raise GpuError(
      "resolveQuerySet range \{first_query}+\{query_count} exceeds query set \{query_set} (\{set.count})",
    )
  }
  let target = self.buffer_with(
    destination,
    BUFFER_QUERY_RESOLVE,
    "resolveQuerySet: ",
    "was not created with QUERY_RESOLVE",
  )
  let needed = query_count.to_uint64() * 8
  if !(destination_offset + needed <= target.size) {
    raise GpuError(
      "resolveQuerySet needs \{needed} bytes at \{destination_offset} of buffer \{destination} (\{target.size} bytes)",
    )
  }
  self.encoder(request.encoder).ops.push(ResolveOp(request))
}

///|
/// push/pop balance of one command list.
fn debug_group_error(commands : Array[PassCommand]) -> String? {
  let mut depth = 0
  for command in commands {
    match command {
      PushDebugGroup(_) => depth += 1
      PopDebugGroup => {
        depth -= 1
        if depth < 0 {
          return Some("popDebugGroup with no matching pushDebugGroup")
        }
      }
      _ => ()
    }
  }
  if depth > 0 {
    Some(
      "\{depth} pushDebugGroup \{if depth == 1 { "has" } else { "have" }} no matching popDebugGroup",
    )
  } else {
    None
  }
}

///|
fn require_balanced(commands : Array[PassCommand]) -> Unit raise GpuError {
  if debug_group_error(commands) is Some(message) {
    fail(message)
  }
}

///|
fn GpuState::bundle_push(
  self : GpuState,
  bundle : UInt32,
  command : PassCommand,
) -> Unit raise GpuError {
  let recorded = match self.bundles.items.get(bundle) {
    Some(recorded) => recorded
    None => fail("unknown render bundle handle \{bundle}")
  }
  if !(recorded.commands.length() < BUNDLE_COMMAND_LIMIT) {
    raise GpuError(
      "render bundle command limit (\{BUNDLE_COMMAND_LIMIT}) reached",
    )
  }
  recorded.commands.push(command)
}

///|
fn indirect_draw_check(
  buffer : BufferRecord,
  handle : UInt32,
  offset : UInt64,
  indexed : Bool,
) -> Unit raise GpuError {
  let needed : UInt64 = if indexed { 20 } else { 16 }
  if !(offset + needed <= buffer.size) {
    raise GpuError(
      "the indirect draw command needs \{needed} bytes at \{offset} of buffer \{handle} (\{buffer.size} bytes)",
    )
  }
}

///|
/// Apply one decoded command to its recorder, with webgpu.rs's checks and in
/// its order. Returns the bundle handle for a bundle's `End`.
fn[E : GpuExecutor] GpuState::apply_command(
  self : GpuState,
  executor : E,
  target : StreamTarget,
  command : PassCommand,
) -> UInt32? raise GpuError {
  match target {
    Render(encoder~, pass~) => {
      self.apply_render(encoder, pass, command)
      None
    }
    Compute(encoder~, pass~) => {
      self.apply_compute(executor, encoder, pass, command)
      None
    }
    Bundle(bundle) => self.apply_bundle(bundle, command)
    Encoder(encoder) => {
      self.encoder(encoder).ops.push(MarkerOp(command))
      None
    }
  }
}

///|
fn GpuState::apply_render(
  self : GpuState,
  encoder : UInt32,
  pass : UInt32,
  command : PassCommand,
) -> Unit raise GpuError {
  match command {
    SetPipeline(pipeline) => self.pipelines.get(pipeline) |> ignore
    SetBindGroup(group~, ..) => self.bind_groups.get(group) |> ignore
    SetVertexBuffer(buffer~, offset~, size~, ..) => {
      let bound = self.buffer_with(
        buffer,
        BUFFER_VERTEX,
        "",
        "was not created with VERTEX",
      )
      if size is Some(size) {
        if !(offset + size <= bound.size) {
          raise GpuError(
            "vertex buffer \{buffer} slice \{offset}+\{size} exceeds its \{bound.size} bytes",
          )
        }
      }
    }
    SetIndexBuffer(buffer~, format~, offset~, size~) => {
      let bound = self.buffer_with(
        buffer,
        BUFFER_INDEX,
        "",
        "was not created with INDEX",
      )
      let alignment : UInt64 = match format {
        Uint16 => 2
        Uint32 => 4
      }
      if !(offset % alignment == 0) {
        raise GpuError(
          "index buffer offset \{offset} is not a multiple of \{alignment}",
        )
      }
      if size is Some(size) {
        if !(offset + size <= bound.size) {
          raise GpuError(
            "index buffer \{buffer} slice \{offset}+\{size} exceeds its \{bound.size} bytes",
          )
        }
      }
    }
    DrawIndirect(buffer~, offset~, indexed~) => {
      let bound = self.buffer_with(
        buffer,
        BUFFER_INDIRECT,
        "",
        "was not created with INDIRECT",
      )
      indirect_draw_check(bound, buffer, offset, indexed)
    }
    SetViewport(width~, height~, min_depth~, max_depth~, ..) => {
      if !(width >= 0.0 && height >= 0.0) {
        raise GpuError(
          "a viewport cannot have a negative size (\{width}x\{height})",
        )
      }
      if !(min_depth >= 0.0 &&
        min_depth <= 1.0 &&
        max_depth >= 0.0 &&
        max_depth <= 1.0) {
        raise GpuError(
          "viewport depth bounds \{min_depth}..\{max_depth} must be within 0..1",
        )
      }
    }
    ExecuteBundles(bundles) =>
      for bundle in bundles {
        self.bundles.get(bundle) |> ignore
        self.render_pass(encoder, pass).commands.push(ExecuteBundles([bundle]))
      }
    BeginOcclusionQuery(index) => {
      let recorded = self.render_pass(encoder, pass)
      guard recorded.occlusion_query_set is Some(handle) else {
        fail("beginOcclusionQuery needs occlusionQuerySet on the render pass")
      }
      let count = self.query_sets.get(handle).count
      if !(index < count) {
        raise GpuError(
          "occlusion query \{index} is outside query set \{handle} (\{count} queries)",
        )
      }
    }
    EndOcclusionQuery =>
      ensure(
        self.render_pass(encoder, pass).occlusion_query_set is Some(_),
        "beginOcclusionQuery needs occlusionQuerySet on the render pass",
      )
    End => {
      let recorded = self.render_pass(encoder, pass)
      require_balanced(recorded.commands)
      recorded.finished = true
      return
    }
    _ => ()
  }
  if !(command is ExecuteBundles(_)) {
    self.render_pass(encoder, pass).commands.push(command)
  }
}

///|
fn[E : GpuExecutor] GpuState::apply_compute(
  self : GpuState,
  executor : E,
  encoder : UInt32,
  pass : UInt32,
  command : PassCommand,
) -> Unit raise GpuError {
  match command {
    SetPipeline(pipeline) => self.compute_pipelines.get(pipeline) |> ignore
    SetBindGroup(group~, ..) => self.bind_groups.get(group) |> ignore
    DispatchWorkgroupsIndirect(buffer~, offset~) => {
      let bound = self.buffer_with(
        buffer,
        BUFFER_INDIRECT,
        "",
        "was not created with INDIRECT",
      )
      if !(offset + 12 <= bound.size) {
        raise GpuError(
          "the indirect dispatch needs 12 bytes at \{offset} of buffer \{buffer} (\{bound.size} bytes)",
        )
      }
    }
    DispatchWorkgroups(x~, y~, z~) => {
      let max = self.limits(executor).max_compute_workgroups_per_dimension
      if !(x <= max && y <= max && z <= max) {
        raise GpuError(
          "dispatchWorkgroups(\{x}, \{y}, \{z}) exceeds the device limit (\{max} per dimension)",
        )
      }
      ensure(
        x > 0 && y > 0 && z > 0,
        "dispatchWorkgroups needs at least one workgroup on every axis",
      )
    }
    End => {
      let recorded = self.compute_pass(encoder, pass)
      require_balanced(recorded.commands)
      recorded.finished = true
      return
    }
    _ => ()
  }
  self.compute_pass(encoder, pass).commands.push(command)
}

///|
fn GpuState::apply_bundle(
  self : GpuState,
  bundle : UInt32,
  command : PassCommand,
) -> UInt32? raise GpuError {
  match command {
    SetPipeline(pipeline) => self.pipelines.get(pipeline) |> ignore
    SetBindGroup(group~, ..) => self.bind_groups.get(group) |> ignore
    SetVertexBuffer(buffer~, ..) =>
      self.buffer_with(buffer, BUFFER_VERTEX, "", "was not created with VERTEX")
      |> ignore
    SetIndexBuffer(buffer~, ..) =>
      self.buffer_with(buffer, BUFFER_INDEX, "", "was not created with INDEX")
      |> ignore
    DrawIndirect(buffer~, offset~, indexed~) => {
      let bound = self.buffer_with(
        buffer,
        BUFFER_INDIRECT,
        "",
        "was not created with INDIRECT",
      )
      indirect_draw_check(bound, buffer, offset, indexed)
    }
    End => {
      require_balanced(self.bundles.get(bundle).commands)
      return Some(bundle)
    }
    _ => ()
  }
  self.bundle_push(bundle, command)
  None
}

///|
/// `passCommands`: decode and apply each command in order; the first failure
/// stops the stream and names the command.
fn[E : GpuExecutor] GpuState::pass_commands(
  self : GpuState,
  executor : E,
  target : StreamTarget,
  markers : Array[String]?,
  bytes : BytesView,
) -> UInt32? raise GpuError {
  let reader = CommandReader::new(bytes, markers~)
  let mut reply = None
  let mut ended = false
  let mut index = 0
  while reader.next_command(target) is Some((code, decoded)) {
    if ended {
      raise GpuError("command \{index} follows the end of the stream")
    }
    let command = match decoded {
      Ok(command) => command
      Err(error) => raise command_error(index, code, error)
    }
    let handle = self.apply_command(executor, target, command) catch {
      error => raise command_error(index, code, error)
    }
    if command is End {
      ended = true
      if handle is Some(_) {
        reply = handle
      }
    }
    index += 1
  }
  reply
}

///|
fn summarize_render(out : StringBuilder, pass : RenderPassRecord) -> Unit {
  out.write_string(
    "render[colors=\{pass.color_attachments.length()} depth=\{pass.depth_stencil_attachment is Some(_)} ",
  )
  for command in pass.commands {
    let text = match command {
      SetPipeline(handle) => "pipeline\{handle} "
      SetBindGroup(index~, group~, ..) => "bind\{index}:\{group} "
      SetVertexBuffer(slot~, buffer~, ..) => "vb\{slot}:\{buffer} "
      SetIndexBuffer(buffer~, ..) => "ib:\{buffer} "
      SetViewport(..) => "viewport "
      SetScissorRect(..) => "scissor "
      Draw(vertex_count~, ..) => "draw(\{vertex_count}) "
      DrawIndexed(index_count~, ..) => "drawIndexed(\{index_count}) "
      SetBlendConstant(_) => "blendConstant "
      SetStencilReference(reference) => "stencilRef(\{reference}) "
      DrawIndirect(indexed~, ..) =>
        if indexed {
          "drawIndexedIndirect "
        } else {
          "drawIndirect "
        }
      ExecuteBundles(bundles) =>
        bundles.map(fn(b) { "executeBundle(\{b}) " }).join("")
      PushDebugGroup(_) | PopDebugGroup | InsertDebugMarker(_) => "debug "
      BeginOcclusionQuery(_) => "beginOcclusionQuery "
      EndOcclusionQuery => "endOcclusionQuery "
      _ => ""
    }
    out.write_string(text)
  }
  out.write_string("] ")
}

///|
fn summarize_compute(out : StringBuilder, pass : ComputePassRecord) -> Unit {
  out.write_string("compute[")
  for command in pass.commands {
    let text = match command {
      SetPipeline(handle) => "pipeline\{handle} "
      SetBindGroup(index~, group~, ..) => "bind\{index}:\{group} "
      DispatchWorkgroups(x~, y~, z~) => "dispatch(\{x},\{y},\{z}) "
      DispatchWorkgroupsIndirect(..) => "dispatchIndirect "
      PushDebugGroup(_) | PopDebugGroup | InsertDebugMarker(_) => "debug "
      _ => ""
    }
    out.write_string(text)
  }
  out.write_string("] ")
}

///|
/// What an encoder recorded, in order (`lastEncoderSummary`): a draw that
/// silently produces nothing leaves no error, so this is how to tell.
fn summarize_encoder(record : EncoderRecord) -> String {
  let out = StringBuilder()
  for op in record.ops {
    match op {
      CopyOp(BufferToBuffer(size~, ..)) =>
        out.write_string("copyBufferToBuffer(\{size}) ")
      CopyOp(BufferToTexture(width~, height~, ..)) =>
        out.write_string("copyBufferToTexture(\{width}x\{height}) ")
      CopyOp(TextureToBuffer(width~, height~, ..)) =>
        out.write_string("copyTextureToBuffer(\{width}x\{height}) ")
      CopyOp(TextureToTexture(width~, height~, ..)) =>
        out.write_string("copyTextureToTexture(\{width}x\{height}) ")
      CopyOp(ClearBuffer(..)) => out.write_string("clearBuffer ")
      RenderOp(pass) => summarize_render(out, pass)
      ComputeOp(pass) => summarize_compute(out, pass)
      ResolveOp(request) =>
        out.write_string("resolveQuerySet(\{request.query_count}) ")
      MarkerOp(_) => out.write_string("debug ")
    }
  }
  let text = out.to_string()
  if text.is_empty() {
    "empty"
  } else {
    text
  }
}

///|
fn GpuState::check_copy_resources(
  self : GpuState,
  copy : CopyCommand,
) -> Unit raise GpuError {
  match copy {
    BufferToBuffer(source~, destination~, ..) => {
      self.buffers.get(source) |> ignore
      self.buffers.get(destination) |> ignore
    }
    BufferToTexture(buffer~, texture~, ..)
    | TextureToBuffer(buffer~, texture~, ..) => {
      self.buffers.get(buffer) |> ignore
      self.texture_info(texture) |> ignore
    }
    TextureToTexture(source~, destination~, ..) => {
      self.texture_info(source) |> ignore
      self.texture_info(destination) |> ignore
    }
    ClearBuffer(buffer~, ..) => self.buffers.get(buffer) |> ignore
  }
}

///|
fn[E : GpuExecutor] GpuState::replay_render_command(
  self : GpuState,
  executor : E,
  encoder : UInt32,
  command : PassCommand,
) -> Unit raise GpuError {
  match command {
    SetPipeline(pipeline) => self.pipelines.get(pipeline) |> ignore
    SetBindGroup(group~, ..) => self.bind_groups.get(group) |> ignore
    SetVertexBuffer(buffer~, ..)
    | SetIndexBuffer(buffer~, ..)
    | DrawIndirect(buffer~, ..) => self.buffers.get(buffer) |> ignore
    ExecuteBundles(bundles) => {
      for bundle in bundles {
        for inner in self.bundles.get(bundle).commands {
          self.replay_render_command(executor, encoder, inner)
        }
      }
      return
    }
    _ => ()
  }
  executor.render_command(encoder, command)
}

///|
fn[E : GpuExecutor] GpuState::replay_render(
  self : GpuState,
  executor : E,
  encoder : UInt32,
  pass : RenderPassRecord,
) -> Unit raise GpuError {
  for attachment in pass.color_attachments {
    if attachment is Some(attachment) {
      self.views.get(attachment.view) |> ignore
      if attachment.resolve_target is Some(resolve) {
        self.views.get(resolve) |> ignore
      }
    }
  }
  // WebGPU ignores ops for an aspect the format lacks (three.js sends a
  // stencil clear for depth24plus); webgpu.h rejects them.
  let depth_stencil_attachment = match pass.depth_stencil_attachment {
    Some(attachment) => {
      let format = self.views.get(attachment.view).texture_format
      Some({
        view: attachment.view,
        depth: if format.has_depth_aspect() {
          attachment.depth
        } else {
          None
        },
        stencil: if format.has_stencil_aspect() {
          attachment.stencil
        } else {
          None
        },
      })
    }
    None => None
  }
  if pass.timestamp_writes is Some(writes) {
    self.query_sets.get(writes.query_set) |> ignore
  }
  if pass.occlusion_query_set is Some(set) {
    self.query_sets.get(set) |> ignore
  }
  executor.begin_render_pass(encoder, {
    label: pass.label,
    color_attachments: pass.color_attachments,
    depth_stencil_attachment,
    timestamp_writes: pass.timestamp_writes,
    occlusion_query_set: pass.occlusion_query_set,
  })
  for command in pass.commands {
    self.replay_render_command(executor, encoder, command)
  }
  executor.end_render_pass(encoder)
}

///|
fn[E : GpuExecutor] GpuState::replay_compute(
  self : GpuState,
  executor : E,
  encoder : UInt32,
  pass : ComputePassRecord,
) -> Unit raise GpuError {
  if pass.timestamp_writes is Some(writes) {
    self.query_sets.get(writes.query_set) |> ignore
  }
  executor.begin_compute_pass(encoder, {
    label: pass.label,
    timestamp_writes: pass.timestamp_writes,
  })
  for command in pass.commands {
    match command {
      SetPipeline(pipeline) => self.compute_pipelines.get(pipeline) |> ignore
      SetBindGroup(group~, ..) => self.bind_groups.get(group) |> ignore
      DispatchWorkgroupsIndirect(buffer~, ..) =>
        self.buffers.get(buffer) |> ignore
      _ => ()
    }
    executor.compute_command(encoder, command)
  }
  executor.end_compute_pass(encoder)
}

///|
/// Replay the recording into the executor and hand back a command buffer.
fn[E : GpuExecutor] GpuState::encoder_finish(
  self : GpuState,
  executor : E,
  encoder : UInt32,
) -> UInt32 raise GpuError {
  let markers = []
  for op in self.encoder(encoder).ops {
    if op is MarkerOp(marker) {
      markers.push(marker)
    }
  }
  require_balanced(markers)
  let record = self.encoders.remove(encoder)
  self.encoder_summaries.push(summarize_encoder(record))
  while self.encoder_summaries.length() > ENCODER_SUMMARY_HISTORY {
    self.encoder_summaries.remove(0) |> ignore
  }
  executor.begin_encoder(encoder, record.label)
  for op in record.ops {
    match op {
      CopyOp(copy) => {
        self.check_copy_resources(copy)
        executor.encode_copy(encoder, copy)
      }
      RenderOp(pass) => self.replay_render(executor, encoder, pass)
      ComputeOp(pass) => self.replay_compute(executor, encoder, pass)
      ResolveOp(request) => {
        self.query_sets.get(request.query_set) |> ignore
        self.buffers.get(request.destination) |> ignore
        executor.resolve_query_set(
          encoder,
          request.query_set,
          request.first_query,
          request.query_count,
          request.destination,
          request.destination_offset,
        )
      }
      MarkerOp(marker) => executor.encoder_debug_marker(encoder, marker)
    }
  }
  let command_buffer = self.command_buffers.insert(())
  errdefer self.command_buffers.discard(command_buffer)
  executor.finish_encoder(encoder, command_buffer)
  command_buffer
}

///|
fn GpuState::submit(
  self : GpuState,
  command_buffers : Array[UInt32],
) -> Unit raise GpuError {
  if !(self.deferred.length() + command_buffers.length() <=
    DEFERRED_BUFFER_LIMIT) {
    raise GpuError(
      "deferred GPU command buffer limit (\{DEFERRED_BUFFER_LIMIT}) reached",
    )
  }
  for handle in command_buffers {
    self.command_buffers.remove(handle) |> ignore
    self.deferred.push(handle)
  }
  self.submit_serial = self.submit_serial + 1
}
