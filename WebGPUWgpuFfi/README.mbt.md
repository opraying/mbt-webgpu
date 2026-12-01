# holt/webgpu

MoonBit binding over the standard C header `webgpu.h` plus wgpu-native's
`wgpu.h`, linked against the `wgpu-native` static library. Dawn is header
compatible, so the binding does not change with the backend.

## Files

- `spec/` — the pinned inputs: `webgpu.yml` and `schema.json` from
  webgpu-native/webgpu-headers, `wgpu.yml` from gfx-rs/wgpu-native. `PIN.json`
  records the refs. `ffi/wgpu.yml` first appears on wgpu-native trunk after the
  `v29.0.1.1` tag, so `wgpuYmlRef` is that trunk commit.
- `*.gen.mbt`, `glue.gen.c` — generated, committed, never edited by hand.
- `sync.mbt` — blocking helpers for a host that drives wgpu on its main thread
  (`Instance::request_adapter_sync`, `Adapter::request_device_sync`,
  `Buffer::map_read_sync`, `Device::create_shader_module_wgsl`).
- `spec/overlay.json` — patches for what the yml cannot
  express, and for places where the pinned `wgpu.yml` drifted from the
  wgpu v30 `wgpu.h` (native enum lists and values, `NativeLimits` fields,
  counted arrays, missing structs and functions).

## Regenerate

```bash
./scripts/xtask-js webgpu-gen          # rewrite the generated files
./scripts/xtask-js webgpu-gen --check  # regenerate in memory, fail on drift
```

The generator pipes MoonBit output through `moonfmt`, so the generated files are
stable under `moon fmt`.

## Shape

Each WebGPU object is an `#external type` with `from_raw`, `to_raw`, `add_ref`
and `release`. Object-returning calls give `T?` (None for a NULL handle) and the
caller owns the result. Enums are MoonBit enums with `to_uint` / `from_uint` and
a `Raw(UInt)` case for values outside the generated list (for example native
features reported by an adapter). Bitflags are `struct Flag(UInt64)` with one
constructor function per flag and `|`. Structs are records; input structs have
`T::new(..)` with the yml defaults as optional arguments, and extensible structs
take `next_in_chain : Array[Chained]`.

Async calls take a MoonBit closure and return a `Future`. The C trampoline
enqueues the result; `drain_callbacks()` delivers queued results, and
`Instance::process_events` and `Device::poll` drain after the native call.
Callbacks are registered with `WGPUCallbackMode_AllowProcessEvents`.

## Wire layout

MoonBit cannot pass C structs by value or build nested pointer structs, so each
call with a descriptor packs its non-scalar arguments into one `Bytes`.
Generated C decodes it into the real `WGPU*` structs (arrays and chain links in a
per-call arena), so the C compiler owns every struct layout. Results that are
structs travel back the same way. All values are little-endian with no padding:

| Value                       | Encoding                                                                                                                               |
| --------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| bool                        | u8                                                                                                                                     |
| uint16, uint32, int32, enum | u32                                                                                                                                    |
| uint64, usize, bitflag      | u64                                                                                                                                    |
| float32, float64            | f64                                                                                                                                    |
| object, `void *`            | u64 pointer, 0 is NULL                                                                                                                 |
| string                      | u32 byte length + UTF-8; `0xFFFFFFFF` is a null string view                                                                            |
| array                       | u32 count + elements                                                                                                                   |
| optional pointer            | u8 tag + value                                                                                                                         |
| struct                      | fields in yml order; extensible structs first carry the chain: u32 count, then per link a u32 `Chained` tag and the extension's fields |
| callback member             | u64 token, 0 for none                                                                                                                  |

Enum values are checked against the headers with `_Static_assert` in
`glue.gen.c`; bitflag constants are `static const` in C, so `selfcheck()`
compares them at run time.

## wgpu-native fork gaps

The binding covers every function in the yml. The pinned fork
(`holt-extras.patch`) implements the entry points upstream still lists in
`src/unimplemented.rs`. Calls that have no real backend do not abort:
`wgpuGetProcAddress` returns NULL, `wgpuInstanceWaitAny` returns
`WGPUWaitStatus_Error`, `wgpuExternalTexture*` is a no-op, and
`wgpuTextureGetTextureBindingViewDimension` returns Undefined.

## Test

```bash
moon test webgpu --target native
```
