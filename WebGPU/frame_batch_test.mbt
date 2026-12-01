///|
test "HGP1 multi-pass render + compute frame roundtrips bit-for-bit and validates malformed payloads" {
  let render_cmds : Array[@WebGPU.BatchPassCommand] = [
    SetPipeline(pipeline_id=101U),
    SetBindGroup(slot=0U, group_id=201U, dynamic_offsets=[64U, 256U]),
    SetVertexBuffer(slot=0U, buf_id=11U, offset=128.0, size=4096.0),
    SetIndexBuffer(
      buf_id=12U,
      format=@WebGPU.IndexFormat::Uint32,
      offset=0.0,
      size=1024.0,
    ),
    Draw(vertex_count=6U, instance_count=2U, first_vertex=0U, first_instance=0U),
    DrawIndexed(
      index_count=36U,
      instance_count=1U,
      first_index=0U,
      base_vertex=-4,
      first_instance=0U,
    ),
    End,
  ]
  let compute_cmds : Array[@WebGPU.BatchPassCommand] = [
    SetPipeline(pipeline_id=301U),
    SetBindGroup(slot=0U, group_id=401U, dynamic_offsets=[]),
    Dispatch(x=8U, y=4U, z=1U),
    End,
  ]
  let batch : @WebGPU.FrameBatch = {
    version: @WebGPU.HGP1_VERSION,
    ops: [
      WriteBuffer(
        buf_id=11U,
        offset=64UL,
        payload=Bytes::makei(16, fn(i) { (i + 1).to_byte() }),
      ),
      AcquireRegionView(view_slot_id=0U, region_id=7U, label="main-surface"),
      BeginRenderPass(
        encoder_id=1U,
        pass_id=10U,
        color_attachments=[
          {
            view: SurfaceViewSlot(0U),
            resolve_target: Some(99U),
            load_op: @WebGPU.LoadOp::Clear,
            store_op: @WebGPU.StoreOp::Store,
            clear_r: 0.125,
            clear_g: 0.25,
            clear_b: 0.5,
            clear_a: 1.0,
          },
        ],
        depth_stencil=Some({
          view: TextureView(55U),
          depth_load_op: @WebGPU.BatchDepthStencilLoadOp::Clear,
          depth_store_op: @WebGPU.BatchDepthStencilStoreOp::Store,
          depth_clear_value: Float::from_double(1.0),
          depth_read_only: false,
          stencil_load_op: @WebGPU.BatchDepthStencilLoadOp::Undefined,
          stencil_store_op: @WebGPU.BatchDepthStencilStoreOp::Discard,
          stencil_clear_value: 0U,
          stencil_read_only: true,
        }),
      ),
      PassCommands(
        pass_id=10U,
        words=@WebGPU.encode_batch_pass_commands(render_cmds),
      ),
      EndPassAndFinish(encoder_id=1U, pass_id=10U, command_buffer_id=501U),
      BeginComputePass(encoder_id=2U, pass_id=20U, label="blur-pass"),
      PassCommands(
        pass_id=20U,
        words=@WebGPU.encode_batch_pass_commands(compute_cmds),
      ),
      EndPassAndFinish(encoder_id=2U, pass_id=20U, command_buffer_id=502U),
      QueueSubmit(command_buffer_ids=[501U, 502U], present_region_ids=[7U]),
    ],
  }
  let encoded = @WebGPU.encode_frame_batch(batch)
  assert_eq(encoded[0], @WebGPU.HGP1_MAGIC_0)
  assert_eq(encoded[1], @WebGPU.HGP1_MAGIC_1)
  assert_eq(encoded[2], @WebGPU.HGP1_MAGIC_2)
  assert_eq(encoded[3], @WebGPU.HGP1_MAGIC_3)
  let decoded = @WebGPU.decode_frame_batch(encoded[:])
  assert_eq(decoded, batch)
  assert_eq(@WebGPU.encode_frame_batch(decoded), encoded)
  assert_eq(@WebGPU.bridge_validate_frame_batch(encoded), 9)
  assert_eq(@WebGPU.bridge_roundtrip_frame_batch(encoded), encoded)

  assert_eq(@WebGPU.bridge_validate_frame_batch(b""), -1)
  assert_eq(@WebGPU.bridge_validate_frame_batch(b"HGP"), -1)
  assert_eq(
    @WebGPU.bridge_validate_frame_batch(b"NOPE\x01\x00\x00\x00\x00\x00\x00\x00"),
    -1,
  )
  assert_true(@WebGPU.bridge_last_error().contains("InvalidMagic"))
  assert_eq(
    @WebGPU.bridge_validate_frame_batch(b"HGP1\x02\x00\x00\x00\x00\x00\x00\x00"),
    -1,
  )
  assert_true(@WebGPU.bridge_last_error().contains("UnsupportedVersion"))
  assert_eq(
    @WebGPU.bridge_validate_frame_batch(
      b"HGP1\x01\x00\x00\x00\x01\x00\x00\x00\x7f",
    ),
    -1,
  )
  assert_true(@WebGPU.bridge_last_error().contains("UnknownOpTag"))
  assert_eq(
    @WebGPU.bridge_validate_frame_batch(
      b"HGP1\x01\x00\x00\x00\x00\x00\x00\x00\xff",
    ),
    -1,
  )
  assert_true(@WebGPU.bridge_last_error().contains("TrailingBytes"))
}

///|
test "submitFrameBatch executes WriteBuffer + AcquireRegionView + RenderPass + QueueSubmit in 1 FFI hop" {
  let exec = @WebGPU.FakeExecutor::new()
  let state = @WebGPU.GpuState::new()

  let region = match
    @WebGPU.dispatch(
      state, exec, "createRegion", "{\"width\":64,\"height\":48}", b"",
    ) {
    @WebGPU.DispatchReply::Str(s) =>
      match @json.parse(s) {
        Object(m) =>
          match m.get("handle") {
            Some(Number(n, ..)) => n.to_uint()
            _ => fail("missing region handle")
          }
        _ => fail("bad reply")
      }
    _ => fail("unexpected bytes reply")
  }
  let buf = match
    @WebGPU.dispatch(
      state, exec, "createBuffer", "{\"label\":\"vbo\",\"size\":64,\"usage\":40,\"mappedAtCreation\":false}",
      b"",
    ) {
    @WebGPU.DispatchReply::Str(s) =>
      match @json.parse(s) {
        Object(m) =>
          match m.get("handle") {
            Some(Number(n, ..)) => n.to_uint()
            _ => fail("missing buf handle")
          }
        _ => fail("bad reply")
      }
    _ => fail("unexpected bytes reply")
  }
  let shader = match
    @WebGPU.dispatch(
      state, exec, "createShader", "{\"label\":\"s\",\"code\":\"@vertex fn vs_main() -> @builtin(position) vec4f { return vec4f(0.0); } @fragment fn fs_main() -> @location(0) vec4f { return vec4f(1.0); }\"}",
      b"",
    ) {
    @WebGPU.DispatchReply::Str(s) =>
      match @json.parse(s) {
        Object(m) =>
          match m.get("handle") {
            Some(Number(n, ..)) => n.to_uint()
            _ => fail("missing shader handle")
          }
        _ => fail("bad reply")
      }
    _ => fail("unexpected bytes reply")
  }
  let layout = match
    @WebGPU.dispatch(
      state, exec, "createPipelineLayout", "{\"label\":null,\"bindGroupLayouts\":[]}",
      b"",
    ) {
    @WebGPU.DispatchReply::Str(s) =>
      match @json.parse(s) {
        Object(m) =>
          match m.get("handle") {
            Some(Number(n, ..)) => n.to_uint()
            _ => fail("missing layout")
          }
        _ => fail("bad reply")
      }
    _ => fail("unexpected bytes reply")
  }
  let pipe = match
    @WebGPU.dispatch(
      state,
      exec,
      "createRenderPipeline",
      "{\"label\":null,\"layout\":\{layout},\"vertexModule\":\{shader},\"vertexEntry\":null,\"fragmentModule\":\{shader},\"fragmentEntry\":null,\"targetFormat\":\"rgba8unorm\",\"targets\":[{\"format\":\"rgba8unorm\",\"blend\":null,\"writeMask\":15}],\"depthStencil\":null,\"multisample\":null,\"topology\":\"triangle-list\",\"stripIndexFormat\":null,\"cullMode\":null,\"frontFace\":null,\"unclippedDepth\":false,\"vertexBuffers\":[{\"arrayStride\":16,\"stepMode\":\"vertex\",\"attributes\":[{\"shaderLocation\":0,\"offset\":0,\"format\":\"float32x4\"}]}]}",
      b"",
    ) {
    @WebGPU.DispatchReply::Str(s) =>
      match @json.parse(s) {
        Object(m) =>
          match m.get("handle") {
            Some(Number(n, ..)) => n.to_uint()
            _ => fail("missing pipeline")
          }
        _ => fail("bad reply")
      }
    _ => fail("unexpected bytes reply")
  }

  let wire = @WebGPU.encode_frame_batch({
    version: @WebGPU.HGP1_VERSION,
    ops: [
      WriteBuffer(
        buf_id=buf,
        offset=0UL,
        payload=b"\x01\x02\x03\x04\x05\x06\x07\x08",
      ),
      AcquireRegionView(view_slot_id=0U, region_id=region, label=""),
      BeginRenderPass(
        encoder_id=1U,
        pass_id=1U,
        color_attachments=[
          {
            view: SurfaceViewSlot(0U),
            resolve_target: None,
            load_op: @WebGPU.LoadOp::Clear,
            store_op: @WebGPU.StoreOp::Store,
            clear_r: 0.0,
            clear_g: 0.0,
            clear_b: 0.0,
            clear_a: 1.0,
          },
        ],
        depth_stencil=None,
      ),
      PassCommands(
        pass_id=1U,
        words=@WebGPU.encode_batch_pass_commands([
          SetViewport(
            x=0.0,
            y=0.0,
            width=64.0,
            height=48.0,
            min_depth=0.0,
            max_depth=1.0,
          ),
          SetPipeline(pipeline_id=pipe),
          SetVertexBuffer(slot=0U, buf_id=buf, offset=0.0, size=-1.0),
          Draw(
            vertex_count=3U,
            instance_count=1U,
            first_vertex=0U,
            first_instance=0U,
          ),
          End,
        ]),
      ),
      EndPassAndFinish(encoder_id=1U, pass_id=1U, command_buffer_id=100U),
      QueueSubmit(command_buffer_ids=[100U], present_region_ids=[region]),
    ],
  })

  let reply = match
    @WebGPU.dispatch(state, exec, "submitFrameBatch", "{}", wire[:]) {
    @WebGPU.DispatchReply::Str(s) => @json.parse(s)
    _ => fail("unexpected bytes reply")
  }
  assert_eq(reply, @json.parse("{\"ops\":6,\"deferred\":1,\"serial\":1}"))
  state.flush_deferred(exec)
  assert_eq(state.deferred_count(), 0)
  assert_eq(exec.render_passes.length(), 1)
  assert_eq(exec.commands.length(), 4)
  assert_eq(exec.submits.length(), 1)
}
