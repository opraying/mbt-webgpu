///|
/// - **Overlay**: builder-values
/// Region handles start above every guest table so one handle word cannot be
/// confused with another namespace.
pub const REGION_HANDLE_BASE : UInt32 = 2_000_000

///|
/// First object handle of a native `GpuDevice`: above the guest tables of a
/// `GpuState` (ids from 1) and the region handles, so a guest and native
/// devices can share one executor. Below 2^31: handles also travel as `Int`.
pub const NATIVE_HANDLE_BASE : UInt32 = 0x40000000

///|
/// Whether `handle` names a region (guest regions from `REGION_HANDLE_BASE`,
/// native ones above them) rather than a texture.
pub fn is_region_handle(handle : UInt32) -> Bool {
  handle >= REGION_HANDLE_BASE && handle < NATIVE_HANDLE_BASE
}

///|
/// At most this many live regions.
pub const REGION_SLOT_LIMIT : Int32 = 8

///|
/// At most this many command buffers wait for the frame boundary.
pub const DEFERRED_BUFFER_LIMIT : Int32 = 64

///|
/// Encoder summaries kept for `lastEncoderSummary`.
pub const ENCODER_SUMMARY_HISTORY : Int32 = 8

///|
/// A render bundle is a recording; one that grows without limit is a guest bug.
pub const BUNDLE_COMMAND_LIMIT : Int32 = 4096

///|
/// Most uncaptured errors kept for `takeErrors`; older ones are dropped.
pub const GUEST_ERROR_LIMIT : Int32 = 64

///|
/// The format every region texture starts in and `getPreferredCanvasFormat()`
/// reports.
pub let region_format : TextureFormat = RGBA8Unorm

///|
/// A per-guest handle table. Ids start at 1 and only grow: a removed id is
/// never handed out again, so a stale guest handle fails as unknown instead of
/// naming a newer object (webgpu.rs `Table`). The cap counts live entries.
pub struct HandleTable[T] {
  items : Map[UInt32, T]
  mut next : UInt32
  limit : Int32
  what : String
}

///|
pub fn[T] HandleTable::new(what : String, limit : Int32) -> HandleTable[T] {
  { items: {}, next: 1, limit, what, }
}

///|
pub fn[T] HandleTable::insert(
  self : HandleTable[T],
  value : T,
) -> UInt32 raise GpuError {
  ensure(
    self.items.length() < self.limit,
    "\{self.what} limit (\{self.limit}) reached",
  )
  let handle = self.next
  ensure(handle != 0xffffffff, "handle space exhausted")
  self.next = handle + 1
  self.items[handle] = value
  handle
}

///|
pub fn[T] HandleTable::get(
  self : HandleTable[T],
  handle : UInt32,
) -> T raise GpuError {
  match self.items.get(handle) {
    Some(value) => value
    None => fail("unknown \{self.what} handle \{handle}")
  }
}

///|
pub fn[T] HandleTable::contains(self : HandleTable[T], handle : UInt32) -> Bool {
  self.items.contains(handle)
}

///|
pub fn[T] HandleTable::remove(
  self : HandleTable[T],
  handle : UInt32,
) -> T raise GpuError {
  match self.items.get(handle) {
    Some(value) => {
      self.items.remove(handle)
      value
    }
    None => fail("unknown \{self.what} handle \{handle}")
  }
}

///|
/// Drop `handle` if present (cleanup after a failed native create).
pub fn[T] HandleTable::discard(self : HandleTable[T], handle : UInt32) -> Unit {
  self.items.remove(handle)
}

///|
pub fn[T] HandleTable::length(self : HandleTable[T]) -> Int32 {
  self.items.length()
}
