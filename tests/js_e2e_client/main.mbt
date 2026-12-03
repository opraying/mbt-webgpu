///|
/// Browser/WebView JS E2E client compiled via `moon build --target js --release`.
/// Installs `globalThis.__mbtWebgpuRunE2E()` which drives real `navigator.gpu`
/// + `<canvas>` `GPUCanvasContext` through `WebGpuExecutor` and executes all 16
/// shared W3C WebGPU conformance suites.

///|
extern "js" fn js_get_canvas_context(id : String) -> @JsRuntime.Any =
  #| (id) => {
  #|   const el = typeof document !== "undefined" ? document.getElementById(id) : null;
  #|   return el ? el.getContext("webgpu") : null;
  #| }

///|
extern "js" fn js_resize_canvas_raw(
  id : String,
  w : @JsRuntime.Any,
  h : @JsRuntime.Any,
) -> Unit =
  #| (id, w, h) => {
  #|   const el = typeof document !== "undefined" ? document.getElementById(id) : null;
  #|   if (el) { el.width = (w >>> 0); el.height = (h >>> 0); }
  #| }

///|
fn js_resize_canvas(id : String, w : UInt32, h : UInt32) -> Unit {
  js_resize_canvas_raw(id, @JsRuntime.u32_to_js(w), @JsRuntime.u32_to_js(h))
}

///|
extern "js" fn js_is_nullish(v : @JsRuntime.Any) -> Bool =
  #| (v) => v == null

///|
extern "js" fn js_install_runner(
  run : ((String) -> Unit, (String) -> Unit) -> Unit,
) -> Unit =
  #| (run) => {
  #|   globalThis.__mbtWebgpuRunE2E = () => new Promise((resolve, reject) => {
  #|     try {
  #|       run((res) => resolve(res), (err) => reject(new Error(err)));
  #|     } catch (e) {
  #|       reject(e);
  #|     }
  #|   });
  #| }

///|
fn main {
  js_install_runner(fn(resolve, reject) {
    @browser.WebGpuExecutor::request_default_async(
      fn(exec) {
        let nodes : Array[Int32] = []
        let c1 = js_get_canvas_context("gpu-canvas-1")
        let c2 = js_get_canvas_context("gpu-canvas-2")
        if !js_is_nullish(c1) && !js_is_nullish(c2) {
          let ctx1 : @WebGPU.GPUCanvasContext = @JsRuntime.identity(c1)
          let ctx2 : @WebGPU.GPUCanvasContext = @JsRuntime.identity(c2)
          exec.register_surface_context(1, ctx1)
          exec.register_surface_context(2, ctx2)
          nodes.push(1)
          nodes.push(2)
        }
        let ctx = @gpu.GpuContext::new(exec)
        @conf.run_conformance_callback(
          ctx,
          canvas_nodes=nodes[:],
          on_resize=fn(node_id, w, h) {
            if node_id == 1 {
              js_resize_canvas("gpu-canvas-1", w, h)
            } else if node_id == 2 {
              js_resize_canvas("gpu-canvas-2", w, h)
            }
          },
          on_done=fn(summary) {
            exec.dispose()
            resolve(summary.to_json_string())
          },
        )
      },
      fn(err) { reject(err) },
    )
  })
}
