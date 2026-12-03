///|
/// - **Overlay**: sum-view
/// A failed guest call. The dispatcher answers it as `{"__error": "gpu.<op>: <message>"}`,
/// which the JS bridge throws.
#derive(Eq, Debug)
pub(all) suberror GpuError {
  GpuError(String)
}

///|
pub fn GpuError::message(self : GpuError) -> String {
  match self {
    GpuError(message) => message
  }
}

///|
fn[T] fail(message : String) -> T raise GpuError {
  raise GpuError(message)
}

///|
fn ensure(condition : Bool, message : String) -> Unit raise GpuError {
  if !condition {
    raise GpuError(message)
  }
}

///|
/// The WebGPU error class (`GPUValidationError`, `GPUOutOfMemoryError`,
/// `GPUInternalError`).
#derive(Eq, Debug)
pub(all) enum GpuErrorKind {
  Validation
  OutOfMemory
  Internal
}

///|
pub fn GpuErrorKind::name(self : GpuErrorKind) -> String {
  match self {
    Validation => "validation"
    OutOfMemory => "out-of-memory"
    Internal => "internal"
  }
}

///|
/// One device error: caught by the per-op error scope (`__gpuError`) or
/// uncaptured (`takeErrors`).
#derive(Eq, Debug)
pub(all) struct GpuErrorReport {
  kind : GpuErrorKind
  message : String
}
