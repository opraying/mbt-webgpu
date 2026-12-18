# webgpu (`mbt-webgpu`)

Unified W3C WebGPU API & multi-backend runtime for MoonBit (`opraying/webgpu`): zero-FFI `native+js` `WebGPU/`, native `wgpu-native` (`WebGPUWgpuFfi/`, `WebGPUNative/`), and browser `WebGPUBrowser/` (`js` over `opraying/js/WebGPU`).

## Layout

| Path | Role |
| --- | --- |
| `WebGPU/` | Zero-FFI `native+js` W3C WebGPU typed API, spec IR, HGP1 frame batch protocol, `GpuSurfaceSource`/`GpuExecutor`, `FakeExecutor` |
| `WebGPUWgpuFfi/`, `WebGPUNative/` | `webgpu.h`+`wgpu.h` C FFI over `wgpu-native` and `WgpuExecutor`/`WgpuRuntime` (`native`) |
| `WebGPUBrowser/` | `WebGpuExecutor` over browser `navigator.gpu` (`js` over `opraying/js`) |
| `examples/`, `tests/` | `examples/hello`; isolated multi-platform real-GPU E2E suites (`tests/{conformance,js_e2e_client,apple_e2e,linux_e2e,win32_e2e,android_e2e}`) |
| `scripts/` | `webgpu-build.sh`, `ci.sh`, `check-tree.sh`, `check-fmt.sh`, `check-mbt-idioms.mjs`, `pack-sdk.sh`, `test-sdk-consumer.sh`, `test-platform-e2e.sh`, `api-snapshot.sh` |
| `BUILD.md`, `README.md` | Build, `wgpu-native`, and real-GPU E2E cookbook |

## Invariants

- **Strict target isolation**: `WebGPU/` is zero-FFI `native+js`; `WebGPUWgpuFfi/` + `WebGPUNative/` are `native`; `WebGPUBrowser/` is `js`.
- **Consumer neutrality & tree hygiene**: Zero consumer-specific names; zero tracked `.ts`/`.js`/`.mts`/`.cjs` outside `scripts/` (`check-tree.sh`).
- **Single-process checking & loop bans**: `./scripts/webgpu-build.sh check` runs ONE `moon check --deny-warn` per target (`native`, `js`). Never loop `for p in ...; moon check`, never `rm -rf _build` first, and never run `ci.sh` per save.
- **No machine-local paths or credentials**: Resolve tools via `PATH`, `MOON_HOME`, `WGPU_NATIVE_DIR`, and `API_BASELINE_DIR`.

## Forced Recipes

| # | Situation | Command (from repo root) | Forbidden substitutes |
| --- | --- | --- | --- |
| R1 | Regenerate / stamp one package | `./scripts/webgpu-build.sh generate <Pkg> --with-deps` then `check` | per-pkg loops; `ci.sh` |
| R2 | Regenerate / stamp all packages | `./scripts/webgpu-build.sh generate` then `check` | manual `_build` deletes |
| R3 | Whole-module 0-warning check (`native` + `js`) | `./scripts/webgpu-build.sh check` | `for p in ...; moon check` |
| R4 | Package unit tests (debug and release) | `./scripts/webgpu-build.sh test` / `test --release` | skipping either target |
| R5 | Tree, formatting, and packaging checks | `./scripts/check-tree.sh`, `./scripts/webgpu-build.sh fmt-check`, `./scripts/webgpu-build.sh publish-check` | skipping `--check` |
| R6 | Full CI gate (**once** at end) | `./scripts/ci.sh` | running `ci.sh` per save |
| R7 | Consumer SDK tarball & standalone smoke | `./scripts/webgpu-build.sh pack --check` and `./scripts/test-sdk-consumer.sh` | packing without `--check` |
| R14 | Force generate hook | `./scripts/webgpu-build.sh generate --force` | `rm -rf _build` |
| R15 | Targeted generate hook | `./scripts/webgpu-build.sh generate <Pkg>` | ad-hoc scripts |

## Guardrails

- **Write-if-changed**: `prebuild.mbtx` only rewrites staged headers when bytes differ, and `moon info` / `moonfmt` remain idempotent so warm `moon check` stays incremental.
- **Regression check**: After modifying build or packaging scripts, run `../../mbt-platforms/verify-script-ux.sh` and `../../mbt-platforms/bench-platforms.py --help`.

## Workspace & Temporary Files

- **Shared workspace**: Build/test via `source "$HOME/.cache/mbt/workspaces/core/env.sh"` (one shared `_build/` + `ccache`). Never leave in-repo `_build/`, `.mooncakes/`, or `moon.work` (`mbt-workspace ws hygiene --clean`), and keep registry pins only in `moon.mod`.
- **Temp files (`scratchpad/`)**: Put all agent temp files, logs, screenshots, and probes in `scratchpad/` (gitignored & `.moonignore`d) — never `/tmp`, `$TMPDIR`, or `$HOME`. Never commit or import it.
- **Ephemeral workspaces (exception, must expire)**: A non-core workspace is allowed ONLY for an isolated branch override, a custom member subset absent from core, or parallel-session isolation. It MUST be named with task + date (`$HOME/.cache/mbt/workspaces/<task>-<MMDD>` or `scratchpad/<task>-ws-<MMDD>`) and MUST be deleted at task end. Backstop collector: `mbt-workspace ws gc --clean` (default expiry 48h; `core` and `proofs/` are never collected). Unnamed or undated workspaces are garbage by definition.
- **Task-end cleanup contract (proof-only retention)**: A task is NOT done until cleanup runs. Delete every build workspace/directory you created (cache workspaces, trial `*-ws` dirs, in-repo `_build/`, introduced `node_modules/`/`target/`), then run `mbt-workspace ws hygiene --clean`. Retain ONLY acceptance/handoff proof under `scratchpad/proofs/<MMDD>-<task>/`: screenshots of finished pages, trimmed logs for failures/blockers, and a short report — enough for a human to verify the result and continue the work. Limits per proof dir: at most 20 files and 100 MB total (one representative screenshot per page; tail logs and redact secrets). Everything else left in `scratchpad/` becomes garbage. The final reply MUST carry a cleanup line — `Cleanup: deleted <dirs>; proofs retained at <path> (<n> files, <size>)` — no cleanup line means the task is incomplete.
- **Recovery**: Missing/moved repo → re-run `mbt-workspace ws init ...`; isolated branch build → `mbt-workspace ws init --workspace-dir "$HOME/.cache/mbt/workspaces/<branch>" --override <mod>=<dir>`.

## Development & Release Workflow

- **Daily loop**: Load workspace env → edit across repos → run checks/tests → sync `pkg.generated.mbti` (`moon info`) → commit with Conventional Commits (`feat:`, `fix:`, `feat!:`/`BREAKING CHANGE:` for public API changes, `docs:`/`test:`/`chore:` for non-release changes).
- **No manual versioning**: Never bump `moon.mod` `version`, tag `v*`, or run `moon publish` manually; keep `.moonignore` / `.mbtx` prebuilds clean (`mbt-workspace ci package-audit`).
- **Milestones**: Versioning, `CHANGELOG.md`, `moon work sync` pins, `MOON_WORK=off` gating, consumer acceptance, and publishing are automated in `mbt-workspace` (`milestone plan` → `run` → `remote`; see `mbt-workspace/RELEASE_FLOW.md`).
