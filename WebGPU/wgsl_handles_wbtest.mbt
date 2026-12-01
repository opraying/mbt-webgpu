///|
test "entry points are read from the source" {
  let points = scan_entry_points(TRIANGLE_WGSL)
  assert_eq(points.vertex, ["vs"])
  assert_eq(points.fragment, ["fs"])
  assert_eq(points.compute, [])
  // Attributes on separate lines, a helper that is not an entry, and all
  // three stages in one module (webgpu.rs entry_points_are_read_from_the_source).
  let source =
    #|@group(0) @binding(0) var<uniform> p: f32;
    #|fn helper(x: f32) -> f32 { return x; }
    #|@vertex
    #|fn main_vertex() -> @builtin(position) vec4f { return vec4f(); }
    #|@fragment
    #|fn main_fragment() -> @location(0) vec4f { return vec4f(); }
    #|@compute
    #|@workgroup_size(8)
    #|fn main_compute() { }
  let points = scan_entry_points(source)
  assert_eq(points.vertex, ["main_vertex"])
  assert_eq(points.fragment, ["main_fragment"])
  assert_eq(points.compute, ["main_compute"])
  assert_eq(scan_entry_points(COMPUTE_WGSL).compute, ["main"])
}

///|
test "an explicit entry point wins, several unnamed ones are an error" {
  let points = scan_entry_points(
    "@vertex fn a() {} @vertex fn b() {} @fragment fn f() {}",
  )
  assert_eq(attempt(() => points.select(3, Vertex, Some("b"))), Ok("b"))
  assert_eq(attempt(() => points.select(3, Fragment, None)), Ok("f"))
  assert_eq(attempt(() => points.select(3, Fragment, Some(""))), Ok("f"))
  assert_eq(
    attempt(() => points.select(3, Vertex, None)),
    Err("shader module 3 declares 2 @vertex entry points; name one"),
  )
  assert_eq(
    attempt(() => points.select(3, Compute, None)),
    Err("shader module 3 declares no @compute entry point"),
  )
}

///|
test "handles start at 1, grow, and are never reused" {
  let table : HandleTable[String] = HandleTable::new("GPU buffer", 3)
  assert_eq(attempt(() => table.insert("a")), Ok(1U))
  assert_eq(attempt(() => table.insert("b")), Ok(2U))
  assert_eq(attempt(() => table.remove(1)), Ok("a"))
  assert_eq(attempt(() => table.insert("c")), Ok(3U))
  assert_eq(attempt(() => table.insert("d")), Ok(4U))
  assert_eq(
    attempt(() => table.insert("e")),
    Err("GPU buffer limit (3) reached"),
  )
  assert_eq(attempt(() => table.get(1)), Err("unknown GPU buffer handle 1"))
  assert_eq(attempt(() => table.remove(9)), Err("unknown GPU buffer handle 9"))
  assert_eq(table.length(), 3)
}

///|
test "region buckets match webgpu.rs" {
  assert_eq(bucket_region_px(16), 16)
  assert_eq(bucket_region_px(128), 128)
  assert_eq(bucket_region_px(129), 192)
  assert_eq(bucket_region_px(640), 704)
  assert_eq(bucket_region_px(641), 704)
}

///|
test "scan_entry_points ignores line and nested block comments" {
  let source =
    #|// @vertex fn ignored_line() -> @builtin(position) vec4f { return vec4f(); }
    #|/* @fragment fn ignored_block() -> @location(0) vec4f { return vec4f(); }
    #|   /* nested @compute fn ignored_nested() {} */
    #|   still inside outer comment: @vertex fn also_ignored() {}
    #|*/
    #|@vertex fn real_vs() -> @builtin(position) vec4f { return vec4f(); }
    #|@fragment /* inline comment */ fn real_fs() -> @location(0) vec4f { return vec4f(); }
    #|@compute @workgroup_size(1) // trailing comment
    #|fn real_cs() {}
  let points = scan_entry_points(source)
  assert_eq(points.vertex, ["real_vs"])
  assert_eq(points.fragment, ["real_fs"])
  assert_eq(points.compute, ["real_cs"])
}
