///|
/// - **Overlay**: c-procedural
/// Blocking helpers for a host that drives wgpu on its main thread. They pump
/// `Instance::process_events` / `Device::poll_fast` (both drain the callback
/// queue) until the generated async call's callback has fired.

///|
let pump_limit : Int32 = 100000

///|
/// `Instance::request_adapter`, waiting for the callback.
pub fn Instance::request_adapter_sync(
  self : Instance,
  options? : RequestAdapterOptions,
) -> Result[Adapter, String] {
  let cell : Ref[Result[Adapter, String]?] = { val: None, }
  let mark = cb_token_mark()
  let _ = self.request_adapter(options?, fn(status, adapter, message) {
    cell.val = Some(
      match (status, adapter) {
        (RequestAdapterStatus::Success, Some(a)) => Ok(a)
        _ => Err("request_adapter status=\{status.to_uint()}: \{message}")
      },
    )
  })
  let until = cb_token_mark()
  defer (if cell.val is None { cb_unregister_tokens(mark, until) })
  let mut i = 0
  while cell.val is None && i < pump_limit {
    self.process_events()
    i = i + 1
  }
  match cell.val {
    Some(r) => r
    None => Err("request_adapter: callback did not fire")
  }
}

///|
/// `Adapter::request_device`, waiting for the callback by pumping `instance`.
/// On failure or timeout every callback the call registered (request,
/// device-lost, uncaptured-error) is unregistered.
pub fn Adapter::request_device_sync(
  self : Adapter,
  instance : Instance,
  descriptor? : DeviceDescriptor,
) -> Result[Device, String] {
  match self.request_device_sync_tokens(instance, descriptor?) {
    Ok((device, _)) => Ok(device)
    Err(message) => Err(message)
  }
}

///|
/// `Adapter::request_device_sync` that also returns the device-lost /
/// uncaptured-error callback tokens the descriptor registered, so the caller
/// can `DeviceCallbackTokens::unregister` them after releasing the device.
/// On failure or timeout all of the call's callbacks are already unregistered.
pub fn Adapter::request_device_sync_tokens(
  self : Adapter,
  instance : Instance,
  descriptor? : DeviceDescriptor,
) -> Result[(Device, DeviceCallbackTokens), String] {
  let cell : Ref[Result[Device, String]?] = { val: None, }
  let mark = cb_token_mark()
  let _ = self.request_device(descriptor?, fn(status, device, message) {
    cell.val = Some(
      match (status, device) {
        (RequestDeviceStatus::Success, Some(d)) => Ok(d)
        _ => Err("request_device status=\{status.to_uint()}: \{message}")
      },
    )
  })
  let until = cb_token_mark()
  let mut i = 0
  while cell.val is None && i < pump_limit {
    instance.process_events()
    i = i + 1
  }
  match cell.val {
    Some(Ok(device)) =>
      Ok((device, DeviceCallbackTokens::from_range(mark, until)))
    Some(Err(message)) => {
      cb_unregister_tokens(mark, until)
      Err(message)
    }
    None => {
      cb_unregister_tokens(mark, until)
      Err("request_device: callback did not fire")
    }
  }
}

///|
/// Maps `size` bytes at `offset` for reading, blocks in `wgpuDevicePoll` until
/// the map completes, copies the bytes out and unmaps.
pub fn Buffer::map_read_sync(
  self : Buffer,
  device : Device,
  offset~ : UInt64 = 0UL,
  size~ : UInt64,
) -> Result[Bytes, String] {
  let cell : Ref[(MapAsyncStatus, String)?] = { val: None, }
  let mark = cb_token_mark()
  let _ = self.map_async(MapMode::read(), offset, size, fn(status, message) {
    cell.val = Some((status, message))
  })
  let until = cb_token_mark()
  defer (if cell.val is None { cb_unregister_tokens(mark, until) })
  let mut i = 0
  while cell.val is None && i < pump_limit {
    let _ = device.poll_fast(true)
    i = i + 1
  }
  match cell.val {
    Some((MapAsyncStatus::Success, _)) => {
      let data = self.copy_mapped_range(offset, size)
      self.unmap()
      match data {
        Some(bytes) => Ok(bytes)
        None => Err("mapped range unavailable")
      }
    }
    Some((status, message)) =>
      Err("map_async status=\{status.to_uint()}: \{message}")
    None => Err("map_async: callback did not fire")
  }
}

///|
/// Maps `map_size` bytes at `offset` for reading, blocks in `poll_fast(true)`
/// until the map completes, performs a single-pass strided row copy directly
/// into tightly packed `Bytes`, and unmaps.
pub fn Buffer::map_read_rows_sync(
  self : Buffer,
  device : Device,
  offset~ : UInt64 = 0UL,
  map_size~ : UInt64,
  slice_offset~ : UInt64 = 0UL,
  src_pitch~ : UInt32,
  dst_row_len~ : UInt32,
  rows~ : UInt32,
) -> Result[Bytes, String] {
  let cell : Ref[(MapAsyncStatus, String)?] = { val: None, }
  let mark = cb_token_mark()
  let _ = self.map_async(MapMode::read(), offset, map_size, fn(
    status,
    message,
  ) {
    cell.val = Some((status, message))
  })
  let until = cb_token_mark()
  defer (if cell.val is None { cb_unregister_tokens(mark, until) })
  let mut i = 0
  while cell.val is None && i < pump_limit {
    let _ = device.poll_fast(true)
    i = i + 1
  }
  match cell.val {
    Some((MapAsyncStatus::Success, _)) => {
      let data = self.copy_mapped_rows(
        map_offset=offset,
        map_size~,
        slice_offset~,
        src_pitch~,
        dst_row_len~,
        rows~,
      )
      self.unmap()
      match data {
        Some(bytes) => Ok(bytes)
        None => Err("mapped range unavailable")
      }
    }
    Some((status, message)) =>
      Err("map_async status=\{status.to_uint()}: \{message}")
    None => Err("map_async: callback did not fire")
  }
}

///|
/// Maps `map_size` bytes at `map_offset` for reading, blocks until complete,
/// copies only `[slice_offset .. slice_offset + slice_len)` directly without
/// allocating an intermediate aligned buffer, and unmaps.
pub fn Buffer::map_read_slice_sync(
  self : Buffer,
  device : Device,
  map_offset~ : UInt64 = 0UL,
  map_size~ : UInt64,
  slice_offset~ : UInt64,
  slice_len~ : UInt64,
) -> Result[Bytes, String] {
  if slice_len > 0x7FFF_FFFFUL {
    return Err("slice_len exceeds Int32 range")
  }
  let len = slice_len.to_uint()
  self.map_read_rows_sync(
    device,
    offset=map_offset,
    map_size~,
    slice_offset~,
    src_pitch=len,
    dst_row_len=len,
    rows=1U,
  )
}

///|
/// Creates a shader module from WGSL source (`ShaderSourceWGSL` chained into the descriptor).
pub fn Device::create_shader_module_wgsl(
  self : Device,
  code : String,
  label~ : String = "",
) -> ShaderModule? {
  self.create_shader_module(
    ShaderModuleDescriptor::new(label~, next_in_chain=[
      ShaderSourceWGSL(ShaderSourceWGSL::new(code~)),
    ]),
  )
}
