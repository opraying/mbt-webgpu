///|
/// - **Overlay**: higher-order
/// One guest call: `Gpu.dispatch(op, args, bytes?)`. `args` is the JSON the
/// guest sent (empty means `null`), `bytes` the bulk payload (WGSL, buffer
/// contents, a `passCommands` or `writeBuffers` stream). A failure answers
/// `{"__error": "gpu.<op>: ..."}`; a device error the op's error scope caught
/// rides along as `__gpuError` on the op's normal reply.
pub fn[E : GpuExecutor] dispatch(
  state : GpuState,
  executor : E,
  op : String,
  args : String,
  bytes : BytesView,
) -> DispatchReply {
  let parsed : Json = if args.is_empty() {
    Json::null()
  } else {
    @json.parse(args) catch {
      error => return Str(error_json("gpu.\{op}: bad arguments: \{error}"))
    }
  }
  let failed = fn(error : GpuError) {
    Str(error_json("gpu.\{op}: \{error.message()}"))
  }
  match op {
    "readBuffer" | "readRegionRgba" | "readTextureRgba" =>
      return Bytes(read_bytes(state, executor, op, parsed, bytes)) catch {
        error => failed(error)
      }
    "mapReadPoll" => {
      let polled = try {
        let id = match decode_request(op, parsed, bytes) {
          MapReadPoll(id~) => id
          _ => abort("mapReadPoll decodes to MapReadPoll")
        }
        state.map_read_poll(executor, id)
      } catch {
        error => return failed(error)
      }
      return match polled {
        Some(data) => Bytes(data)
        None => Str("{\"pending\":true}")
      }
    }
    _ => ()
  }
  executor.begin_error_scope()
  let result = Ok(
    apply(state, executor, decode_request(op, parsed, bytes), bytes),
  ) catch {
    error => Err(error)
  }
  let caught = executor.end_error_scope()
  match result {
    Ok(reply) => {
      let reply = match caught.get(0) {
        Some(error) => attach_gpu_error(reply, op, error)
        None => reply
      }
      Str(reply.stringify())
    }
    Err(error) => failed(error)
  }
}

///|
fn[E : GpuExecutor] read_bytes(
  state : GpuState,
  executor : E,
  op : String,
  args : Json,
  bytes : BytesView,
) -> Bytes raise GpuError {
  match decode_request(op, args, bytes) {
    ReadBuffer(handle~, offset~, size~) =>
      state.read_buffer(executor, handle, offset, size)
    ReadRegionRgba(region~) => {
      let record = state.region_record(region)
      let (width, height) = record.pixel
      rgba_readback(
        width,
        height,
        executor.read_region_rgba8(region, width, height),
      )
    }
    ReadTextureRgba(texture~) => {
      let (width, height, _, _) = state.texture_info(texture)
      rgba_readback(
        width,
        height,
        executor.read_texture_rgba8(texture, width, height),
      )
    }
    _ => abort("read_bytes only serves byte ops")
  }
}

///|
/// The JSON ops. `bytes` is the payload of `writeBuffer`, `writeBuffers`,
/// `writeTexture` and `passCommands`.
fn[E : GpuExecutor] apply(
  state : GpuState,
  executor : E,
  request : GpuRequest,
  bytes : BytesView,
) -> Json raise GpuError {
  match request {
    Probe(facts~) =>
      if facts {
        let reply = probe_json(state.device_facts(executor))
        if reply is Object(map) {
          map["format"] = Json::string(state.canvas_format.name())
        }
        reply
      } else {
        { "available": true }
      }
    CreateRegion(width~, height~, node_id~) => {
      let handle = state.create_region(executor, width, height, node_id~)
      let reply = region_size_json(handle, state.region_record(handle))
      reply["format"] = Json::string(state.canvas_format.name())
      Json::object(reply)
    }
    ResizeRegion(handle~, width~, height~) => {
      state.resize_region(executor, handle, width, height)
      Json::object(region_size_json(handle, state.region_record(handle)))
    }
    DestroyRegion(handle~) => {
      state.destroy_region(executor, handle)
      {}
    }
    RegionView(region~, descriptor~) =>
      handle_reply(state.region_view(executor, region, descriptor))
    ConfigureRegion(request) => {
      state.configure_region(executor, request)
      let region = state.region_record(request.handle)
      {
        "format": Json::string(region.format.name()),
        "pixelWidth": num(region.pixel.0),
        "pixelHeight": num(region.pixel.1),
      }
    }
    ReadRegionRgba(..)
    | ReadTextureRgba(..)
    | ReadBuffer(..)
    | MapReadPoll(..) => abort("byte ops are answered before apply")
    ReadRegionPixel(region~, x~, y~) => {
      let record = state.region_record(region)
      ensure(
        x < record.pixel.0 && y < record.pixel.1,
        "texel (\{x}, \{y}) is outside region \{region} (\{record.pixel.0}, \{record.pixel.1})",
      )
      let texel = executor.read_region_pixel(region, x, y)
      ensure(texel.length() >= 4, "the backend returned no texel")
      {
        "rgba": Json::array([
          Json::number(texel[0].to_double()),
          Json::number(texel[1].to_double()),
          Json::number(texel[2].to_double()),
          Json::number(texel[3].to_double()),
        ]),
      }
    }
    CreateShader(label~, code~) => {
      let handle = state.shaders.insert(scan_entry_points(code))
      errdefer state.shaders.discard(handle)
      executor.create_shader(handle, label, code)
      handle_reply(handle)
    }
    ShaderEntryPoints(shader~) => {
      let points = state.shaders.get(shader)
      {
        "vertex": strings_json(points.vertex),
        "fragment": strings_json(points.fragment),
      }
    }
    ShaderCompilationInfo(shader~) => {
      state.shaders.get(shader) |> ignore
      compilation_info_json(executor.shader_compilation_info(shader))
    }
    CreateBindGroupLayout(desc) =>
      handle_reply(state.create_bind_group_layout(executor, desc))
    CreatePipelineLayout(desc) =>
      handle_reply(state.create_pipeline_layout(executor, desc))
    PipelineBindGroupLayout(compute~, pipeline~, index~) =>
      handle_reply(state.pipeline_bind_group_layout(compute, pipeline, index))
    CreateBindGroup(desc) =>
      handle_reply(state.create_bind_group(executor, desc))
    CreateRenderPipeline(request) =>
      handle_reply(state.create_render_pipeline(executor, request))
    CreateComputePipeline(request) =>
      handle_reply(state.create_compute_pipeline(executor, request))
    CreateBuffer(request) =>
      handle_reply(state.create_buffer(executor, request))
    WriteBuffer(handle~, offset~) => {
      state.write_buffer(executor, handle, offset, bytes)
      { "written": Json::number(bytes.length().to_double()) }
    }
    WriteBuffers => {
      let written = state.write_buffers(executor, bytes)
      { "written": num64(written) }
    }
    MapReadBegin(handle~, offset~, size~) =>
      { "id": num(state.map_read_begin(executor, handle, offset, size)) }
    MapReadCancel(id~) => {
      if state.pending_maps.contains(id) {
        state.pending_maps.remove(id) |> ignore
        executor.map_read_cancel(id)
      }
      {}
    }
    DestroyBuffer(handle~) => {
      state.destroy_buffer(executor, handle)
      {}
    }
    CreateTexture(request) =>
      handle_reply(state.create_texture(executor, request))
    TextureView(texture~, descriptor~) =>
      handle_reply(state.texture_view(executor, texture, descriptor))
    DestroyTexture(texture~) => {
      state.destroy_texture(executor, texture)
      {}
    }
    CreateSampler(desc) => {
      let handle = state.samplers.insert(())
      errdefer state.samplers.discard(handle)
      executor.create_sampler(handle, desc)
      handle_reply(handle)
    }
    WriteTexture(request) => {
      state.write_texture(executor, request, bytes)
      { "written": Json::number(bytes.length().to_double()) }
    }
    CreateQuerySet(desc) => handle_reply(state.create_query_set(executor, desc))
    CreateEncoder(label~) =>
      handle_reply(state.encoders.insert({ label, ops: [], }))
    BeginRenderPass(request) =>
      { "pass": num(state.begin_render_pass(request)) }
    BeginComputePass(request) =>
      { "pass": num(state.begin_compute_pass(request)) }
    Copy(encoder~, copy~) => {
      state.record_copy(encoder, copy)
      {}
    }
    ResolveQuerySet(request) => {
      state.resolve_query_set(request)
      {}
    }
    EncoderFinish(encoder~) =>
      handle_reply(state.encoder_finish(executor, encoder))
    CreateRenderBundleEncoder(..) =>
      handle_reply(state.bundles.insert({ commands: [], }))
    PassCommands(target~, debug_markers~) =>
      match state.pass_commands(executor, target, debug_markers, bytes) {
        Some(handle) => handle_reply(handle)
        None => {}
      }
    Submit(command_buffers~) => {
      state.submit(command_buffers)
      {
        "deferred": Json::number(state.deferred.length().to_double()),
        "serial": num64(state.submit_serial),
      }
    }
    SubmitFrameBatch => execute_frame_batch(state, executor, bytes)
    SubmittedWorkDone => {
      executor.poll()
      let completed = executor.completed_serial()
      if completed > state.completed_serial {
        state.completed_serial = completed
      }
      {
        "submitted": num64(state.submit_serial),
        "flushed": num64(state.flushed_serial),
        "completed": num64(state.completed_serial),
      }
    }
    TakeErrors => {
      executor.poll()
      state.collect_uncaptured(executor)
      let drained = state.guest_errors.map(fn(report) -> Json {
        {
          "type": Json::string(report.kind.name()),
          "message": Json::string(report.message),
        }
      })
      state.guest_errors.clear()
      { "errors": Json::array(drained) }
    }
    LastEncoderSummary =>
      { "summary": Json::string(state.encoder_summaries.join("; ")) }
    DeferredCount =>
      { "deferred": Json::number(state.deferred.length().to_double()) }
  }
}
