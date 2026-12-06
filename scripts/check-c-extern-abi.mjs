#!/usr/bin/env node
// Static ABI linter for MoonBit v0.10.22 `--target native` `extern "C"` FFI boundaries.
// Scans `.mbt` and `.c`/`.m`/`.mm` files across one or more MoonBit native repos and enforces:
//   1. Perceus RC `#external` finalizer leak (`moonbit_make_external_object` returned as `#external`)
//   2. Forbidden `Option[T]` / `T?` in `extern "C"` parameters or returns
//   3. Forbidden internal containers/ADTs (`Array`, `ArrayView`, `StringView`, `BytesView`,
//      `Map`, `Result`, `Json`, tuples, `suberror`, payload `enum`) in `extern "C"`
//   4. Placement boundary (`extern "C"` in `<Pkg>/typed.mbt`, `examples/`, or non-Runtime/Tools `.mbt`)
//   5. Early-`raise` `keep_alive` UAF hazard (`check_*` / `raise` before non-`defer` `keep_alive*`)
//   6. `#borrow(...)` / `#owned(...)` consistency on GC-managed parameters (`Bytes`, `String`,
//      `FixedArray`, non-`#external` RC handle types, non-`#valtype` structs), plus `#borrow`
//      unguarded-`moonbit_decref` UAF and unused-`#owned` leak checks
//   7. No GIL release/hold, `moonbit_decref`/`moonbit_incref`, or MoonBit callback invocation
//      reachable from any `moonbit_make_external_object` finalizer (C call-graph BFS)
//   8. `FixedArray[T]` / `Bytes`+length C entrypoints must validate `Moonbit_array_length`
//      (or `hw_reader` / runtime length helper)
//
// Usage:
//   node scripts/check-c-extern-abi.mjs [--report] [--json] [<repo-dir> ...]
//
// Exit codes:
//   0 — zero violations (or `--report` mode)
//   1 — one or more violations found (strict mode, default)

import { readdirSync, readFileSync, statSync } from "node:fs"
import { join, relative, resolve, sep } from "node:path"

const SKIP_DIRS = new Set([
  "_build",
  "_cache",
  "_release",
  ".git",
  ".mooncakes",
  "node_modules",
  "generated",
  "reference",
  "kit",
  "metadata",
  "spikes",
])

const FORBIDDEN_CONTAINERS = new Set([
  "Array",
  "ArrayView",
  "ReadOnlyArray",
  "StringView",
  "BytesView",
  "Map",
  "Result",
  "Json",
])

const GC_MANAGED_HEADS = new Set(["Bytes", "String", "FixedArray"])

const CONSUMING_NAME_RE =
  /(?:^|_)(?:consume|take|retain|clone|wrap|assume|as_nullable|release|drop|box_new|pin|into_raw|steal)(?:_|$)/i

const argv = process.argv.slice(2)
const reportOnly = argv.includes("--report")
const jsonOutput = argv.includes("--json")
const targets = argv.filter((a) => !a.startsWith("--"))
const repoDirs = targets.length > 0 ? targets.map((t) => resolve(process.cwd(), t)) : [process.cwd()]

function toPosix(p) {
  return p.split(sep).join("/")
}

function splitTopLevel(str, sepChar = ",") {
  const out = []
  let depth = 0
  let cur = ""
  for (let i = 0; i < str.length; i++) {
    const ch = str[i]
    if (ch === "(" || ch === "[" || ch === "{") depth++
    else if (ch === ")" || ch === "]" || ch === "}") depth--
    if (depth === 0 && str.startsWith(sepChar, i)) {
      out.push(cur)
      cur = ""
      i += sepChar.length - 1
      continue
    }
    cur += ch
  }
  out.push(cur)
  return out
}

function findTopLevelArrow(typeStr) {
  let depth = 0
  for (let i = 0; i < typeStr.length - 1; i++) {
    const ch = typeStr[i]
    if (ch === "(" || ch === "[" || ch === "{") depth++
    else if (ch === ")" || ch === "]" || ch === "}") depth--
    else if (depth === 0 && ch === "-" && typeStr[i + 1] === ">") return i
  }
  return -1
}

function normalizeType(raw) {
  return String(raw ?? "").replace(/\s+/g, " ").trim()
}

function isTupleType(raw) {
  const t = normalizeType(raw)
  if (!t.startsWith("(") || !t.endsWith(")")) return false
  if (findTopLevelArrow(t) >= 0) return false
  let depth = 0
  for (let i = 0; i < t.length; i++) {
    if (t[i] === "(") depth++
    else if (t[i] === ")") depth--
    if (depth === 0 && i < t.length - 1) return false
  }
  return splitTopLevel(t.slice(1, -1), ",").length >= 2
}

function unwrapOptionType(raw) {
  const t = normalizeType(raw)
  if (!t || findTopLevelArrow(t) >= 0) return { isOptional: false, inner: t }
  if (t.endsWith("?")) {
    let inner = t.slice(0, -1).trim()
    if (inner.startsWith("(") && inner.endsWith(")") && !isTupleType(inner)) {
      let depth = 0
      let wraps = true
      for (let i = 0; i < inner.length; i++) {
        if (inner[i] === "(") depth++
        else if (inner[i] === ")") depth--
        if (depth === 0 && i < inner.length - 1) {
          wraps = false
          break
        }
      }
      if (wraps) inner = inner.slice(1, -1).trim()
    }
    return { isOptional: true, inner }
  }
  const mOpt = /^(?:@[A-Za-z0-9_.]+\.)?Option\[([\s\S]+)\]$/.exec(t)
  if (mOpt) return { isOptional: true, inner: mOpt[1].trim() }
  return { isOptional: false, inner: t }
}

function parseTypeHead(raw) {
  const t = normalizeType(raw)
  const bracketIdx = t.indexOf("[")
  const qualified = bracketIdx >= 0 ? t.slice(0, bracketIdx).trim() : t
  const head = qualified.replace(/^@[^.]+\./, "")
  let typeArgs = []
  if (bracketIdx >= 0 && t.endsWith("]")) {
    const inner = t.slice(bracketIdx + 1, -1).trim()
    if (inner) typeArgs = splitTopLevel(inner, ",").map((a) => a.trim()).filter(Boolean)
  }
  return { qualified, head, typeArgs }
}

function parseFunctionType(raw) {
  const t = normalizeType(raw)
  const arrowIdx = findTopLevelArrow(t)
  if (arrowIdx < 0) return { isFn: false, params: [], ret: "" }
  const lhs = t.slice(0, arrowIdx).trim()
  const rhs = t.slice(arrowIdx + 2).trim()
  let params = []
  if (lhs.startsWith("(") && lhs.endsWith(")")) {
    const inner = lhs.slice(1, -1).trim()
    if (inner) params = splitTopLevel(inner, ",").map((p) => p.trim()).filter(Boolean)
  } else if (lhs) {
    params = [lhs]
  }
  return { isFn: true, params, ret: rhs }
}

/**
 * Walk a repo directory in one pass, collecting `.mbt` (non-`_test.mbt`) and C/ObjC source files.
 */
function collectRepoFiles(rootPath) {
  const mbtFiles = []
  const cFiles = []
  function walk(dir) {
    for (const ent of readdirSync(dir, { withFileTypes: true })) {
      if (SKIP_DIRS.has(ent.name)) continue
      const full = join(dir, ent.name)
      if (ent.isDirectory()) {
        walk(full)
      } else if (ent.isFile() || ent.isSymbolicLink()) {
        if (ent.name.endsWith(".mbt") && !ent.name.endsWith("_test.mbt")) {
          mbtFiles.push(full)
        } else if (ent.name.endsWith(".c") || ent.name.endsWith(".m") || ent.name.endsWith(".mm")) {
          cFiles.push(full)
        }
      }
    }
  }
  if (statSync(rootPath).isDirectory()) walk(rootPath)
  mbtFiles.sort()
  cFiles.sort()
  return { mbtFiles, cFiles }
}

/**
 * Strip C comments and string/char literals using fast `indexOf` jumps (V8 native speed).
 */
function stripCCommentsAndStrings(src) {
  if (!src.includes("/*") && !src.includes("//") && !src.includes("\"") && !src.includes("'")) {
    return src
  }
  const chunks = []
  let segStart = 0
  let i = 0
  const n = src.length
  while (i < n) {
    // Jump directly to the next `/`, `"`, or `'`
    let nextSlash = src.indexOf("/", i)
    let nextDQ = src.indexOf("\"", i)
    let nextSQ = src.indexOf("'", i)
    let min = n
    if (nextSlash >= 0 && nextSlash < min) min = nextSlash
    if (nextDQ >= 0 && nextDQ < min) min = nextDQ
    if (nextSQ >= 0 && nextSQ < min) min = nextSQ
    if (min >= n) break
    i = min
    const c = src[i]
    if (c === "/") {
      const next = src[i + 1]
      if (next === "/") {
        if (i > segStart) chunks.push(src.slice(segStart, i))
        const nl = src.indexOf("\n", i + 2)
        i = nl >= 0 ? nl : n
        segStart = i
        continue
      }
      if (next === "*") {
        if (i > segStart) chunks.push(src.slice(segStart, i))
        chunks.push(" ")
        const end = src.indexOf("*/", i + 2)
        i = end >= 0 ? end + 2 : n
        segStart = i
        continue
      }
      i++
    } else {
      if (i > segStart) chunks.push(src.slice(segStart, i))
      chunks.push(" ")
      const q = c
      i++
      while (i < n) {
        const qIdx = src.indexOf(q, i)
        if (qIdx < 0) {
          i = n
          break
        }
        // Count preceding backslashes
        let bs = 0
        for (let k = qIdx - 1; k >= i && src[k] === "\\"; k--) bs++
        if (bs % 2 === 0) {
          i = qIdx + 1
          break
        }
        i = qIdx + 1
      }
      segStart = i
    }
  }
  if (segStart < n) chunks.push(src.slice(segStart))
  return chunks.join("")
}

const FINALIZER_FORBIDDEN_RE =
  /\b(GIL_RELEASE|GIL_LEAF|GIL_HOLD|gil_release|gil_leaf_release|gil_source_release|gil_enter|gil_exit|moonbit_decref|moonbit_incref)\b/

const C_KEYWORDS = new Set([
  "if",
  "while",
  "for",
  "switch",
  "else",
  "return",
  "sizeof",
  "typeof",
  "_Static_assert",
  "__attribute__",
  "__builtin_expect",
  "do",
])

function stripCCommentsAndStringsPreserveLines(src) {
  if (!src.includes("/*") && !src.includes("//") && !src.includes("\"") && !src.includes("'")) {
    return src
  }
  const chunks = []
  let segStart = 0
  let i = 0
  const n = src.length
  const blankKeepNewlines = (s) => s.replace(/[^\n]/g, " ")
  while (i < n) {
    let nextSlash = src.indexOf("/", i)
    let nextDQ = src.indexOf("\"", i)
    let nextSQ = src.indexOf("'", i)
    let min = n
    if (nextSlash >= 0 && nextSlash < min) min = nextSlash
    if (nextDQ >= 0 && nextDQ < min) min = nextDQ
    if (nextSQ >= 0 && nextSQ < min) min = nextSQ
    if (min >= n) break
    i = min
    const c = src[i]
    if (c === "/") {
      const next = src[i + 1]
      if (next === "/") {
        if (i > segStart) chunks.push(src.slice(segStart, i))
        const nl = src.indexOf("\n", i + 2)
        i = nl >= 0 ? nl : n
        segStart = i
        continue
      }
      if (next === "*") {
        if (i > segStart) chunks.push(src.slice(segStart, i))
        const end = src.indexOf("*/", i + 2)
        const closeIdx = end >= 0 ? end + 2 : n
        chunks.push(blankKeepNewlines(src.slice(i, closeIdx)))
        i = closeIdx
        segStart = i
        continue
      }
      i++
    } else {
      if (i > segStart) chunks.push(src.slice(segStart, i))
      const q = c
      const litStart = i
      i++
      while (i < n) {
        const qIdx = src.indexOf(q, i)
        if (qIdx < 0) {
          i = n
          break
        }
        let bs = 0
        for (let k = qIdx - 1; k >= i && src[k] === "\\"; k--) bs++
        if (bs % 2 === 0) {
          i = qIdx + 1
          break
        }
        i = qIdx + 1
      }
      chunks.push(blankKeepNewlines(src.slice(litStart, i)))
      segStart = i
    }
  }
  if (segStart < n) chunks.push(src.slice(segStart))
  return chunks.join("")
}

function lineNumberAt(src, offset) {
  let line = 1
  for (let i = 0; i < offset && i < src.length; i++) {
    if (src.charCodeAt(i) === 10) line++
  }
  return line
}

/**
 * Build the set of C functions that allocate/return `moonbit_make_external_object` (directly or via static helpers),
 * detect C functions that call `moonbit_decref` on parameters, and build the forward call graph for finalizer checks.
 */
function analyzeCFiles(cFiles, repoRoot) {
  const funcBodies = new Map()
  const directMakers = new Set()
  const reverseCalls = new Map() // callee -> Set<caller>
  const forwardCalls = new Map() // caller -> Set<callee>
  const finalizers = new Map() // finName -> { file, line, maker }

  const sigRe = /^[A-Za-z_][A-Za-z0-9_* \t]*?\b([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(([^;{}]*)\)[ \t]*\{/gm
  const makeExtRe = /\bmoonbit_make_external_object\s*\(\s*(?:&\s*)?([A-Za-z_][A-Za-z0-9_]*)\s*,/g

  for (const cf of cFiles) {
    const raw = readFileSync(cf, "utf8")
    const relC = repoRoot ? toPosix(relative(repoRoot, cf)) : cf
    const isGeneratedC = relC.endsWith(".generated.c")
    const clean = isGeneratedC
      ? stripCCommentsAndStrings(raw)
      : stripCCommentsAndStringsPreserveLines(raw)
    sigRe.lastIndex = 0
    let m
    while ((m = sigRe.exec(clean))) {
      const fnName = m[1]
      if (C_KEYWORDS.has(fnName)) continue
      const header = m[0]
      if (header.includes("=")) continue
      let i = m.index + m[0].length
      let depth = 1
      while (i < clean.length && depth > 0) {
        const ch = clean[i]
        if (ch === "{") depth++
        else if (ch === "}") depth--
        i++
      }
      if (depth !== 0) continue
      const body = clean.slice(m.index + m[0].length, i - 1)
      const fnLine = isGeneratedC ? 1 : lineNumberAt(clean, m.index)
      const rawParams = m[2].trim()
      const cParamNames = []
      if (!isGeneratedC && rawParams && rawParams !== "void") {
        for (const pPart of splitTopLevel(rawParams, ",")) {
          const pClean = pPart.replace(/\[[^\]]*\]/g, "").trim()
          const idMatch = /([A-Za-z_][A-Za-z0-9_]*)\s*$/.exec(pClean)
          if (idMatch) cParamNames.push(idMatch[1])
        }
      }
      const unguardedDecrefParams = new Set()
      const referencedParams = new Set()
      if (!isGeneratedC) {
        for (const pName of cParamNames) {
          const escaped = pName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
          if (new RegExp(`\\b${escaped}\\b`).test(body)) {
            referencedParams.add(pName)
          }
          if (
            new RegExp(`\\bmoonbit_decref\\s*\\(\\s*${escaped}\\s*\\)`).test(body) &&
            !new RegExp(`\\bmoonbit_incref\\s*\\(\\s*${escaped}\\s*\\)`).test(body)
          ) {
            unguardedDecrefParams.add(pName)
          }
        }
      }
      const finMatch = isGeneratedC ? null : FINALIZER_FORBIDDEN_RE.exec(body)
      funcBodies.set(fnName, {
        body,
        file: relC,
        line: fnLine,
        isGeneratedC,
        hasDecref: body.includes("moonbit_decref"),
        cParamNames,
        unguardedDecrefParams,
        referencedParams,
        directForbiddenMatch: finMatch ? finMatch[1] : null,
      })
      if (!isGeneratedC && body.includes("moonbit_make_external_object")) {
        directMakers.add(fnName)
        makeExtRe.lastIndex = 0
        let fm
        while ((fm = makeExtRe.exec(body))) {
          const finName = fm[1]
          if (finName !== "NULL" && !finalizers.has(finName)) {
            finalizers.set(finName, { file: relC, line: fnLine, maker: fnName })
          }
        }
      }
    }
  }

  // Build reverse call graph for makers and forward call graph for finalizer BFS.
  const callRe = /\b([A-Za-z_][A-Za-z0-9_]*)\s*\(/g
  const retCallRe = /\breturn[ \t]+(?:\([^)]*\)[ \t]*)?([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(/g
  const assignCallRe = /=[ \t]*(?:\([^)]*\)[ \t]*)?([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(/g
  for (const [caller, info] of funcBodies.entries()) {
    const body = info.body
    const addEdge = (callee) => {
      if (!funcBodies.has(callee) || callee === caller) return
      let set = reverseCalls.get(callee)
      if (!set) {
        set = new Set()
        reverseCalls.set(callee, set)
      }
      set.add(caller)
    }
    retCallRe.lastIndex = 0
    let cm
    while ((cm = retCallRe.exec(body))) addEdge(cm[1])
    if (body.includes("return")) {
      assignCallRe.lastIndex = 0
      while ((cm = assignCallRe.exec(body))) addEdge(cm[1])
    }

    if (!info.isGeneratedC) {
      const fwd = new Set()
      callRe.lastIndex = 0
      while ((cm = callRe.exec(body))) {
        const callee = cm[1]
        if (callee !== caller && funcBodies.has(callee)) {
          fwd.add(callee)
        }
      }
      forwardCalls.set(caller, fwd)
    }
  }

  // BFS backward from direct `moonbit_make_external_object` allocators.
  const makers = new Set(directMakers)
  const queue = [...directMakers]
  while (queue.length > 0) {
    const callee = queue.pop()
    const callers = reverseCalls.get(callee)
    if (!callers) continue
    for (const caller of callers) {
      if (!makers.has(caller)) {
        makers.add(caller)
        queue.push(caller)
      }
    }
  }

  // Rule 7: BFS forward from every `moonbit_make_external_object` finalizer.
  const finalizerViolations = []
  for (const [finName, reg] of finalizers.entries()) {
    const startInfo = funcBodies.get(finName)
    if (!startInfo) continue
    const visited = new Set([finName])
    const bfs = [{ fn: finName, path: [finName] }]
    let found = null
    while (bfs.length > 0 && !found) {
      const cur = bfs.shift()
      const info = funcBodies.get(cur.fn)
      if (!info) continue
      if (info.directForbiddenMatch) {
        found = { path: cur.path, sym: info.directForbiddenMatch }
        break
      }
      const callees = forwardCalls.get(cur.fn)
      if (!callees) continue
      for (const next of callees) {
        if (!visited.has(next)) {
          visited.add(next)
          bfs.push({ fn: next, path: [...cur.path, next] })
        }
      }
    }
    if (found) {
      finalizerViolations.push({
        file: startInfo.file,
        line: startInfo.line,
        fn: finName,
        slot: "finalizer",
        type: found.sym,
        code: "finalizer_gil_or_mbt_reentry",
        reason: `GC finalizer \`${finName}\` (registered in \`${reg.maker}\`) reaches forbidden GIL/RC operation \`${found.sym}\` via \`${found.path.join(" -> ")}\`.`,
      })
    }
  }

  return { makers, funcBodies, finalizerViolations }
}

/**
 * Strip MoonBit `//` comments, `#|` / `$|` multiline lines, and `"..."` string literals
 * while preserving line numbers (1-to-1 line count) and keeping `extern "C"` visible.
 * Uses fast index scanning / slicing with zero per-char array allocations.
 */
function maskMbtCommentsAndStrings(src) {
  if (!src.includes("//") && !src.includes("\"") && !src.includes("#|") && !src.includes("$|")) {
    return src
  }
  const lines = src.split("\n")
  for (let li = 0; li < lines.length; li++) {
    const line = lines[li]
    if (!line) continue
    if (line.indexOf("//") < 0 && line.indexOf("\"") < 0 && line.indexOf("#|") < 0 && line.indexOf("$|") < 0) {
      continue
    }
    const trimmed = line.trimStart()
    if (trimmed.startsWith("#|") || trimmed.startsWith("$|")) {
      lines[li] = " ".repeat(line.length)
      continue
    }
    let out = ""
    let segStart = 0
    let inStr = false
    let esc = false
    const n = line.length
    for (let i = 0; i < n; i++) {
      const ch = line[i]
      if (inStr) {
        if (esc) {
          esc = false
        } else if (ch === "\\") {
          esc = true
        } else if (ch === "\"") {
          out += " ".repeat(i - segStart) + "\""
          segStart = i + 1
          inStr = false
        }
      } else {
        if (ch === "/" && i + 1 < n && line[i + 1] === "/") {
          out += line.slice(segStart, i) + " ".repeat(n - i)
          segStart = n
          break
        }
        if (ch === "\"") {
          if (
            i + 2 < n &&
            line[i + 1] === "C" &&
            line[i + 2] === "\"" &&
            /(?:^|\s)extern\s+$/.test(line.slice(0, i))
          ) {
            i += 2
            continue
          }
          out += line.slice(segStart, i + 1)
          segStart = i + 1
          inStr = true
        }
      }
    }
    if (segStart < n) {
      out += inStr ? " ".repeat(n - segStart) : line.slice(segStart)
    }
    lines[li] = out
  }
  return lines.join("\n")
}

/**
 * Collect type declarations across all `.mbt` files in the repo.
 */
function collectMbtTypeMetadata(mbtFiles, repoRoot) {
  const externalTypes = new Set()
  const rcHandleTypes = new Set()
  const suberrorTypes = new Set()
  const payloadEnumTypes = new Set()
  const tupleStructWrappers = []
  const fileCache = new Map()

  const typeDeclRe = /^[ \t]*(?:(?:priv|pub(?:\([^)]*\))?)[ \t]+)?(type|suberror|enum|struct)[ \t]+([A-Z][A-Za-z0-9_]*)/gm

  for (const f of mbtFiles) {
    const raw = readFileSync(f, "utf8")
    const rel = toPosix(relative(repoRoot, f))
    const pkgDir = rel.includes("/") ? rel.slice(0, rel.lastIndexOf("/")) : ""
    const pkgShort = pkgDir.includes("/") ? pkgDir.slice(pkgDir.lastIndexOf("/") + 1) : pkgDir
    const isGen = rel.endsWith(".generated.mbt")
    const hasExtern = raw.includes("extern")
    const hasKeepAlive = raw.includes("keep_alive")
    const hasTypeDecl =
      raw.includes("type ") || raw.includes("suberror ") || raw.includes("enum ") || raw.includes("struct ")

    if (hasTypeDecl) {
      const typeSrc = !isGen && (hasExtern || hasKeepAlive) ? maskMbtCommentsAndStrings(raw) : raw
      if (hasExtern || hasKeepAlive) {
        fileCache.set(f, { raw, masked: typeSrc, rel, pkgShort })
      }

      const addType = (set, name) => {
        set.add(name)
        if (pkgShort) set.add(`@${pkgShort}.${name}`)
      }
      const fileExtTypes = new Set()
      typeDeclRe.lastIndex = 0
      let m
      while ((m = typeDeclRe.exec(typeSrc))) {
        const lineStart = m.index
        const kind = m[1]
        const name = m[2]
        const lineEnd = typeSrc.indexOf("\n", m.index)
        const restOfLine = typeSrc.slice(m.index + m[0].length, lineEnd >= 0 ? lineEnd : typeSrc.length).trim()
        if (kind === "type") {
          if (restOfLine && !restOfLine.startsWith("[")) continue
          if (restOfLine.includes("=")) continue
          // Walk back past blank/comment/attribute lines to check for `#external`
          let isExt = false
          let pEnd = lineStart - 1
          while (pEnd >= 0) {
            const pStart = pEnd > 0 ? typeSrc.lastIndexOf("\n", pEnd - 1) + 1 : 0
            const pLine = typeSrc.slice(pStart, pEnd).trim()
            if (!pLine) {
              if (pStart === 0) break
              pEnd = pStart - 1
              continue
            }
            if (pLine.startsWith("#external")) {
              isExt = true
              break
            }
            if (!pLine.startsWith("#") && !pLine.startsWith("//")) break
            if (pStart === 0) break
            pEnd = pStart - 1
          }
          if (isExt) {
            fileExtTypes.add(name)
            addType(externalTypes, name)
          } else if (!fileExtTypes.has(name)) {
            addType(rcHandleTypes, name)
          }
        } else if (kind === "struct") {
          // Check preceding attributes for `#valtype`
          let isValtype = false
          let pEnd = lineStart - 1
          while (pEnd >= 0) {
            const pStart = pEnd > 0 ? typeSrc.lastIndexOf("\n", pEnd - 1) + 1 : 0
            const pLine = typeSrc.slice(pStart, pEnd).trim()
            if (!pLine) {
              if (pStart === 0) break
              pEnd = pStart - 1
              continue
            }
            if (pLine.startsWith("#valtype")) {
              isValtype = true
              break
            }
            if (!pLine.startsWith("#") && !pLine.startsWith("//")) break
            if (pStart === 0) break
            pEnd = pStart - 1
          }
          if (isValtype) continue
          const afterGeneric = restOfLine.startsWith("[")
            ? restOfLine.replace(/^\[[^\]]*\]\s*/, "")
            : restOfLine
          const tupleMatch = /^\(([^)]+)\)/.exec(afterGeneric)
          if (tupleMatch) {
            // Single-field tuple struct unboxes globally to its inner type (multi-field is heap-allocated).
            const tupleFields = splitTopLevel(tupleMatch[1], ",").map((s) => s.trim()).filter(Boolean)
            if (tupleFields.length === 1) {
              tupleStructWrappers.push({ name, pkgShort, inner: tupleFields[0] })
            } else if (tupleFields.length > 1) {
              addType(rcHandleTypes, name)
            }
          } else {
            const braceIdx = typeSrc.indexOf("{", m.index + m[0].length)
            if (braceIdx >= 0 && (lineEnd < 0 || braceIdx <= lineEnd)) {
              let i = braceIdx + 1
              let depth = 1
              while (i < typeSrc.length && depth > 0) {
                if (typeSrc[i] === "{") depth++
                else if (typeSrc[i] === "}") depth--
                i++
              }
              const body = typeSrc.slice(braceIdx + 1, i - 1).trim()
              // Empty struct `{}` unboxes to Unit; non-empty named struct is heap-allocated RC object.
              if (body.length > 0) {
                addType(rcHandleTypes, name)
              }
            }
          }
        } else if (kind === "suberror") {
          addType(suberrorTypes, name)
        } else if (kind === "enum") {
          const braceIdx = typeSrc.indexOf("{", m.index + m[0].length)
          if (braceIdx >= 0 && (lineEnd < 0 || braceIdx <= lineEnd)) {
            let i = braceIdx + 1
            let depth = 1
            while (i < typeSrc.length && depth > 0) {
              if (typeSrc[i] === "{") depth++
              else if (typeSrc[i] === "}") depth--
              i++
            }
            const body = typeSrc.slice(braceIdx + 1, i - 1)
            if (/[A-Z][A-Za-z0-9_]*\s*\(/.test(body)) {
              addType(payloadEnumTypes, name)
            }
          }
        }
      }
    } else if (hasExtern || hasKeepAlive) {
      const masked = isGen ? raw : maskMbtCommentsAndStrings(raw)
      fileCache.set(f, { raw, masked, rel, pkgShort })
    }
  }

  for (const t of externalTypes) rcHandleTypes.delete(t)

  // Propagate GC-managed status to single-field tuple structs wrapping GC-managed types.
  let changed = true
  while (changed) {
    changed = false
    for (const w of tupleStructWrappers) {
      const qName = w.pkgShort ? `@${w.pkgShort}.${w.name}` : w.name
      if (rcHandleTypes.has(w.name)) continue
      const innerNorm = normalizeType(w.inner)
      const { qualified: iq, head: ih } = parseTypeHead(innerNorm)
      const innerIsGc =
        GC_MANAGED_HEADS.has(ih) ||
        rcHandleTypes.has(innerNorm) ||
        rcHandleTypes.has(iq) ||
        rcHandleTypes.has(ih)
      if (innerIsGc) {
        rcHandleTypes.add(w.name)
        if (w.pkgShort) rcHandleTypes.add(qName)
        changed = true
      }
    }
  }

  // Identify explicit nullable stand-in `#external` types (`Nullable*`) that are immediately
  // unwrapped via `adopt_*` / `assume_*` into an owned RC handle type.
  const nullableStandinTypes = new Set()
  for (const t of externalTypes) {
    const shortName = t.includes(".") ? t.slice(t.indexOf(".") + 1) : t
    if (shortName.startsWith("Nullable")) {
      nullableStandinTypes.add(t)
    }
  }

  return {
    externalTypes,
    rcHandleTypes,
    suberrorTypes,
    payloadEnumTypes,
    nullableStandinTypes,
    fileCache,
  }
}

/**
 * Extract `#borrow(...)` and `#owned(...)` parameter sets immediately preceding `declStart` in `masked`.
 */
function parsePrecedingBorrowAttrs(raw, masked, declStart) {
  const borrowed = new Set()
  const owned = new Set()
  let hasCfgWindows = false
  let lineEnd = masked.lastIndexOf("\n", declStart - 1)
  while (lineEnd >= 0) {
    const lineStart = lineEnd > 0 ? masked.lastIndexOf("\n", lineEnd - 1) + 1 : 0
    const line = masked.slice(lineStart, lineEnd).trim()
    if (!line) {
      if (lineStart === 0) break
      lineEnd = lineStart - 1
      continue
    }
    if (!line.startsWith("#")) break
    if (line.startsWith("#cfg")) {
      const rawLine = raw.slice(lineStart, lineEnd)
      if (rawLine.includes("windows")) hasCfgWindows = true
    }
    const bm = /^#borrow\(([^)]*)\)/.exec(line)
    if (bm) {
      for (const name of bm[1].split(",")) {
        const s = name.trim()
        if (s) borrowed.add(s)
      }
    }
    const om = /^#owned\(([^)]*)\)/.exec(line)
    if (om) {
      for (const name of om[1].split(",")) {
        const s = name.trim()
        if (s) owned.add(s)
      }
    }
    if (lineStart === 0) break
    lineEnd = lineStart - 1
  }
  return { borrowed, owned, hasCfgWindows }
}

/**
 * Parse all `extern "C" fn ...(...) [-> ...] = "..."` declarations in `masked` (preserving real C symbol from `raw`).
 */
function parseCExternDecls(raw, masked) {
  const decls = []
  const re =
    /^[ \t]*(?:(priv|pub(?:\([^)]*\))?)[ \t]+)?extern[ \t]+"C"[ \t]+fn(?:\s*(\[[^\]]*\]))?\s+([A-Za-z0-9_:]+)(?:\s*(\[[^\]]*\]))?\s*\(/gm
  let lastIdx = 0
  let lastLine = 1
  let m
  while ((m = re.exec(masked))) {
    const declStart = m.index
    let nlPos = lastIdx
    while ((nlPos = masked.indexOf("\n", nlPos)) >= 0 && nlPos < declStart) {
      lastLine++
      nlPos++
    }
    lastIdx = declStart
    const line = lastLine

    const isPub = Boolean(m[1] && m[1].startsWith("pub"))
    const tparams = (m[2] || m[4] || "").trim()
    const fnName = m[3]

    let i = m.index + m[0].length
    let depth = 1
    const paramsStart = i
    while (i < masked.length && depth > 0) {
      const ch = masked[i]
      if (ch === "(") depth++
      else if (ch === ")") depth--
      i++
    }
    if (depth !== 0) continue
    const paramsRaw = masked.slice(paramsStart, i - 1)

    // Find `=` at bracket/paren depth 0 on the signature header
    let eqIdx = -1
    let d = 0
    for (let j = i; j < masked.length; j++) {
      const ch = masked[j]
      if (ch === "(" || ch === "[" || ch === "{") d++
      else if (ch === ")" || ch === "]" || ch === "}") d--
      else if (d === 0 && ch === "=") {
        eqIdx = j
        break
      } else if (d === 0 && ch === "\n") {
        // Peek ahead past whitespace to see if `->` or `=` continues
        const rest = masked.slice(j + 1).trimStart()
        if (!rest.startsWith("->") && !rest.startsWith("=")) break
      }
    }
    if (eqIdx < 0) continue

    const retClause = masked.slice(i, eqIdx).trim()
    const retType = retClause.startsWith("->") ? retClause.slice(2).replace(/\s+/g, " ").trim() : ""

    // Read C symbol name from `raw` after `=`
    const afterEqRaw = raw.slice(eqIdx + 1)
    const symMatch = /^\s*"([^"]+)"/.exec(afterEqRaw)
    const cSym = symMatch ? symMatch[1] : ""

    const params = []
    for (const part of splitTopLevel(paramsRaw, ",")) {
      const trimmed = part.trim()
      if (!trimmed) continue
      const colonIdx = trimmed.indexOf(":")
      if (colonIdx < 0) continue
      const name = trimmed.slice(0, colonIdx).trim().replace(/[~?]$/, "")
      const type = trimmed.slice(colonIdx + 1).replace(/\s+/g, " ").trim()
      params.push({ name, type })
    }

    const { borrowed, owned, hasCfgWindows } = parsePrecedingBorrowAttrs(raw, masked, declStart)
    decls.push({ fnName, tparams, isPub, line, params, retType, cSym, borrowed, owned, hasCfgWindows })
  }
  return decls
}

function classifyCType(typeStr, meta, { inFuncRef = false } = {}) {
  const t = normalizeType(typeStr)
  if (!t) return null

  const { qualified, head, typeArgs } = parseTypeHead(t)
  if (head === "FuncRef" && typeArgs.length === 1) {
    const fnInfo = parseFunctionType(typeArgs[0])
    if (fnInfo.isFn) {
      // MoonBit trampoline pattern `FuncRef[((MoonBitClosure) -> ..., c_arg1, ...) -> c_ret]`:
      // param 0 when it is a function type is an opaque MoonBit closure pointer passed back to MoonBit.
      const startIdx = fnInfo.params.length > 0 && parseFunctionType(fnInfo.params[0]).isFn ? 1 : 0
      for (let idx = startIdx; idx < fnInfo.params.length; idx++) {
        const res = classifyCType(fnInfo.params[idx], meta, { inFuncRef: true })
        if (res) return res
      }
      return classifyCType(fnInfo.ret, meta, { inFuncRef: true })
    }
    return null
  }

  // Opaque MoonBit closure parameter `(A) -> B` passed alongside a `FuncRef` trampoline
  if (!inFuncRef && parseFunctionType(t).isFn) {
    return null
  }

  if (isTupleType(t)) {
    return {
      code: "forbidden_tuple_in_extern_c",
      reason: `Tuple \`${t}\` is a MoonBit-internal aggregate and MUST NOT appear in \`extern "C"\`.`,
    }
  }

  const opt = unwrapOptionType(t)
  if (opt.isOptional) {
    return {
      code: "forbidden_option_in_extern_c",
      reason: `\`${t}\` is an Option type (tagged/sentinel in Perceus) and MUST NOT cross \`extern "C"\`; use \`Nullable*\` or explicit status.`,
    }
  }

  if (FORBIDDEN_CONTAINERS.has(head)) {
    return {
      code: "forbidden_container_in_extern_c",
      reason: `\`${t}\` is a MoonBit-internal container/ADT and MUST NOT cross \`extern "C"\`; use \`FixedArray\`, \`Bytes\`, or scalar handles.`,
    }
  }

  if (head === "FixedArray" && typeArgs.length === 1) {
    return classifyCType(typeArgs[0], meta, { inFuncRef })
  }

  if (meta.suberrorTypes.has(t) || meta.suberrorTypes.has(qualified) || meta.suberrorTypes.has(head)) {
    return {
      code: "forbidden_suberror_in_extern_c",
      reason: `\`suberror\` type \`${t}\` MUST NOT cross \`extern "C"\`.`,
    }
  }

  if (meta.payloadEnumTypes.has(t) || meta.payloadEnumTypes.has(qualified) || meta.payloadEnumTypes.has(head)) {
    return {
      code: "forbidden_payload_enum_in_extern_c",
      reason: `Payload \`enum\` \`${t}\` is a tagged heap ADT and MUST NOT cross \`extern "C"\`.`,
    }
  }

  return null
}

function isGcManagedParamType(typeStr, meta) {
  const t = normalizeType(typeStr)
  if (!t) return false
  if (parseFunctionType(t).isFn) return true
  const { qualified, head } = parseTypeHead(t)
  if (GC_MANAGED_HEADS.has(head)) return true
  if (meta.externalTypes.has(t) || meta.externalTypes.has(qualified) || meta.externalTypes.has(head)) {
    return false
  }
  return meta.rcHandleTypes.has(t) || meta.rcHandleTypes.has(qualified) || meta.rcHandleTypes.has(head)
}

function hasMoonPkgStub(repoRoot, pkgDir, cache) {
  if (cache.has(pkgDir)) return cache.get(pkgDir)
  let ok = false
  try {
    const raw = readFileSync(join(repoRoot, pkgDir, "moon.pkg"), "utf8")
    ok = raw.includes("native-stub") || raw.includes("cc-flags") || raw.includes("cc-link-flags")
  } catch (_) {}
  cache.set(pkgDir, ok)
  return ok
}

function classifyPlacement(rel, decl, { cDirs, funcBodies, repoRoot, moonPkgStubCache }) {
  if (
    /^(?:[A-Za-z0-9_]*Runtime|[A-Za-z0-9_]*Tools|[A-Za-z0-9_]*HostGen|[A-Za-z0-9_]*Harness)\//.test(rel) ||
    rel.endsWith(".generated.mbt") ||
    rel.endsWith("_wbtest.mbt")
  ) {
    return null
  }
  if (rel.startsWith("examples/")) {
    return {
      code: "extern_c_in_examples",
      reason: `\`extern "C"\` in example \`${rel}\`; examples must use typed package APIs without raw \`extern "C"\`.`,
    }
  }
  // Allow valid Windows Sys DLL imports (`#cfg(platform="windows")`).
  if (decl.hasCfgWindows) {
    return null
  }
  const pkgDir = rel.includes("/") ? rel.slice(0, rel.lastIndexOf("/")) : ""
  // Allow valid co-located C-stub packages (package has `.c`/`.m`/`.mm` stub + `moon.pkg` stub config).
  if (pkgDir && cDirs.has(pkgDir) && hasMoonPkgStub(repoRoot, pkgDir, moonPkgStubCache)) {
    return null
  }
  // Allow hand-written wrappers binding directly to a C symbol defined in the repo's `*Runtime/` C sources.
  if (decl.cSym && funcBodies.has(decl.cSym)) {
    return null
  }
  if (rel.endsWith("/typed.mbt") || rel === "typed.mbt") {
    return {
      code: "extern_c_in_typed_mbt",
      reason: `Unbacked \`extern "C"\` in overlay \`${rel}\` (no co-located C stub, repo C symbol, or \`#cfg(platform="windows")\`).`,
    }
  }
  return {
    code: "extern_c_in_handwritten_pkg",
    reason: `Unbacked \`extern "C"\` in hand-written package file \`${rel}\` outside \`*Runtime/\`, \`*Tools/\`, and \`generated/\`.`,
  }
}

/**
 * Rule 5: Scan non-test MoonBit functions for early-`raise` `keep_alive` UAF hazards:
 * a `check_*` or `raise` statement occurring BEFORE a non-`defer` `keep_alive*(...)` call
 * in the same function body without an intervening `try`/`catch`.
 */
function scanKeepAliveHazards(masked, rel) {
  if (!masked.includes("keep_alive")) return []
  const hazards = []
  const fnRe = /(?:^|\n)[ \t]*(?:(?:priv|pub(?:\([^)]*\))?)[ \t]+)?(?:async[ \t]+)?fn(?:\[[^\]]*\])?[ \t]+([A-Za-z0-9_:]+)\s*\(/g
  let lastIdx = 0
  let lastLine = 1
  let m
  while ((m = fnRe.exec(masked))) {
    const fnStart = m.index + (m[0].startsWith("\n") ? 1 : 0)
    const fnName = m[1]
    // Find opening `{` of function body (skipping param/return types)
    let i = m.index + m[0].length
    let pDepth = 1
    while (i < masked.length && pDepth > 0) {
      if (masked[i] === "(") pDepth++
      else if (masked[i] === ")") pDepth--
      i++
    }
    let bodyStart = -1
    let bDepth = 0
    for (; i < masked.length; i++) {
      const ch = masked[i]
      if (ch === "(" || ch === "[") bDepth++
      else if (ch === ")" || ch === "]") bDepth--
      else if (bDepth === 0 && ch === "{") {
        bodyStart = i + 1
        break
      } else if (bDepth === 0 && ch === "=") {
        break
      }
    }
    if (bodyStart < 0) continue
    let depth = 1
    let bodyEnd = bodyStart
    while (bodyEnd < masked.length && depth > 0) {
      if (masked[bodyEnd] === "{") depth++
      else if (masked[bodyEnd] === "}") depth--
      bodyEnd++
    }
    if (depth !== 0) continue
    const body = masked.slice(bodyStart, bodyEnd - 1)
    if (!body.includes("keep_alive")) continue

    for (let k = lastIdx; k < bodyStart; k++) {
      if (masked.charCodeAt(k) === 10) lastLine++
    }
    lastIdx = bodyStart
    const bodyStartLine = lastLine

    // Walk lines in `body` tracking brace depth relative to function top-level;
    // detect top-level `check_status(...)` / `check_*(...)` / `raise ` before non-`defer` `keep_alive*(...)`
    // where the kept-alive variable is not otherwise consumed between the check and `keep_alive`.
    const lines = body.split("\n")
    let relDepth = 0
    let pendingRaiseLine = -1
    let pendingRaiseIdx = -1
    let sawDeferKeepAlive = false
    for (let li = 0; li < lines.length; li++) {
      const line = lines[li]
      const trimmed = line.trim()
      if (trimmed.includes("defer") && trimmed.includes("keep_alive")) {
        sawDeferKeepAlive = true
      }
      if (relDepth === 0 && !trimmed.startsWith("defer")) {
        if (/\b(?:check_status|check_[a-z0-9_]+)\s*\(/.test(trimmed) || /\braise\b/.test(trimmed)) {
          if (pendingRaiseLine < 0) {
            pendingRaiseLine = bodyStartLine + li
            pendingRaiseIdx = li
          }
        }
        const km = /\b[a-z0-9_]*keep_alive[a-z0-9_]*\s*\(([^)]+)\)/.exec(trimmed)
        if (km && pendingRaiseLine >= 0 && !sawDeferKeepAlive) {
          const keepArg = km[1].trim()
          const rootIdent = keepArg.split(".")[0].trim()
          const between = lines.slice(pendingRaiseIdx + 1, li).join("\n")
          const usedBetween =
            rootIdent &&
            new RegExp(`\\b${rootIdent.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`).test(between)
          if (!usedBetween) {
            hazards.push({
              file: rel,
              line: bodyStartLine + li,
              fn: fnName,
              slot: "body",
              type: `raise/check at L${pendingRaiseLine} before keep_alive`,
              code: "early_raise_keep_alive_uaf",
              reason: `Fallible check/raise at line ${pendingRaiseLine} runs before non-defer \`keep_alive(${keepArg})\` at line ${bodyStartLine + li} in \`${fnName}\` (early-raise Perceus UAF hazard; use \`defer\` or call \`keep_alive\` before \`check_*\`).`,
            })
            pendingRaiseLine = -1
          }
        }
      }
      for (let ci = 0; ci < line.length; ci++) {
        if (line[ci] === "{") relDepth++
        else if (line[ci] === "}") relDepth--
      }
    }
  }
  return hazards
}

function cBodyValidatesArrayParam(fnName, cParam, funcBodies, depth = 0) {
  const info = funcBodies.get(fnName)
  if (!info || !cParam) return true
  if (!info.referencedParams.has(cParam)) return true
  const escaped = cParam.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
  const directLenRe = new RegExp(
    `\\b(?:Moonbit_array_length|hw_reader)\\s*\\(\\s*(?:\\([^)]*\\)\\s*)?${escaped}\\b`,
  )
  if (directLenRe.test(info.body)) return true
  const derefOrPassRe = new RegExp(
    `(?:\\b${escaped}\\s*\\[|\\*\\s*(?:\\([^)]*\\)\\s*)?${escaped}\\b|\\b${escaped}\\s*\\+|\\b[A-Za-z_][A-Za-z0-9_]*\\s*\\([^;{}]*\\b${escaped}\\b|=\\s*(?:\\([^)]*\\)\\s*)*${escaped}\\b)`,
  )
  if (!derefOrPassRe.test(info.body)) return true
  if (depth >= 2) return false
  const callWithArgRe = /\b([A-Za-z_][A-Za-z0-9_]*)\s*\(([^;{}]*)\)/g
  let m
  while ((m = callWithArgRe.exec(info.body))) {
    const callee = m[1]
    if (callee === fnName || C_KEYWORDS.has(callee)) continue
    const calleeInfo = funcBodies.get(callee)
    if (!calleeInfo) continue
    const args = splitTopLevel(m[2], ",")
    for (let ai = 0; ai < args.length && ai < calleeInfo.cParamNames.length; ai++) {
      if (new RegExp(`\\b${escaped}\\b`).test(args[ai])) {
        if (cBodyValidatesArrayParam(callee, calleeInfo.cParamNames[ai], funcBodies, depth + 1)) {
          return true
        }
      }
    }
  }
  return false
}

const LENGTH_PARAM_TYPES = new Set(["Int", "Int32", "UInt", "UInt32", "Int64", "UInt64"])

function scanRepo(repoRoot) {
  const { mbtFiles, cFiles } = collectRepoFiles(repoRoot)
  const cDirs = new Set()
  for (const cf of cFiles) {
    const relC = toPosix(relative(repoRoot, cf))
    const dir = relC.includes("/") ? relC.slice(0, relC.lastIndexOf("/")) : ""
    if (dir) cDirs.add(dir)
  }
  const moonPkgStubCache = new Map()
  const { makers, funcBodies, finalizerViolations } = analyzeCFiles(cFiles, repoRoot)
  const meta = collectMbtTypeMetadata(mbtFiles, repoRoot)

  const typeClassCache = new Map()
  const gcParamCache = new Map()
  const classifyMemo = (t) => {
    let v = typeClassCache.get(t)
    if (v === undefined) {
      v = classifyCType(t, meta)
      typeClassCache.set(t, v)
    }
    return v
  }
  const isGcMemo = (t) => {
    let v = gcParamCache.get(t)
    if (v === undefined) {
      v = isGcManagedParamType(t, meta)
      gcParamCache.set(t, v)
    }
    return v
  }

  let totalExterns = 0
  const violations = [...finalizerViolations]

  for (const f of mbtFiles) {
    const entry = meta.fileCache.get(f)
    if (!entry) continue
    const { raw, masked, rel } = entry
    const decls = masked.includes("extern") ? parseCExternDecls(raw, masked) : []

    for (const decl of decls) {
      totalExterns++

      const placement = classifyPlacement(rel, decl, { cDirs, funcBodies, repoRoot, moonPkgStubCache })
      if (placement) {
        violations.push({
          file: rel,
          line: decl.line,
          fn: decl.fnName,
          slot: "placement",
          type: rel,
          code: placement.code,
          reason: placement.reason,
        })
      }

      if (decl.tparams) {
        violations.push({
          file: rel,
          line: decl.line,
          fn: decl.fnName,
          slot: "type_params",
          type: decl.tparams,
          code: "generic_extern_c",
          reason: `Generic \`extern "C"\` declaration \`${decl.fnName}${decl.tparams}\` is forbidden.`,
        })
      }

      // Rule 1: Perceus RC `#external` finalizer leak
      if (decl.retType && decl.cSym && makers.has(decl.cSym)) {
        const retNorm = normalizeType(decl.retType)
        const { qualified: retQual, head: retHead } = parseTypeHead(retNorm)
        const isExt =
          meta.externalTypes.has(retNorm) ||
          meta.externalTypes.has(retQual) ||
          meta.externalTypes.has(retHead)
        if (isExt) {
          const isNullableStandin =
            meta.nullableStandinTypes.has(retNorm) ||
            meta.nullableStandinTypes.has(retQual) ||
            meta.nullableStandinTypes.has(retHead)
          if (!isNullableStandin || decl.isPub) {
            violations.push({
              file: rel,
              line: decl.line,
              fn: decl.fnName,
              slot: "return",
              type: retNorm,
              code: isNullableStandin ? "public_nullable_external_leak" : "external_finalizer_leak",
              reason: isNullableStandin
                ? `Public \`extern "C"\` returns \`#external\` \`${retNorm}\` from \`moonbit_make_external_object\` maker \`${decl.cSym}\` without \`adopt_*\` conversion.`
                : `C function \`${decl.cSym}\` allocates \`moonbit_make_external_object\`, but MoonBit return type \`${retNorm}\` is marked \`#external\` (suppresses Perceus decref & finalizer -> leak).`,
            })
          }
        }
      }

      // Rules 2, 3, and 6 on parameters
      const cInfo = decl.cSym ? funcBodies.get(decl.cSym) : null
      for (let pIdx = 0; pIdx < decl.params.length; pIdx++) {
        const p = decl.params[pIdx]
        const typeErr = classifyMemo(p.type)
        if (typeErr) {
          violations.push({
            file: rel,
            line: decl.line,
            fn: decl.fnName,
            slot: `param ${p.name}`,
            type: p.type,
            code: typeErr.code,
            reason: typeErr.reason,
          })
        }

        const isGc = isGcMemo(p.type)
        if (isGc && !decl.borrowed.has(p.name) && !decl.owned.has(p.name)) {
          const looksConsuming =
            CONSUMING_NAME_RE.test(decl.fnName) ||
            (decl.cSym && CONSUMING_NAME_RE.test(decl.cSym)) ||
            (cInfo && cInfo.hasDecref)
          violations.push({
            file: rel,
            line: decl.line,
            fn: decl.fnName,
            slot: `param ${p.name}`,
            type: p.type,
            code: looksConsuming ? "unborrowed_gc_param_consuming" : "missing_borrow_annotation",
            reason: looksConsuming
              ? `GC-managed param \`${p.name} : ${p.type}\` lacks \`#borrow\`/\`#owned\` (name/C body suggests ownership transfer; add \`#owned(${p.name})\` or \`#borrow(${p.name})\`).`
              : `GC-managed param \`${p.name} : ${p.type}\` lacks \`#borrow(${p.name})\` (C receives +1 ref without \`moonbit_decref\` -> RC leak).`,
          })
        } else if (isGc && cInfo && cInfo.cParamNames.length === decl.params.length) {
          const cParam = cInfo.cParamNames[pIdx]
          if (decl.borrowed.has(p.name) && cInfo.unguardedDecrefParams.has(cParam)) {
            violations.push({
              file: rel,
              line: decl.line,
              fn: decl.fnName,
              slot: `param ${p.name}`,
              type: p.type,
              code: "borrowed_param_decref_uaf",
              reason: `Param \`${p.name}\` is marked \`#borrow(${p.name})\`, but C function \`${decl.cSym}\` calls \`moonbit_decref(${cParam})\` without \`moonbit_incref\` (double-free / UAF hazard).`,
            })
          } else if (decl.owned.has(p.name) && !cInfo.referencedParams.has(cParam)) {
            violations.push({
              file: rel,
              line: decl.line,
              fn: decl.fnName,
              slot: `param ${p.name}`,
              type: p.type,
              code: "owned_param_unused_leak",
              reason: `Param \`${p.name}\` is marked \`#owned(${p.name})\`, but C param \`${cParam}\` is unused in \`${decl.cSym}\` (RC leak).`,
            })
          }
        }
      }

      // Rules 2 & 3 on return type
      if (decl.retType) {
        const retErr = classifyMemo(decl.retType)
        if (retErr) {
          violations.push({
            file: rel,
            line: decl.line,
            fn: decl.fnName,
            slot: "return",
            type: decl.retType,
            code: retErr.code,
            reason: retErr.reason,
          })
        }
      }

      // Rule 8: Missing `Moonbit_array_length` validation on `FixedArray[T]` or `Bytes`+length C entrypoints
      if (
        cInfo &&
        !rel.endsWith(".generated.mbt") &&
        cInfo.cParamNames.length === decl.params.length &&
        !/keep_alive/i.test(decl.cSym)
      ) {
        const hasLenParam = decl.params.some((dp) => {
          const { head: dpHead } = parseTypeHead(dp.type)
          return LENGTH_PARAM_TYPES.has(dpHead) && /(?:len|count|size|off|offset|n_|num|argc)/i.test(dp.name)
        })
        for (let pIdx = 0; pIdx < decl.params.length; pIdx++) {
          const p = decl.params[pIdx]
          const { head: pHead } = parseTypeHead(p.type)
          const needsLenCheck = pHead === "FixedArray" || (pHead === "Bytes" && hasLenParam)
          if (!needsLenCheck) continue
          const cParam = cInfo.cParamNames[pIdx]
          if (!cBodyValidatesArrayParam(decl.cSym, cParam, funcBodies)) {
            violations.push({
              file: rel,
              line: decl.line,
              fn: decl.fnName,
              slot: `param ${p.name}`,
              type: p.type,
              code: "missing_array_length_check",
              reason: `C function \`${decl.cSym}\` accesses \`${p.type}\` param \`${cParam}\` without checking \`Moonbit_array_length(${cParam})\` (or runtime length helper).`,
            })
          }
        }
      }
    }

    // Rule 5: Early-`raise` `keep_alive` UAF hazard
    for (const h of scanKeepAliveHazards(masked, rel)) {
      violations.push(h)
    }
  }

  return {
    repo: repoRoot,
    mbtFilesScanned: mbtFiles.length,
    cFilesScanned: cFiles.length,
    cExternalObjectMakers: makers.size,
    externsScanned: totalExterns,
    violationCount: violations.length,
    violations,
  }
}

const results = repoDirs.map((dir) => scanRepo(dir))

if (jsonOutput) {
  console.log(JSON.stringify(results.length === 1 ? results[0] : results, null, 2))
} else {
  for (const res of results) {
    const byCode = new Map()
    for (const v of res.violations) {
      byCode.set(v.code, (byCode.get(v.code) ?? 0) + 1)
    }
    console.log(
      `check-c-extern-abi [${res.repo}]: ${res.mbtFilesScanned} .mbt, ${res.cFilesScanned} C/ObjC (${res.cExternalObjectMakers} ext-obj makers), ${res.externsScanned} extern "C" fn(s), ${res.violationCount} finding(s)`,
    )
    if (res.violations.length > 0) {
      console.log("Summary by category:")
      for (const [code, count] of [...byCode.entries()].sort((a, b) => b[1] - a[1])) {
        console.log(`  - ${code}: ${count}`)
      }
      const maxShow = 60
      console.log(`Findings${res.violations.length > maxShow ? ` (first ${maxShow} of ${res.violations.length})` : ""}:`)
      for (const v of res.violations.slice(0, maxShow)) {
        console.log(`  ${v.file}:${v.line} ${v.fn} [${v.slot}: ${v.type}] (${v.code}) — ${v.reason}`)
      }
    }
  }
}

const totalViolations = results.reduce((acc, r) => acc + r.violationCount, 0)
if (!reportOnly && totalViolations > 0) {
  process.exit(1)
}
