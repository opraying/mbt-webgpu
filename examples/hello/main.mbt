///|
fn main {
  let fake = @WebGPU.FakeExecutor::new()
  let ctx = @WebGPU.GpuContext::new(fake)
  let device = ctx.device()
  let buf = device.create_buffer(
    size=8UL,
    usage=@WebGPU.BUFFER_USAGE_STORAGE |
      @WebGPU.BUFFER_USAGE_COPY_SRC |
      @WebGPU.BUFFER_USAGE_COPY_DST,
    label="hello-buf",
  ) catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  buf.write(b"\x2a\x00\x00\x00\x00\x00\x00\x00") catch {
    @WebGPU.GpuError(msg) => abort(msg)
  }
  let bytes = buf.read() catch { @WebGPU.GpuError(msg) => abort(msg) }
  let val = bytes[0].to_int()
  println(
    "mbt-webgpu hello: ok (version=" +
    @WebGPU.version() +
    ", backend=" +
    ctx.facts().backend +
    ", val=" +
    val.to_string() +
    ")",
  )
}
