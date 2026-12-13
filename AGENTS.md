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

## Workspace, Temp Artifacts & Release

- **Shared external workspace (`mbt-workspace`)**: Develop, check, and test this repo as a member of the shared external workspace (`source "$HOME/.cache/mbt/workspaces/core/env.sh"`, initialized via `mbt-workspace ws init`) so all 32 `opraying/*` modules and consumers share one external `_build/` + `ccache`. Do not create or commit in-repo `_build/`, `.mooncakes/`, or `moon.work` (`mbt-workspace ws hygiene` enforces zero in-repo build artifacts); committed `moon.mod` keeps registry version pins only (never `path =` or machine-local paths).
- **Project-local temp & verification artifacts (`scratchpad/`)**: Place all agent-generated temporary files, verification logs, screenshots, recordings, and one-off scripts inside this repo's gitignored & `.moonignore`d `scratchpad/` directory — **never** write to `/tmp`, `$TMPDIR`, or `$HOME`. Never import from or commit `scratchpad/`.
- **Zero-bump daily dev & milestone releases**: Do **not** manually bump `version` in `moon.mod`, edit `pub fn version()`, tag `v*`, or run `moon publish` after edits. Use Conventional Commits (`feat:`, `fix:`, `feat!:` / `BREAKING CHANGE:` for public API removals or signature changes, `docs:`/`test:`/`chore:` for non-release commits) and keep `pkg.generated.mbti` synced (`moon info`). Versioning (`0.x`: breaking → minor, feat/fix → patch), `CHANGELOG.md`, downstream `moon work sync` pins, isolated `MOON_WORK=off` registry gate + `ci package-audit`, consumer acceptance (`holt`, `verx-studio`, `design-studio`), and publishing are automated at milestones via `mbt-workspace` (`milestone plan` → `milestone run` → `milestone remote`; see `mbt-workspace/RELEASE_FLOW.md`).
