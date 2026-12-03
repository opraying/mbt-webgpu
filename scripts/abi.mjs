// Single source of truth for MoonBit v0.10.22 (`--target js`) FFI ABI rules.
// Shared by `scripts/check-extern-abi.mjs` and JS FFI tooling for `mbt-js`.
//
// Verified empirically in debug and `--release` modes on moonc v0.10.22:
// - Sentinel-None options (MUST NEVER appear in `extern "js"`):
//     `Bool?`, `Unit?`, `Char?`, `Byte?` -> `None` is `-1` (NOT `undefined`!)
//     `Int16?`, `UInt16?`                -> `None` is `65536` (out-of-range sentinel)
// - Boxed options (MUST NEVER appear in `extern "js"`):
//     `Double?`, `Float?`, `#external?`, `T??`, generic `T?` -> `{ $tag: 1, _0 } | { $tag: 0 }`
//     Feeding JS `undefined` into a boxed option return throws TypeError on `.$tag`.
// - Unboxed `undefined`-None options:
//     `String?`, `Int?`, `Int32?`, `Int64?`, `UInt64?`, `Bytes?`, `FixedArray[T]?`
//     Note: JS `null` decodes as `Some(null)` — outputs that may be `null` MUST check `@JsRuntime.is_nullish`.
// - Signed/unsigned integer boundary rules:
//     `Int64` inputs cross in unsigned two's-complement BigInt form -> normalize via `@JsRuntime.i64_to_js` (`BigInt.asIntN(64, x)`).
//     `Int64` returns expect JS `BigInt` (NOT JS `number`!) -> flagged unless verified/allowlisted or converted via `@JsRuntime.num_to_i64_trunc`.
//     `UInt64` crosses as 64-bit JS `BigInt` (JS `number` loses precision above `2^53 - 1`) -> flagged on both param and return unless verified/allowlisted.
//     `UInt` inputs cross in signed int32 form -> normalize via `@JsRuntime.u32_to_js` (`x >>> 0`).
//     `Int` / `Int32` / `UInt` returns are NOT truncated by moonc -> normalize via `@JsRuntime.to_int32` / `@JsRuntime.to_u32` (`| 0`) unless JS provably yields int32.
// - Forbidden wrapper/view/container types in `extern "js"`:
//     `Array[T]` (`{ buf, len }`), `ArrayView[T]` (`{ buf, start, end }`),
//     `StringView`, `BytesView`, `Map[K, V]`, tuples `(A, B)`, `Result[A, E]`, `Json`.

/** Option base types whose `None` representation is a numeric sentinel (-1 or 65536), NOT `undefined`. */
export const SENTINEL_OPTION_BASES = new Set([
  "Bool",
  "Unit",
  "Char",
  "Byte",
  "Int16",
  "UInt16",
])

/** Option base types whose `Option` representation is boxed (`{ $tag: 1, _0 } | { $tag: 0 }`). */
export const BOXED_OPTION_BASES = new Set([
  "Double",
  "Float",
])

/** Option base types that cross unboxed with `undefined` for `None` (only when `null` is impossible). */
export const SAFE_UNBOXED_OPTION_BASES = new Set([
  "String",
  "Int",
  "Int32",
  "Int64",
  "UInt64",
  "Bytes",
])

/** MoonBit container/view/ADT types that MUST NEVER cross `extern "js"` directly. */
export const FORBIDDEN_EXTERN_CONTAINERS = new Set([
  "Array",
  "ArrayView",
  "ReadOnlyArray",
  "StringView",
  "BytesView",
  "Map",
  "Result",
  "Json",
])

/** Built-in primitive types safe as direct `extern "js"` input parameters (excludes `Int64`/`UInt64`/`UInt`). */
export const DIRECT_FFI_INPUT_PRIMITIVES = new Set([
  "String",
  "Bool",
  "Int",
  "Int32",
  "Double",
  "Bytes",
])

/** Built-in primitive types safe as direct `extern "js"` return types (excludes raw `Int`/`Int32`/`Int64`/`UInt64` unless verified). */
export const DIRECT_FFI_RETURN_PRIMITIVES = new Set([
  "String",
  "Bool",
  "Double",
  "Bytes",
  "Unit",
])

/** Known `#external` JS handle names that are always boxed under `T?`. */
export const ALWAYS_EXTERNAL_TYPES = new Set([
  "Any",
  "@JsRuntime.Any",
  "Promise",
  "@JsRuntime.Promise",
  "Nullable",
  "@JsRuntime.Nullable",
  "Nullish",
  "@JsRuntime.Nullish",
  "TypeOf",
  "@JsRuntime.TypeOf",
  "VirtualClock",
  "@JsRuntime.VirtualClock",
])

/**
 * Split a type/parameter list string on `sep` at bracket/paren depth 0.
 * @param {string} str
 * @param {string} [sep]
 * @returns {string[]}
 */
export function splitTopLevel(str, sep = ",") {
  const out = []
  let depth = 0
  let cur = ""
  for (let i = 0; i < str.length; i++) {
    const ch = str[i]
    if (ch === "(" || ch === "[" || ch === "{") depth++
    else if (ch === ")" || ch === "]" || ch === "}") depth--
    if (depth === 0 && str.startsWith(sep, i)) {
      out.push(cur)
      cur = ""
      i += sep.length - 1
      continue
    }
    cur += ch
  }
  out.push(cur)
  return out
}

/**
 * Find the index of top-level `->` in a function type string, or -1 if not a function type.
 * @param {string} typeStr
 * @returns {number}
 */
function findTopLevelArrow(typeStr) {
  let depth = 0
  for (let i = 0; i < typeStr.length - 1; i++) {
    const ch = typeStr[i]
    if (ch === "(" || ch === "[" || ch === "{") depth++
    else if (ch === ")" || ch === "]" || ch === "}") depth--
    else if (depth === 0 && ch === "-" && typeStr[i + 1] === ">") {
      return i
    }
  }
  return -1
}

function normalizeTypeText(raw) {
  return String(raw ?? "").replace(/\s+/g, " ").trim()
}

/**
 * Detect whether a MoonBit type string is `T?` or `Option[T]`.
 * @param {string} raw
 * @returns {{ isOptional: boolean, inner: string }}
 */
export function unwrapOptionType(raw) {
  const t = normalizeTypeText(raw)
  if (!t) return { isOptional: false, inner: "" }
  if (findTopLevelArrow(t) >= 0) {
    return { isOptional: false, inner: t }
  }
  if (t.endsWith("?")) {
    let inner = t.slice(0, -1).trim()
    if (inner.startsWith("(") && inner.endsWith(")") && !isTupleType(inner)) {
      let depth = 0
      let wrapsWhole = true
      for (let i = 0; i < inner.length; i++) {
        if (inner[i] === "(") depth++
        else if (inner[i] === ")") depth--
        if (depth === 0 && i < inner.length - 1) {
          wrapsWhole = false
          break
        }
      }
      if (wrapsWhole) inner = inner.slice(1, -1).trim()
    }
    return { isOptional: true, inner }
  }
  const mOpt = /^(?:@[A-Za-z0-9_.]+\.)?Option\[([\s\S]+)\]$/.exec(t)
  if (mOpt) {
    return { isOptional: true, inner: mOpt[1].trim() }
  }
  return { isOptional: false, inner: t }
}

/**
 * Detect whether a MoonBit type string is a tuple `(T1, T2, ...)` (and NOT a function type `(T1, T2) -> R`).
 * @param {string} raw
 * @returns {boolean}
 */
export function isTupleType(raw) {
  const t = normalizeTypeText(raw)
  if (!t.startsWith("(") || !t.endsWith(")")) return false
  if (findTopLevelArrow(t) >= 0) return false
  let depth = 0
  for (let i = 0; i < t.length; i++) {
    if (t[i] === "(") depth++
    else if (t[i] === ")") depth--
    if (depth === 0 && i < t.length - 1) return false
  }
  const inner = t.slice(1, -1)
  return splitTopLevel(inner, ",").length >= 2
}

/**
 * Detect whether a MoonBit type string is a function type `(P1, P2) -> R` (including `() -> R`).
 * @param {string} raw
 * @returns {{ isFn: boolean, params: string[], ret: string }}
 */
export function parseFunctionType(raw) {
  const t = normalizeTypeText(raw)
  const arrowIdx = findTopLevelArrow(t)
  if (arrowIdx < 0) return { isFn: false, params: [], ret: "" }
  const lhs = t.slice(0, arrowIdx).trim()
  const rhs = t.slice(arrowIdx + 2).trim()
  let params = []
  if (lhs.startsWith("(") && lhs.endsWith(")")) {
    const inner = lhs.slice(1, -1).trim()
    if (inner) {
      params = splitTopLevel(inner, ",").map((p) => p.trim()).filter(Boolean)
    }
  } else if (lhs) {
    params = [lhs]
  }
  return { isFn: true, params, ret: rhs }
}

/**
 * Extract the head type constructor name (unqualified) and generic arguments of `Name[A, B]`.
 * @param {string} raw
 * @returns {{ qualified: string, head: string, typeArgs: string[] }}
 */
export function parseTypeHead(raw) {
  const t = normalizeTypeText(raw)
  const bracketIdx = t.indexOf("[")
  const qualified = bracketIdx >= 0 ? t.slice(0, bracketIdx).trim() : t
  const head = qualified.replace(/^@[^.]+\./, "")
  let typeArgs = []
  if (bracketIdx >= 0 && t.endsWith("]")) {
    const inner = t.slice(bracketIdx + 1, -1).trim()
    if (inner) {
      typeArgs = splitTopLevel(inner, ",").map((a) => a.trim()).filter(Boolean)
    }
  }
  return { qualified, head, typeArgs }
}

/**
 * Check whether a type name refers to a known `#external` type.
 * @param {string} innerType
 * @param {Set<string> | null | undefined} externalTypes
 * @returns {boolean}
 */
export function isKnownExternalType(innerType, externalTypes = null) {
  const t = normalizeTypeText(innerType)
  if (ALWAYS_EXTERNAL_TYPES.has(t)) return true
  const { qualified, head } = parseTypeHead(t)
  if (ALWAYS_EXTERNAL_TYPES.has(qualified) || ALWAYS_EXTERNAL_TYPES.has(head)) return true
  if (externalTypes && (externalTypes.has(t) || externalTypes.has(qualified) || externalTypes.has(head))) {
    return true
  }
  return false
}

/**
 * Classify whether a MoonBit type string is permitted inside an `extern "js"` signature.
 *
 * @param {string} mbtType
 * @param {object} [opts]
 * @param {"param" | "return"} [opts.position="param"]
 * @param {Set<string> | null} [opts.externalTypes=null] Known `#external` type names (unqualified or `@Pkg.Name`)
 * @param {boolean} [opts.allowRawInt64Param=false] True only for the canonical `@JsRuntime.i64_to_js` normalizer
 * @param {boolean} [opts.allowRawInt64Return=false] True only for audited JS BigInt returns / `@JsRuntime.num_to_i64_trunc`
 * @param {boolean} [opts.allowRawUInt64Param=false] True only for verified canonical `UInt64` normalizers
 * @param {boolean} [opts.allowRawUInt64Return=false] True only for audited JS BigInt returns (`UInt64`)
 * @param {boolean} [opts.allowRawUIntParam=false] True only for the canonical `@JsRuntime.u32_to_js` normalizer
 * @param {boolean} [opts.allowRawInt32Return=false] True only for verified bounded/truncated int32/uint32 extern returns
 * @param {boolean} [opts.strictExternalOption=false] When true, treat unknown capitalized `Foo?` as potentially `#external?`
 * @returns {{ allowed: boolean, code: string | null, reason: string | null, offendingType: string | null }}
 */
export function classifyExternType(mbtType, opts = {}) {
  const {
    position = "param",
    externalTypes = null,
    allowRawInt64Param = false,
    allowRawInt64Return = false,
    allowRawUInt64Param = false,
    allowRawUInt64Return = false,
    allowRawUIntParam = false,
    allowRawInt32Return = false,
    strictExternalOption = false,
  } = opts
  const t = normalizeTypeText(mbtType)
  if (!t) return { allowed: true, code: null, reason: null, offendingType: null }

  // 1. Function type: recurse with flipped polarity for callback parameters.
  const fnInfo = parseFunctionType(t)
  if (fnInfo.isFn) {
    const cbParamPos = position === "param" ? "return" : "param"
    const cbRetPos = position === "param" ? "param" : "return"
    for (const p of fnInfo.params) {
      const res = classifyExternType(p, {
        ...opts,
        position: cbParamPos,
      })
      if (!res.allowed) return res
    }
    return classifyExternType(fnInfo.ret, {
      ...opts,
      position: cbRetPos,
    })
  }

  // 2. Tuple type: `(A, B)` crosses as `{ _0, _1 }`, NOT a JS array.
  if (isTupleType(t)) {
    return {
      allowed: false,
      code: "forbidden_tuple",
      reason: `Tuple type \`${t}\` crosses JS as \`{ _0, _1 }\`, not a JS array; marshal via \`@JsRuntime.Any\`.`,
      offendingType: t,
    }
  }

  // 3. Option type: `T?` or `Option[T]`
  const opt = unwrapOptionType(t)
  if (opt.isOptional) {
    const inner = opt.inner
    if (unwrapOptionType(inner).isOptional) {
      return {
        allowed: false,
        code: "forbidden_nested_option",
        reason: `Nested option \`${t}\` is boxed (\`{ $tag, _0 }\`); marshal via \`@JsRuntime.Any\`.`,
        offendingType: t,
      }
    }
    const { head: innerHead, typeArgs: innerArgs } = parseTypeHead(inner)
    if (SENTINEL_OPTION_BASES.has(innerHead)) {
      const sentinel = innerHead === "Int16" || innerHead === "UInt16" ? "65536" : "-1"
      return {
        allowed: false,
        code: "forbidden_sentinel_option",
        reason: `\`${t}\` represents \`None\` as \`${sentinel}\` (NOT \`undefined\`) in MoonBit JS ABI; pass/return \`@JsRuntime.Any\` instead.`,
        offendingType: t,
      }
    }
    if (BOXED_OPTION_BASES.has(innerHead)) {
      return {
        allowed: false,
        code: "forbidden_boxed_option",
        reason: `\`${t}\` is boxed (\`{ $tag: 1, _0 } | { $tag: 0 }\`) in MoonBit JS ABI; pass/return \`@JsRuntime.Any\` with \`@JsRuntime.identity_option\`.`,
        offendingType: t,
      }
    }
    const innerIsExternalMap = innerHead === "Map" && innerArgs.length === 0 && isKnownExternalType(inner, externalTypes)
    if ((FORBIDDEN_EXTERN_CONTAINERS.has(innerHead) && !innerIsExternalMap) || isTupleType(inner)) {
      return {
        allowed: false,
        code: "forbidden_container",
        reason: `\`${t}\` wraps a MoonBit-internal container/tuple \`${inner}\`; marshal via \`@JsRuntime.Any\`.`,
        offendingType: t,
      }
    }
    if ((innerHead === "UInt" || innerHead === "UInt32") && position === "param" && !allowRawUIntParam) {
      return {
        allowed: false,
        code: "unnormalized_uint_param",
        reason: `\`${t}\` crosses JS in signed int32 form; normalize via \`@JsRuntime.u32_to_js\`.`,
        offendingType: t,
      }
    }
    if (innerHead === "Int64" && position === "param" && !allowRawInt64Param) {
      return {
        allowed: false,
        code: "unnormalized_int64_param",
        reason: `\`${t}\` crosses JS in unsigned two's-complement BigInt form; normalize via \`@JsRuntime.i64_to_js\`.`,
        offendingType: t,
      }
    }
    if (innerHead === "Int64" && position === "return" && !allowRawInt64Return) {
      return {
        allowed: false,
        code: "unverified_int64_return",
        reason: `\`${t}\` return expects JS \`BigInt | undefined\` (NOT JS \`number\`); audit host BigInt semantics or return \`Double\` / use \`@JsRuntime.num_to_i64_trunc\`.`,
        offendingType: t,
      }
    }
    if (innerHead === "UInt64" && position === "param" && !allowRawUInt64Param) {
      return {
        allowed: false,
        code: "unnormalized_uint64_param",
        reason: `\`${t}\` crosses JS as 64-bit BigInt (JS \`number\` loses precision above \`2^53 - 1\`); marshal via \`@JsRuntime.Any\` or a verified \`UInt64\` normalizer.`,
        offendingType: t,
      }
    }
    if (innerHead === "UInt64" && position === "return" && !allowRawUInt64Return) {
      return {
        allowed: false,
        code: "unverified_uint64_return",
        reason: `\`${t}\` return expects JS \`BigInt | undefined\` (NOT JS \`number\`, which loses precision above \`2^53 - 1\`); audit host BigInt semantics or marshal via \`@JsRuntime.Any\`.`,
        offendingType: t,
      }
    }
    if (
      position === "return" &&
      (innerHead === "Int" || innerHead === "Int32" || innerHead === "UInt" || innerHead === "UInt32") &&
      !allowRawInt32Return
    ) {
      const helper = innerHead === "UInt" || innerHead === "UInt32" ? "@JsRuntime.to_u32" : "@JsRuntime.to_int32"
      return {
        allowed: false,
        code: "untruncated_int_return",
        reason: `\`${t}\` return is NOT truncated by moonc and treats JS \`null\` as \`Some(null)\`; return \`@JsRuntime.Any\` and normalize via \`${helper}\`.`,
        offendingType: t,
      }
    }
    if (isKnownExternalType(inner, externalTypes)) {
      return {
        allowed: false,
        code: "forbidden_external_option",
        reason: `\`${t}\` is \`#external?\`, which is boxed (\`{ $tag: 1, _0 } | { $tag: 0 }\`) and throws on \`undefined\`; marshal via \`@JsRuntime.Any\`.`,
        offendingType: t,
      }
    }
    if (innerHead === "FixedArray") {
      return classifyExternType(inner, opts)
    }
    if (strictExternalOption && !SAFE_UNBOXED_OPTION_BASES.has(innerHead)) {
      return {
        allowed: false,
        code: "forbidden_unknown_option",
        reason: `Optional type \`${t}\` is not in the guaranteed-unboxed primitive set; marshal via \`@JsRuntime.Any\`.`,
        offendingType: t,
      }
    }
    return { allowed: true, code: null, reason: null, offendingType: null }
  }

  // 4. Container / view / ADT checks (allow `#external` JS `Map` handle with 0 type args)
  const { head, typeArgs } = parseTypeHead(t)
  const isExternalMap = head === "Map" && typeArgs.length === 0 && isKnownExternalType(t, externalTypes)
  if (FORBIDDEN_EXTERN_CONTAINERS.has(head) && !isExternalMap) {
    return {
      allowed: false,
      code: "forbidden_container",
      reason: `\`${t}\` has a MoonBit-internal JS representation and MUST NOT appear in \`extern "js"\` signatures; use \`FixedArray\` or \`@JsRuntime.Any\`.`,
      offendingType: t,
    }
  }

  // 5. `FixedArray[T]` — allowed iff element `T` is extern-safe
  if (head === "FixedArray") {
    if (typeArgs.length === 1) {
      return classifyExternType(typeArgs[0], opts)
    }
    return { allowed: true, code: null, reason: null, offendingType: null }
  }

  // 6. `Int64` / `UInt64` / `UInt` input normalization checks
  if (head === "Int64" && position === "param" && !allowRawInt64Param) {
    return {
      allowed: false,
      code: "unnormalized_int64_param",
      reason: `\`Int64\` input crosses JS in unsigned two's-complement BigInt form; accept \`@JsRuntime.Any\` and pass \`@JsRuntime.i64_to_js(x)\`.`,
      offendingType: t,
    }
  }
  if (head === "UInt64" && position === "param" && !allowRawUInt64Param) {
    return {
      allowed: false,
      code: "unnormalized_uint64_param",
      reason: `\`UInt64\` input crosses JS as 64-bit BigInt (JS \`number\` loses precision above \`2^53 - 1\`); accept \`@JsRuntime.Any\` or use a verified normalizer.`,
      offendingType: t,
    }
  }
  if ((head === "UInt" || head === "UInt32") && position === "param" && !allowRawUIntParam) {
    return {
      allowed: false,
      code: "unnormalized_uint_param",
      reason: `\`${head}\` input crosses JS in signed int32 form; accept \`@JsRuntime.Any\` and pass \`@JsRuntime.u32_to_js(x)\`.`,
      offendingType: t,
    }
  }

  // 7. `Int64` / `UInt64` return audit checks
  if (position === "return" && head === "Int64" && !allowRawInt64Return) {
    return {
      allowed: false,
      code: "unverified_int64_return",
      reason: `\`Int64\` return expects JS \`BigInt\` (NOT JS \`number\`); audit host BigInt semantics or return \`Double\` / use \`@JsRuntime.num_to_i64_trunc\`.`,
      offendingType: t,
    }
  }
  if (position === "return" && head === "UInt64" && !allowRawUInt64Return) {
    return {
      allowed: false,
      code: "unverified_uint64_return",
      reason: `\`UInt64\` return expects JS \`BigInt\` (NOT JS \`number\`, which loses precision above \`2^53 - 1\`); audit host BigInt semantics or marshal via \`@JsRuntime.Any\`.`,
      offendingType: t,
    }
  }

  // 8. `Int`/`Int32`/`UInt`/`UInt32` return truncation checks
  if (
    position === "return" &&
    (head === "Int" || head === "Int32" || head === "UInt" || head === "UInt32") &&
    !allowRawInt32Return
  ) {
    const helper = head === "UInt" || head === "UInt32" ? "@JsRuntime.to_u32" : "@JsRuntime.to_int32"
    return {
      allowed: false,
      code: "untruncated_int_return",
      reason: `\`${head}\` return is NOT truncated by moonc (JS \`1.5\` or \`>2^31\` corrupts arithmetic/equality); return \`@JsRuntime.Any\` and normalize via \`${helper}\` (\`| 0\`).`,
      offendingType: t,
    }
  }

  return { allowed: true, code: null, reason: null, offendingType: null }
}

/**
 * Convenience predicate: can `mbtType` appear directly as an `extern "js"` parameter?
 * @param {string} mbtType
 * @param {object} [opts]
 * @returns {boolean}
 */
export function isAllowedExternParam(mbtType, opts = {}) {
  return classifyExternType(mbtType, {
    ...opts,
    position: "param",
    strictExternalOption: opts.strictExternalOption ?? true,
  }).allowed
}

/**
 * Convenience predicate: can `mbtType` appear directly as an `extern "js"` return type?
 * @param {string} mbtType
 * @param {object} [opts]
 * @returns {boolean}
 */
export function isAllowedExternReturn(mbtType, opts = {}) {
  const t = normalizeTypeText(mbtType)
  return classifyExternType(t, {
    ...opts,
    position: "return",
    allowRawInt32Return: opts.allowRawInt32Return ?? false,
    allowRawInt64Return: opts.allowRawInt64Return ?? false,
    allowRawUInt64Return: opts.allowRawUInt64Return ?? false,
    strictExternalOption: opts.strictExternalOption ?? true,
  }).allowed
}

/**
 * Check whether a non-optional scalar/external type can cross an `extern "js"` boundary directly.
 * @param {string} mbtType
 * @param {"in" | "out"} position
 * @param {Set<string> | null} [externalTypes]
 * @returns {boolean}
 */
export function isDirectFfiType(mbtType, position = "in", externalTypes = null) {
  const t = normalizeTypeText(mbtType)
  if (!t || t.endsWith("?") || t.includes("[") || t.includes("(")) return false
  if (position === "in") {
    if (DIRECT_FFI_INPUT_PRIMITIVES.has(t)) return true
  } else {
    if (DIRECT_FFI_RETURN_PRIMITIVES.has(t)) return true
  }
  return isKnownExternalType(t, externalTypes)
}

/**
 * Check whether an optional MoonBit type `baseMbt?` requires `@JsRuntime.Any` marshaling on input.
 * @param {string} baseMbt
 * @param {{ absent?: "undefined" | "null" }} [opts]
 * @returns {boolean}
 */
export function optionalParamNeedsJsMarshal(baseMbt, { absent = "undefined" } = {}) {
  if (absent === "null") return true
  const t = normalizeTypeText(baseMbt)
  return !(t === "String" || t === "Int" || t === "Int32" || t === "Bytes")
}
