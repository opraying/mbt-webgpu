///|
test "a render stream decodes the commands webgpu.ts records" {
  // recordPipeline, recordBindGroup (one dynamic offset), recordVertexBuffer
  // (size omitted: -1), recordIndexBuffer (uint32: 1), drawIndexed with a
  // negative baseVertex, setViewport, setScissorRect, setBlendConstant,
  // setStencilReference, executeBundles, drawIndirect, debug markers,
  // occlusion queries, end().
  let bytes = stream([
    op(OP_SET_PIPELINE),
    7,
    op(OP_SET_BIND_GROUP),
    0,
    3,
    1,
    256,
    op(OP_SET_VERTEX_BUFFER),
    0,
    5,
    0,
    -1,
    op(OP_SET_INDEX_BUFFER),
    6,
    1,
    4,
    12,
    op(OP_DRAW_INDEXED),
    6,
    1,
    0,
    -2,
    0,
    op(OP_SET_VIEWPORT),
    0,
    0,
    320,
    200,
    0,
    1,
    op(OP_SET_SCISSOR),
    1,
    2,
    300,
    100,
    op(OP_SET_BLEND_CONSTANT),
    0.5,
    0,
    0,
    1,
    op(OP_SET_STENCIL_REFERENCE),
    1,
    op(OP_EXECUTE_BUNDLES),
    2,
    9,
    10,
    op(OP_DRAW_INDIRECT),
    11,
    16,
    1,
    op(OP_PUSH_DEBUG_GROUP),
    0,
    op(OP_INSERT_DEBUG_MARKER),
    1,
    op(OP_POP_DEBUG_GROUP),
    op(OP_BEGIN_OCCLUSION_QUERY),
    2,
    op(OP_END_OCCLUSION_QUERY),
    op(OP_DRAW),
    3,
    1,
    0,
    0,
    op(OP_END),
  ])
  let commands = decode_pass_commands(
    Render(encoder=1, pass=0),
    bytes,
    markers=Some(["frame", "draw"]),
  )
  let expected : Array[PassCommand] = [
    SetPipeline(7),
    SetBindGroup(index=0, group=3, dynamic_offsets=[256]),
    SetVertexBuffer(slot=0, buffer=5, offset=0, size=None),
    SetIndexBuffer(buffer=6, format=Uint32, offset=4, size=Some(12)),
    DrawIndexed(
      index_count=6,
      instance_count=1,
      first_index=0,
      base_vertex=-2,
      first_instance=0,
    ),
    SetViewport(x=0, y=0, width=320, height=200, min_depth=0, max_depth=1),
    SetScissorRect(x=1, y=2, width=300, height=100),
    SetBlendConstant({ r: 0.5, g: 0, b: 0, a: 1, }),
    SetStencilReference(1),
    ExecuteBundles([9, 10]),
    DrawIndirect(buffer=11, offset=16, indexed=true),
    PushDebugGroup("frame"),
    InsertDebugMarker("draw"),
    PopDebugGroup,
    BeginOcclusionQuery(2),
    EndOcclusionQuery,
    Draw(vertex_count=3, instance_count=1, first_vertex=0, first_instance=0),
    End,
  ]
  assert_eq(commands, expected)
}

///|
test "compute and bundle streams decode their subsets" {
  let compute = decode_pass_commands(
    Compute(encoder=2, pass=1),
    stream([
      op(OP_SET_PIPELINE),
      4,
      op(OP_SET_BIND_GROUP),
      0,
      8,
      0,
      op(OP_DISPATCH),
      4,
      1,
      1,
      op(OP_DISPATCH_INDIRECT),
      12,
      0,
      op(OP_END),
    ]),
  )
  assert_eq(compute, [
    SetPipeline(4),
    SetBindGroup(index=0, group=8, dynamic_offsets=[]),
    DispatchWorkgroups(x=4, y=1, z=1),
    DispatchWorkgroupsIndirect(buffer=12, offset=0),
    End,
  ])
  // Trailing operands a stream omits take the JSON defaults.
  let bundle = decode_pass_commands(Bundle(3), stream([op(OP_DRAW), 3]))
  assert_eq(bundle, [
    Draw(vertex_count=3, instance_count=1, first_vertex=0, first_instance=0),
  ])
}

///|
test "a stream error names the command index and method" {
  let render = Render(encoder=1, pass=0)
  let message = fn(target : StreamTarget, words : Array[Double]) -> String {
    match attempt(() => decode_pass_commands(target, stream(words))) {
      Err(error) => error
      Ok(_) => "decoded"
    }
  }
  assert_eq(
    message(render, [op(OP_SET_STENCIL_REFERENCE), 1, op(OP_DRAW), 0.0 / 0.0]),
    "command 1 (draw): missing vertexCount",
  )
  assert_eq(
    message(render, [op(OP_DISPATCH), 1, 1, 1]),
    "command 0 (dispatchWorkgroups): dispatchWorkgroups is not a render pass command",
  )
  assert_eq(
    message(Compute(encoder=1, pass=0), [op(OP_SET_VIEWPORT), 0, 0, 1, 1, 0, 1]),
    "command 0 (setViewport): setViewport is not a compute pass command",
  )
  assert_eq(
    message(Encoder(1), [op(OP_DRAW), 3, 1, 0, 0]),
    "command 0 (draw): draw is not a command encoder command",
  )
  assert_eq(
    message(Bundle(1), [op(OP_SET_SCISSOR), 0, 0, 1, 1]),
    "command 0 (setScissorRect): setScissorRect is not a render bundle command",
  )
  assert_eq(
    message(render, [op(OP_SET_BIND_GROUP), 0]),
    "command 0 (setBindGroup): missing group (stream truncated)",
  )
  assert_eq(
    message(render, [op(OP_SET_BIND_GROUP), 0, 1, 5, 7]),
    "command 0 (setBindGroup): dynamicOffsets has 5 entries but the stream ends first",
  )
  assert_eq(
    message(render, [op(OP_SET_INDEX_BUFFER), 1, 2, 0, -1]),
    "command 0 (setIndexBuffer): unsupported index format code 2",
  )
  assert_eq(
    message(render, [op(OP_END), op(OP_DRAW), 3]),
    "command 1 follows the end of the stream",
  )
  assert_eq(message(render, [99]), "command 0 (unknown): unknown opcode")
  assert_eq(
    message(render, [op(OP_PUSH_DEBUG_GROUP), 0]),
    "command 0 (pushDebugGroup): debug marker command without a marker table",
  )
  assert_eq(
    message(Compute(encoder=1, pass=0), [op(OP_BEGIN_OCCLUSION_QUERY), 0]),
    "command 0 (beginOcclusionQuery): occlusion queries belong to a render pass",
  )
  let partial = attempt(fn() raise GpuError {
    decode_pass_commands(render, b"\x00\x00\x00\x00\x00")
  })
  assert_eq(partial, Err("command stream is 5 bytes, not whole f64s"))
}

///|
test "an encoder stream carries only debug markers" {
  let commands = decode_pass_commands(
    Encoder(4),
    stream([op(OP_PUSH_DEBUG_GROUP), 0, op(OP_POP_DEBUG_GROUP)]),
    markers=Some(["upload"]),
  )
  assert_eq(commands, [PushDebugGroup("upload"), PopDebugGroup])
  let out_of_range = attempt(fn() raise GpuError {
    decode_pass_commands(
      Encoder(4),
      stream([op(OP_INSERT_DEBUG_MARKER), 3]),
      markers=Some(["only"]),
    )
  })
  assert_eq(
    out_of_range,
    Err(
      "command 0 (insertDebugMarker): debug marker 3 is missing from the command stream",
    ),
  )
}
