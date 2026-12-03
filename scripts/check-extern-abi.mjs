#!/usr/bin/env node
// Static ABI linter for MoonBit v0.10.22 `--target js` `extern "js"` signatures.
// Scans all non-test `.mbt` files (hand-written and generated) and validates every
// `extern "js" fn` parameter and return type against `scripts/abi.mjs`.
//
// Usage:
//   node scripts/check-extern-abi.mjs [--report] [--json] [path ...]
//
// Exit codes:
//   0 — zero ABI violations (or `--report` mode)
//   1 — one or more ABI violations found (strict mode, default)

import { readdirSync, readFileSync, statSync } from "node:fs"
import { join, relative, resolve, sep } from "node:path"
import { classifyExternType, splitTopLevel } from "./abi.mjs"

// `generated` is skipped when scanning the repo root because every `generated/<Pkg>/*.generated.mbt`
// is symlinked 1-to-1 as `<Pkg>/*.generated.mbt`. Passing `generated/...` explicitly still scans it.
const SKIP_DIRS = new Set(["_build", "node_modules", ".git", ".mooncakes", "_release", "generated"])

// The ONLY functions allowed to accept raw unnormalized `Int64` / `UInt`/`UInt32` directly in `extern "js"`
// are the canonical normalizer helpers in `JsRuntime/ffi.mbt` themselves.
const CANONICAL_INT64_NORMALIZERS = new Set(["JsRuntime/ffi.mbt::i64_to_js"])
const CANONICAL_UINT_NORMALIZERS = new Set(["JsRuntime/ffi.mbt::u32_to_js"])

// Explicit allowlist of `extern "js"` helpers verified to return genuine JS `BigInt` (`Int64` / `UInt64`).
// Every other `extern "js"` returning `Int64` or `UInt64` (or accepting `UInt64`) is flagged for audit.
const INT64_RETURN_ALLOWLIST = new Set([
  "JsRuntime/ffi.mbt::num_to_i64_trunc",
])
const CANONICAL_UINT64_NORMALIZERS = new Set([])
const UINT64_RETURN_ALLOWLIST = new Set([])

// Explicit allowlist of hand-written `extern "js"` helpers whose JS implementations
// are verified to return bounded or `| 0`-truncated 32-bit integers.
// Every other `extern "js"` MUST NOT return raw `Int`/`Int32`/`UInt`/`UInt32`.
const BOUNDED_INT_RETURN_ALLOWLIST = new Set([
  "JsRuntime/ffi.mbt::to_int32",
  "JsRuntime/ffi.mbt::to_u32",
  "JsRuntime/error.mbt::ffi_error_code",
  "JsRuntime/global.mbt::ffi_set_timeout",
  "JsRuntime/global.mbt::ffi_set_interval",
  "JsRuntime/raf.mbt::ffi_request_animation_frame",
  "JsRuntime/realm.mbt::VirtualClock::frame",
  "JsRuntime/realm.mbt::VirtualClock::pending_count",
])

const argv = process.argv.slice(2)
const reportOnly = argv.includes("--report")
const jsonOutput = argv.includes("--json")
const targets = argv.filter((a) => !a.startsWith("--"))

const repoRoot = process.cwd()

function toPosix(p) {
  return p.split(sep).join("/")
}

function collectMbtFiles(rootPath, acc = []) {
  const st = statSync(rootPath)
  if (st.isFile()) {
    if (rootPath.endsWith(".mbt") && !rootPath.endsWith("_test.mbt")) {
      acc.push(rootPath)
    }
    return acc
  }
  for (const ent of readdirSync(rootPath, { withFileTypes: true })) {
    if (SKIP_DIRS.has(ent.name)) continue
    const full = join(rootPath, ent.name)
    if (ent.isDirectory()) {
      collectMbtFiles(full, acc)
    } else if (ent.name.endsWith(".mbt") && !ent.name.endsWith("_test.mbt")) {
      acc.push(full)
    }
  }
  return acc
}

/**
 * Strip `//` line comments and `#|` / `$|` inline lines, preserving line numbers by replacing
 * stripped characters with spaces.
 */
function stripCommentsPreservingLines(src) {
  const lines = src.split("\n")
  return lines
    .map((line) => {
      if (/^\s*(?:#\||$\|)/.test(line)) return " ".repeat(line.length)
      let inStr = false
      let esc = false
      for (let i = 0; i < line.length; i++) {
        const ch = line[i]
        if (inStr) {
          if (esc) esc = false
          else if (ch === "\\") esc = true
          else if (ch === "\"") inStr = false
        } else {
          if (ch === "\"") inStr = true
          else if (ch === "/" && line[i + 1] === "/") {
            return line.slice(0, i) + " ".repeat(line.length - i)
          }
        }
      }
      return line
    })
    .join("\n")
}

/**
 * Count textual occurrences of `extern "js"` outside string literals, comments, and `#|` lines.
 */
function countExternJsOccurrences(cleaned) {
  let count = 0
  let inStr = false
  let esc = false
  for (let i = 0; i < cleaned.length; i++) {
    const ch = cleaned[i]
    if (inStr) {
      if (esc) esc = false
      else if (ch === "\\") esc = true
      else if (ch === "\"") inStr = false
      continue
    }
    if (ch === "\"") {
      inStr = true
      continue
    }
    if (
      ch === "e" &&
      (i === 0 || !/[A-Za-z0-9_]/.test(cleaned[i - 1])) &&
      cleaned.startsWith("extern", i)
    ) {
      const m = /^extern[ \t]+"js"/.exec(cleaned.slice(i))
      if (m) {
        count++
        i += m[0].length - 1
      }
    }
  }
  return count
}

/**
 * Collect all `#external` type names declared in the repo (both unqualified `Name` and `@Pkg.Name`),
 * returning both the set and a file-content cache so files are read once.
 */
function collectExternalTypes(allRepoFiles) {
  const externalTypes = new Set(["Any", "@JsRuntime.Any"])
  const fileCache = new Map()
  const re =
    /(?:^|\n)[ \t]*#external\b[^\n]*\n(?:[ \t]*(?:#|\/\/)[^\n]*\n|[ \t]*\n)*[ \t]*(?:pub(?:\([^)]*\))?[ \t]+)?type[ \t]+([A-Z][A-Za-z0-9_]*)/g
  for (const f of allRepoFiles) {
    const src = readFileSync(f, "utf8")
    fileCache.set(f, src)
    const rel = toPosix(relative(repoRoot, f))
    const pkgDir = rel.includes("/") ? rel.slice(0, rel.lastIndexOf("/")) : ""
    const pkgShort = pkgDir.includes("/") ? pkgDir.slice(pkgDir.lastIndexOf("/") + 1) : pkgDir
    re.lastIndex = 0
    let m
    while ((m = re.exec(src))) {
      const name = m[1]
      externalTypes.add(name)
      if (pkgShort) externalTypes.add(`@${pkgShort}.${name}`)
    }
  }
  return { externalTypes, fileCache }
}

/**
 * Parse every `extern "js" fn ...(...) [-> ...] =` declaration in a `.mbt` file,
 * including `Type::method`, `priv`, and generic `fn[T] name(...)` / `fn name[T](...)` forms.
 */
function parseExternDecls(src) {
  const cleaned = stripCommentsPreservingLines(src)
  const externTextCount = countExternJsOccurrences(cleaned)
  const decls = []
  const re =
    /(?:^|\n)[ \t]*(?:(?:priv|pub(?:\([^)]*\))?)\s+)?extern[ \t]+"js"[ \t]+fn(?:\s*(\[[^\]]*\]))?\s+([A-Za-z0-9_:]+)(?:\s*(\[[^\]]*\]))?\s*\(/g
  let lastLineIdx = 0
  let lastLineNum = 1
  let m
  while ((m = re.exec(cleaned))) {
    const tparams = (m[1] || m[3] || "").trim()
    const fnName = m[2]
    const declStart = m.index + (m[0].startsWith("\n") ? 1 : 0)
    for (let k = lastLineIdx; k < declStart; k++) {
      if (cleaned.charCodeAt(k) === 10) lastLineNum++
    }
    lastLineIdx = declStart
    const declLine = lastLineNum
    let i = m.index + m[0].length
    let depth = 1
    const paramsStart = i
    while (i < cleaned.length && depth > 0) {
      const ch = cleaned[i]
      if (ch === "(") depth++
      else if (ch === ")") depth--
      i++
    }
    if (depth !== 0) continue
    const paramsRaw = cleaned.slice(paramsStart, i - 1)
    const afterParams = i
    let eqIdx = -1
    let d = 0
    for (let j = afterParams; j < cleaned.length; j++) {
      const ch = cleaned[j]
      if (ch === "(" || ch === "[" || ch === "{") d++
      else if (ch === ")" || ch === "]" || ch === "}") d--
      else if (d === 0 && ch === "=") {
        eqIdx = j
        break
      }
    }
    if (eqIdx < 0) continue
    const retClause = cleaned.slice(afterParams, eqIdx).trim()
    let retType = ""
    if (retClause.startsWith("->")) {
      retType = retClause.slice(2).trim()
    }
    const params = []
    for (const part of splitTopLevel(paramsRaw, ",")) {
      const trimmed = part.trim()
      if (!trimmed) continue
      const colonIdx = trimmed.indexOf(":")
      if (colonIdx < 0) continue
      const name = trimmed.slice(0, colonIdx).trim()
      const type = trimmed.slice(colonIdx + 1).replace(/\s+/g, " ").trim()
      params.push({ name, type })
    }
    decls.push({
      fnName,
      tparams,
      line: declLine,
      params,
      retType: retType.replace(/\s+/g, " ").trim(),
    })
  }
  return { decls, externTextCount }
}

// Always scan all repo files for `#external` declarations so cross-package `@Pkg.Type?` is recognized accurately.
const allRepoFiles = collectMbtFiles(repoRoot)
const { externalTypes, fileCache } = collectExternalTypes(allRepoFiles)

const scanFiles = targets.length > 0
  ? targets.flatMap((t) => collectMbtFiles(resolve(repoRoot, t)))
  : allRepoFiles

scanFiles.sort()

let totalExterns = 0
let totalExternTextOccurrences = 0
const violations = []

for (const file of scanFiles) {
  const rel = toPosix(relative(repoRoot, file))
  const src = fileCache.get(file) ?? readFileSync(file, "utf8")
  const { decls, externTextCount } = parseExternDecls(src)
  totalExternTextOccurrences += externTextCount
  if (externTextCount !== decls.length) {
    violations.push({
      file: rel,
      line: 1,
      fn: "<parser>",
      slot: "file",
      type: `extern "js" count=${externTextCount}, parsed=${decls.length}`,
      code: "unparsed_extern_decl",
      reason: `Found ${externTextCount} textual \`extern "js"\` occurrence(s) but parsed ${decls.length} declaration(s); update parser or fix syntax.`,
    })
  }

  for (const decl of decls) {
    totalExterns++
    const key = `${rel}::${decl.fnName}`
    const allowRawInt64Param = CANONICAL_INT64_NORMALIZERS.has(key)
    const allowRawInt64Return = INT64_RETURN_ALLOWLIST.has(key)
    const allowRawUInt64Param = CANONICAL_UINT64_NORMALIZERS.has(key)
    const allowRawUInt64Return = UINT64_RETURN_ALLOWLIST.has(key)
    const allowRawUIntParam = CANONICAL_UINT_NORMALIZERS.has(key)
    const allowRawInt32Return = BOUNDED_INT_RETURN_ALLOWLIST.has(key)

    if (decl.tparams) {
      violations.push({
        file: rel,
        line: decl.line,
        fn: decl.fnName,
        slot: "type_params",
        type: decl.tparams,
        code: "generic_extern",
        reason: `Generic \`extern "js"\` declaration \`${decl.fnName}${decl.tparams}\` is forbidden in MoonBit JS FFI.`,
      })
    }

    for (const p of decl.params) {
      const check = classifyExternType(p.type, {
        position: "param",
        externalTypes,
        allowRawInt64Param,
        allowRawInt64Return,
        allowRawUInt64Param,
        allowRawUInt64Return,
        allowRawUIntParam,
        allowRawInt32Return,
        strictExternalOption: true,
      })
      if (!check.allowed) {
        violations.push({
          file: rel,
          line: decl.line,
          fn: decl.fnName,
          slot: `param ${p.name}`,
          type: p.type,
          code: check.code,
          reason: check.reason,
        })
      }
    }

    if (decl.retType) {
      const check = classifyExternType(decl.retType, {
        position: "return",
        externalTypes,
        allowRawInt64Param,
        allowRawInt64Return,
        allowRawUInt64Param,
        allowRawUInt64Return,
        allowRawUIntParam,
        allowRawInt32Return,
        strictExternalOption: true,
      })
      if (!check.allowed) {
        violations.push({
          file: rel,
          line: decl.line,
          fn: decl.fnName,
          slot: "return",
          type: decl.retType,
          code: check.code,
          reason: check.reason,
        })
      }
    }
  }
}

if (jsonOutput) {
  console.log(
    JSON.stringify(
      {
        filesScanned: scanFiles.length,
        externsScanned: totalExterns,
        externTextOccurrences: totalExternTextOccurrences,
        violationCount: violations.length,
        violations,
      },
      null,
      2,
    ),
  )
} else {
  const byCode = new Map()
  for (const v of violations) {
    byCode.set(v.code, (byCode.get(v.code) ?? 0) + 1)
  }
  console.log(
    `check-extern-abi: scanned ${scanFiles.length} file(s), ${totalExterns} extern "js" fn(s) (text=${totalExternTextOccurrences}), ${violations.length} violation(s)`,
  )
  if (violations.length > 0) {
    console.log("Summary by category:")
    for (const [code, count] of [...byCode.entries()].sort((a, b) => b[1] - a[1])) {
      console.log(`  - ${code}: ${count}`)
    }
    console.log("Violations:")
    for (const v of violations) {
      console.log(`  ${v.file}:${v.line} ${v.fn} [${v.slot}: ${v.type}] (${v.code}) — ${v.reason}`)
    }
  }
}

if (!reportOnly && violations.length > 0) {
  process.exit(1)
}
