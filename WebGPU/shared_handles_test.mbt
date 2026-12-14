///|
test "native devices on one executor allocate disjoint handles above the guest tables" {
  let fake = @WebGPU.FakeExecutor::new()
  let a = @WebGPU.GpuContext::new(fake).device()
  let b = @WebGPU.GpuContext::new(fake).device()
  let ba = a.create_buffer(size=16UL, usage=@WebGPU.BUFFER_USAGE_COPY_DST)
  let bb = b.create_buffer(size=16UL, usage=@WebGPU.BUFFER_USAGE_COPY_DST)
  assert_true(ba.handle >= @WebGPU.NATIVE_HANDLE_BASE)
  assert_true(bb.handle >= @WebGPU.NATIVE_HANDLE_BASE)
  assert_true(ba.handle != bb.handle)
  assert_false(@WebGPU.is_region_handle(ba.handle))
  let ca = a.get_canvas_context(1, width=8U, height=8U)
  let cb = b.get_canvas_context(2, width=8U, height=8U)
  assert_true(ca.region_handle() != cb.region_handle())
  assert_true(@WebGPU.is_region_handle(ca.region_handle()))
  assert_false(@WebGPU.is_region_handle(1U))
}
