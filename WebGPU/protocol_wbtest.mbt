///|
fn decode(name : String, args : String) -> GpuRequest raise {
  decode_request(name, @json.parse(args), b"")
}

///|
fn decode_error(name : String, args : String) -> String raise {
  let parsed = @json.parse(args)
  match attempt(() => decode_request(name, parsed, b"")) {
    Err(message) => message
    Ok(_) => fail("\{name} decoded")
  }
}

///|
test "a full render pipeline descriptor decodes as webgpu.ts builds it" {
  // colorTargetJson, depthStencilJson (spec stencilFront/stencilBack shape),
  // a multisample state, primitive fields and two vertex buffers.
  let request = decode(
    "createRenderPipeline",
    (
      #|{"label":"mesh","layout":2,"vertexModule":3,"vertexEntry":"vs","fragmentModule":3,
      #| "fragmentEntry":null,"targetFormat":"bgra8unorm",
      #| "targets":[{"format":"bgra8unorm","blend":{"color":{"srcFactor":"src-alpha",
      #|   "dstFactor":"one-minus-src-alpha"},"alpha":{}},"writeMask":7},null],
      #| "depthStencil":{"format":"depth24plus-stencil8","depthWriteEnabled":true,
      #|   "depthCompare":"less","stencil":{"front":{"compare":"equal","passOp":"replace"},
      #|   "back":null,"readMask":255,"writeMask":15},"depthBias":-2,
      #|   "depthBiasSlopeScale":1.5,"depthBiasClamp":0},
      #| "multisample":{"count":4,"alphaToCoverageEnabled":true},
      #| "topology":"triangle-strip","stripIndexFormat":"uint16","cullMode":"back",
      #| "frontFace":"cw","unclippedDepth":false,
      #| "vertexBuffers":[{"arrayStride":24,"stepMode":"vertex","attributes":[
      #|   {"shaderLocation":0,"offset":0,"format":"float32x2"},
      #|   {"shaderLocation":1,"offset":8,"format":"float32x4"}]},
      #|   {"arrayStride":16,"stepMode":"instance","attributes":[]}]}
    ),
  )
  let expected : CreateRenderPipelineRequest = {
    label: Some("mesh"),
    layout: 2,
    vertex_module: 3,
    vertex_entry: Some("vs"),
    fragment_module: Some(3),
    fragment_entry: None,
    target_format: BGRA8Unorm,
    targets: [
      Some({
        format: BGRA8Unorm,
        blend: Some({
          color: {
            src_factor: SrcAlpha,
            dst_factor: OneMinusSrcAlpha,
            operation: Add,
          },
          alpha: { src_factor: One, dst_factor: Zero, operation: Add, },
        }),
        write_mask: 7,
      }),
      None,
    ],
    depth_stencil: Some({
      format: Depth24PlusStencil8,
      depth_write_enabled: true,
      depth_compare: Less,
      stencil_front: {
        compare: Equal,
        fail_op: Keep,
        depth_fail_op: Keep,
        pass_op: Replace,
      },
      stencil_back: stencil_face_ignore,
      stencil_read_mask: 255,
      stencil_write_mask: 15,
      depth_bias: -2,
      depth_bias_slope_scale: 1.5,
      depth_bias_clamp: 0,
    }),
    multisample: {
      count: 4,
      mask: 0xffffffff,
      alpha_to_coverage_enabled: true,
    },
    primitive: {
      topology: TriangleStrip,
      strip_index_format: Some(Uint16),
      front_face: CW,
      cull_mode: Back,
      unclipped_depth: false,
    },
    vertex_buffers: [
      {
        array_stride: 24,
        step_mode: Vertex,
        attributes: [
          { format: Float32x2, offset: 0, shader_location: 0, },
          { format: Float32x4, offset: 8, shader_location: 1, },
        ],
      },
      { array_stride: 16, step_mode: Instance, attributes: [], },
    ],
  }
  assert_eq(request, CreateRenderPipeline(expected))
}

///|
test "pipeline defaults and refusals follow webgpu.rs" {
  // No `targets` at all: one target in targetFormat; no stencil: masks 0.
  match
    decode(
      "createRenderPipeline", "{\"layout\":1,\"vertexModule\":1,\"targetFormat\":\"rgba8unorm\",\"depthStencil\":{\"format\":\"depth32float\"}}",
    ) {
    CreateRenderPipeline(request) => {
      assert_eq(request.targets, [
        Some({ format: RGBA8Unorm, blend: None, write_mask: COLOR_WRITE_ALL, }),
      ])
      assert_eq(request.primitive.topology, TriangleList)
      assert_eq(request.primitive.front_face, CCW)
      assert_eq(request.primitive.cull_mode, NoCull)
      assert_eq(request.fragment_module, None)
      let depth = request.depth_stencil.unwrap()
      assert_eq(depth.depth_compare, Always)
      assert_eq(depth.stencil_read_mask, 0)
      assert_eq(request.multisample.count, 1)
    }
    _ => fail("not a render pipeline")
  }
  assert_eq(
    decode_error(
      "createRenderPipeline", "{\"layout\":1,\"vertexModule\":1,\"targetFormat\":\"rgb9e5ufloat\"}",
    ),
    "unsupported texture format rgb9e5ufloat",
  )
  assert_eq(
    decode_error(
      "createRenderPipeline", "{\"layout\":1,\"vertexModule\":1,\"targetFormat\":\"rgba8unorm\",\"multisample\":{\"count\":3}}",
    ),
    "sample count 3 is not 1, 2, 4, or 8",
  )
  assert_eq(
    decode_error(
      "createRenderPipeline", "{\"layout\":1,\"vertexModule\":1,\"targetFormat\":\"rgba8unorm\",\"vertexBuffers\":[{\"attributes\":[]}]}",
    ),
    "a vertex buffer layout needs arrayStride",
  )
  assert_eq(
    decode_error("createRenderPipeline", "{\"layout\":1,\"vertexModule\":1}"),
    "missing targetFormat",
  )
}

///|
test "bind group layout entries decode every resource class" {
  // webgpu.ts sends hasDynamicOffset / minBindingSize both inside `buffer`
  // and on the entry; webgpu.rs reads the entry's.
  let request = decode(
    "createBindGroupLayout",
    (
      #|{"label":null,"entries":[
      #| {"binding":0,"visibility":3,"buffer":{"type":"uniform","hasDynamicOffset":true,
      #|   "minBindingSize":null},"hasDynamicOffset":true,"minBindingSize":null},
      #| {"binding":1,"visibility":2,"sampler":{"type":"comparison"}},
      #| {"binding":2,"visibility":2,"texture":{"sampleType":"depth","viewDimension":"cube",
      #|   "multisampled":false}},
      #| {"binding":3,"visibility":4,"storageTexture":{"access":"read-write",
      #|   "format":"rgba16float","viewDimension":"2d-array"}},
      #| {"binding":4,"visibility":4,"buffer":{"type":"read-only-storage"},
      #|   "minBindingSize":64}]}
    ),
  )
  assert_eq(
    request,
    CreateBindGroupLayout({
      label: None,
      entries: [
        {
          binding: 0,
          visibility: 3,
          layout: Buffer(Uniform),
          has_dynamic_offset: true,
          min_binding_size: None,
        },
        {
          binding: 1,
          visibility: 2,
          layout: Sampler(Comparison),
          has_dynamic_offset: false,
          min_binding_size: None,
        },
        {
          binding: 2,
          visibility: 2,
          layout: Texture(
            sample_type=Depth,
            view_dimension=Cube,
            multisampled=false,
          ),
          has_dynamic_offset: false,
          min_binding_size: None,
        },
        {
          binding: 3,
          visibility: 4,
          layout: StorageTexture(
            format=RGBA16Float,
            access=ReadWrite,
            view_dimension=D2Array,
          ),
          has_dynamic_offset: false,
          min_binding_size: None,
        },
        {
          binding: 4,
          visibility: 4,
          layout: Buffer(ReadOnlyStorage),
          has_dynamic_offset: false,
          min_binding_size: Some(64),
        },
      ],
    }),
  )
  assert_eq(
    decode_error(
      "createBindGroupLayout", "{\"entries\":[{\"binding\":0,\"visibility\":1}]}",
    ),
    "binding entry names no buffer, texture, storage texture, or sampler",
  )
  assert_eq(
    decode_error("createBindGroupLayout", "{}"),
    "bind group layout needs entries",
  )
}

///|
test "bind group entries name a buffer, a view or a sampler" {
  let request = decode(
    "createBindGroup", "{\"label\":null,\"layout\":4,\"entries\":[{\"binding\":0,\"resource\":{\"buffer\":7,\"offset\":256,\"size\":null}},{\"binding\":1,\"resource\":{\"textureView\":9}},{\"binding\":2,\"resource\":{\"sampler\":2}}]}",
  )
  assert_eq(
    request,
    CreateBindGroup({
      label: None,
      layout: 4,
      entries: [
        { binding: 0, resource: Buffer(buffer=7, offset=256, size=None), },
        { binding: 1, resource: TextureView(9), },
        { binding: 2, resource: Sampler(2), },
      ],
    }),
  )
}

///|
test "sampler, texture and view descriptors" {
  // createSampler as webgpu.ts sends it, with its clamp-to-edge defaults.
  let sampler = decode(
    "createSampler", "{\"label\":null,\"addressModeU\":\"clamp-to-edge\",\"addressModeV\":\"repeat\",\"addressModeW\":\"mirror-repeat\",\"magFilter\":\"linear\",\"minFilter\":\"linear\",\"mipmapFilter\":\"linear\",\"lodMinClamp\":0,\"lodMaxClamp\":32,\"maxAnisotropy\":8,\"compare\":\"less-equal\"}",
  )
  assert_eq(
    sampler,
    CreateSampler({
      label: None,
      address_mode_u: ClampToEdge,
      address_mode_v: Repeat,
      address_mode_w: MirrorRepeat,
      mag_filter: Linear,
      min_filter: Linear,
      mipmap_filter: Linear,
      lod_min_clamp: 0,
      lod_max_clamp: 32,
      compare: Some(LessEqual),
      max_anisotropy: 8,
    }),
  )
  assert_eq(
    decode_error(
      "createSampler", "{\"maxAnisotropy\":4,\"magFilter\":\"linear\"}",
    ),
    "maxAnisotropy 4 requires mag, min and mipmap filters to be \"linear\"",
  )
  assert_eq(
    decode_error("createSampler", "{\"lodMinClamp\":4,\"lodMaxClamp\":1}"),
    "sampler lodMinClamp 4 / lodMaxClamp 1 is out of range",
  )
  // createTexture: a cube map (six layers) with a view format.
  let texture = decode(
    "createTexture", "{\"label\":\"sky\",\"size\":{\"width\":64,\"height\":64,\"depthOrArrayLayers\":6},\"mipLevelCount\":1,\"sampleCount\":1,\"dimension\":\"2d\",\"format\":\"rgba8unorm\",\"usage\":6,\"viewFormats\":[\"rgba8unorm-srgb\"]}",
  )
  assert_eq(
    texture,
    CreateTexture({
      label: Some("sky"),
      width: 64,
      height: 64,
      depth_or_array_layers: 6,
      dimension: D2,
      mip_level_count: 1,
      sample_count: 1,
      format: RGBA8Unorm,
      usage: 6,
      view_formats: [RGBA8UnormSrgb],
    }),
  )
  let view = decode(
    "textureView", "{\"texture\":5,\"descriptor\":{\"dimension\":\"cube\",\"aspect\":\"depth-only\",\"baseMipLevel\":1,\"arrayLayerCount\":6}}",
  )
  assert_eq(
    view,
    TextureView(
      texture=5,
      descriptor=Some({
        label: None,
        format: None,
        dimension: Some(Cube),
        aspect: DepthOnly,
        base_mip_level: 1,
        mip_level_count: None,
        base_array_layer: 0,
        array_layer_count: Some(6),
      }),
    ),
  )
  assert_eq(
    decode("textureView", "{\"texture\":5}"),
    TextureView(texture=5, descriptor=None),
  )
}

///|
test "render pass attachments keep sparse slots and absent aspects" {
  // A stencil8 attachment sends no depth keys, so it has no depth ops.
  let request = decode(
    "beginPass",
    (
      #|{"encoder":1,"colorAttachments":[null,{"view":4,"resolveTarget":null,"load":"load",
      #| "store":"discard","clear":[0.25,0.5]}],
      #| "depthStencilAttachment":{"view":6,"depthReadOnly":false,"stencilLoad":"clear",
      #|   "stencilStore":"store","stencilClearValue":3,"stencilReadOnly":false},
      #| "label":"shadow","timestampWrites":{"querySet":2,"endOfPassWriteIndex":1},
      #| "occlusionQuerySet":null}
    ),
  )
  assert_eq(
    request,
    BeginRenderPass({
      encoder: 1,
      label: Some("shadow"),
      color_attachments: [
        None,
        Some({
          view: 4,
          resolve_target: None,
          load: Load,
          store: Discard,
          clear: { r: 0.25, g: 0.5, b: 0, a: 0, },
        }),
      ],
      depth_stencil_attachment: Some({
        view: 6,
        depth: None,
        stencil: Some({ load: Clear, store: Store, clear_value: 3, }),
      }),
      timestamp_writes: Some({
        query_set: 2,
        beginning_of_pass_write_index: None,
        end_of_pass_write_index: Some(1),
      }),
      occlusion_query_set: None,
    }),
  )
  assert_eq(
    decode_error(
      "beginPass", "{\"encoder\":1,\"timestampWrites\":{\"querySet\":2}}",
    ),
    "timestampWrites needs beginningOfPassWriteIndex or endOfPassWriteIndex",
  )
}

///|
test "texture copies read the nested origin webgpu.ts sends" {
  // textureCopyFields nests `origin`; webgpu.rs read top-level x/y.
  let nested = decode(
    "copyBufferToTexture", "{\"encoder\":1,\"buffer\":2,\"bufferOffset\":0,\"bytesPerRow\":256,\"rowsPerImage\":null,\"texture\":3,\"mipLevel\":0,\"origin\":{\"x\":2,\"y\":3},\"width\":4,\"height\":4}",
  )
  assert_eq(
    nested,
    Copy(
      encoder=1,
      copy=BufferToTexture(
        buffer=2,
        buffer_offset=0,
        bytes_per_row=Some(256),
        rows_per_image=None,
        texture=3,
        mip_level=0,
        origin=(2, 3),
        origin_z=0,
        width=4,
        height=4,
        depth_or_array_layers=1,
        aspect=All,
      ),
    ),
  )
  match
    decode(
      "copyTextureToBuffer", "{\"encoder\":1,\"texture\":3,\"x\":5,\"y\":6,\"width\":1,\"height\":1,\"buffer\":2}",
    ) {
    Copy(copy=TextureToBuffer(origin~, ..), ..) => assert_eq(origin, (5U, 6U))
    _ => fail("not a texture copy")
  }
  match
    decode(
      "copyTextureToTexture", "{\"encoder\":1,\"source\":3,\"sourceOrigin\":[1,2],\"destination\":4,\"destinationOrigin\":{\"x\":7},\"width\":2,\"height\":2}",
    ) {
    Copy(copy=TextureToTexture(source_origin~, destination_origin~, ..), ..) => {
      assert_eq(source_origin, (1U, 2U))
      assert_eq(destination_origin, (7U, 0U))
    }
    _ => fail("not a texture copy")
  }
  assert_eq(
    decode_error(
      "copyBufferToTexture", "{\"encoder\":1,\"buffer\":2,\"bytesPerRow\":\"x\",\"texture\":3,\"width\":1,\"height\":1}",
    ),
    "bytesPerRow must be a number",
  )
}

///|
test "small ops decode their fields and defaults" {
  assert_eq(decode("probe", "{}"), Probe(facts=false))
  assert_eq(decode("probe", "{\"facts\":true}"), Probe(facts=true))
  assert_eq(
    decode("createRegion", "{\"width\":320,\"height\":200,\"nodeId\":42}"),
    CreateRegion(width=320, height=200, node_id=Some(42)),
  )
  assert_eq(
    decode(
      "configureRegion", "{\"handle\":2000000,\"format\":\"bgra8unorm\",\"usage\":16,\"viewFormats\":[\"bgra8unorm-srgb\"],\"alphaMode\":\"premultiplied\"}",
    ),
    ConfigureRegion({
      handle: 2000000,
      format: BGRA8Unorm,
      usage: 16,
      view_formats: [BGRA8UnormSrgb],
      alpha_opaque: false,
    }),
  )
  assert_eq(
    decode_error(
      "configureRegion", "{\"handle\":1,\"format\":\"r8unorm\",\"usage\":16}",
    ),
    "canvas format r8unorm is not supported (rgba8unorm, bgra8unorm, rgba16float and their srgb variants)",
  )
  // mappedAtCreation without MAP_WRITE adds COPY_DST (published by unmap()).
  assert_eq(
    decode(
      "createBuffer", "{\"size\":64,\"usage\":64,\"label\":null,\"mappedAtCreation\":true}",
    ),
    CreateBuffer({
      size: 64,
      usage: 0x48,
      label: None,
      mapped_at_creation: true,
    }),
  )
  assert_eq(decode_error("createBuffer", "{\"usage\":64}"), "missing size")
  assert_eq(
    decode(
      "createQuerySet", "{\"label\":null,\"type\":\"occlusion\",\"count\":4}",
    ),
    CreateQuerySet({ label: None, type_: Occlusion, count: 4, }),
  )
  assert_eq(
    decode_error(
      "createQuerySet", "{\"type\":\"pipeline-statistics\",\"count\":4}",
    ),
    "query type pipeline-statistics is not implemented in this host build",
  )
  assert_eq(
    decode(
      "passCommands", "{\"target\":\"render\",\"encoder\":1,\"pass\":0,\"debugMarkers\":[\"a\",3]}",
    ),
    PassCommands(
      target=Render(encoder=1, pass=0),
      debug_markers=Some(["a", ""]),
    ),
  )
  assert_eq(
    decode_error("passCommands", "{\"target\":\"queue\"}"),
    "unknown command stream target queue",
  )
  assert_eq(decode_error("submit", "{}"), "missing commandBuffers")
  assert_eq(
    decode_error("submit", "{\"commandBuffers\":[\"x\"]}"),
    "command buffer handle is not a number",
  )
  assert_eq(
    decode(
      "pipelineBindGroupLayout", "{\"target\":\"compute\",\"pipeline\":2,\"index\":0}",
    ),
    PipelineBindGroupLayout(compute=true, pipeline=2, index=0),
  )
  assert_eq(
    decode(
      "writeTexture", "{\"texture\":3,\"bytesPerRow\":16,\"width\":4,\"height\":4}",
    ),
    WriteTexture({
      texture: 3,
      mip_level: 0,
      x: 0,
      y: 0,
      z: 0,
      bytes_per_row: 16,
      width: 4,
      height: 4,
      depth_or_array_layers: 1,
    }),
  )
  assert_eq(
    decode_request(
      "createShader",
      @json.parse("{\"label\":\"t\"}"),
      @utf8.encode("fn x() {}"),
    ),
    CreateShader(label=Some("t"), code="fn x() {}"),
  )
  assert_eq(decode_error("nope", "{}"), "unsupported GPU operation nope")
}

///|
test "every op webgpu/src sends decodes from its minimal args" {
  let minimal : Array[(String, String)] = [
    ("configureRegion", "{\"handle\":1,\"format\":\"rgba8unorm\",\"usage\":16}"),
    ("createBindGroup", "{\"layout\":1,\"entries\":[]}"),
    ("createBindGroupLayout", "{\"entries\":[]}"),
    ("createBuffer", "{\"size\":4,\"usage\":8}"),
    ("createComputePipeline", "{\"layout\":1,\"compute\":{\"module\":1}}"),
    ("createEncoder", "{}"),
    ("createPipelineLayout", "{}"),
    ("createQuerySet", "{\"count\":1}"),
    ("createRegion", "{\"width\":1,\"height\":1}"),
    ("createRenderBundleEncoder", "{}"),
    (
      "createRenderPipeline", "{\"layout\":1,\"vertexModule\":1,\"targetFormat\":\"rgba8unorm\"}",
    ),
    ("createSampler", "{}"),
    ("createShader", "{\"code\":\"\"}"),
    (
      "createTexture", "{\"size\":{\"width\":1,\"height\":1},\"format\":\"rgba8unorm\",\"usage\":4}",
    ),
    ("destroyBuffer", "{\"handle\":1}"),
    ("destroyRegion", "{\"handle\":1}"),
    ("destroyTexture", "{\"texture\":1}"),
    ("lastEncoderSummary", "{}"),
    ("mapReadBegin", "{\"handle\":1,\"size\":4}"),
    ("mapReadCancel", "{\"id\":1}"),
    ("mapReadPoll", "{\"id\":1}"),
    ("passCommands", "{\"target\":\"bundle\",\"bundle\":1}"),
    ("pipelineBindGroupLayout", "{\"pipeline\":1,\"index\":0}"),
    ("probe", "{}"),
    ("readBuffer", "{\"handle\":1,\"size\":4}"),
    ("readRegionPixel", "{\"region\":1}"),
    ("readRegionRgba", "{\"region\":1}"),
    ("readTextureRgba", "{\"texture\":1}"),
    ("regionView", "{\"region\":1}"),
    ("resizeRegion", "{\"handle\":1,\"width\":1,\"height\":1}"),
    ("shaderCompilationInfo", "{\"module\":1}"),
    ("submit", "{\"commandBuffers\":[]}"),
    ("submittedWorkDone", "{}"),
    ("takeErrors", "{}"),
    ("textureView", "{\"texture\":1}"),
    ("writeBuffer", "{\"handle\":1}"),
    ("writeBuffers", "{}"),
    (
      "writeTexture", "{\"texture\":1,\"bytesPerRow\":4,\"width\":1,\"height\":1}",
    ),
    ("beginPass", "{\"encoder\":1}"),
    ("beginComputePass", "{\"encoder\":1}"),
    (
      "copyBufferToBuffer", "{\"encoder\":1,\"source\":1,\"destination\":2,\"size\":4}",
    ),
    (
      "copyBufferToTexture", "{\"encoder\":1,\"buffer\":1,\"texture\":1,\"width\":1,\"height\":1}",
    ),
    (
      "copyTextureToBuffer", "{\"encoder\":1,\"buffer\":1,\"texture\":1,\"width\":1,\"height\":1}",
    ),
    (
      "copyTextureToTexture", "{\"encoder\":1,\"source\":1,\"destination\":2,\"width\":1,\"height\":1}",
    ),
    ("clearBuffer", "{\"encoder\":1,\"buffer\":1}"),
    (
      "resolveQuerySet", "{\"encoder\":1,\"querySet\":1,\"queryCount\":1,\"destination\":1}",
    ),
    ("encoderFinish", "{\"encoder\":1}"),
  ]
  for entry in minimal {
    let (name, args) = entry
    assert_true(gpu_ops.contains(name), msg="\{name} is not listed in gpu_ops")
    decode(name, args) |> ignore
  }
}

///|
test "enum names round-trip" {
  for
    name in [
      "r8unorm", "rg8unorm", "r16float", "rg16float", "rgba16float", "r32float",
      "rgba32float", "r32uint", "r32sint", "rgba8unorm", "rgba8unorm-srgb", "rgba8uint",
      "rgba8sint", "bgra8unorm", "bgra8unorm-srgb", "rgb10a2unorm", "depth16unorm",
      "depth24plus", "depth24plus-stencil8", "depth32float", "stencil8",
    ] {
    assert_eq(TextureFormat::parse(name).map(fn(f) { f.name() }), Some(name))
  }
  for entry in vertex_formats {
    assert_eq(VertexFormat::parse(entry.0), Some(entry.1))
    assert_eq(entry.1.name(), entry.0)
  }
  assert_eq(TextureFormat::parse("rgba8snorm"), None)
  assert_true(Depth24PlusStencil8.has_depth_aspect())
  assert_true(Depth24PlusStencil8.has_stencil_aspect())
  assert_true(!Depth24Plus.has_stencil_aspect())
  assert_true(!Stencil8.has_depth_aspect())
}
