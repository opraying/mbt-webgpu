#!/usr/bin/env bash
# Main CI gate for opraying/webgpu. Run once at the end of a change.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo "==> 1. tree integrity (scripts/check-tree.sh)"
./scripts/check-tree.sh

echo "==> 1a. C & JS extern ABI gates (scripts/check-c-extern-abi.mjs + scripts/check-extern-abi.mjs)"
node scripts/check-c-extern-abi.mjs --root .
node scripts/check-extern-abi.mjs

echo "==> 1b. MoonBit idiom & overlay ratchet (scripts/check-mbt-idioms.mjs)"
node scripts/check-mbt-idioms.mjs

echo "==> 2. moonfmt (tracked MoonBit sources)"
./scripts/check-fmt.sh check

echo "==> 2b. version() matches moon.mod (scripts/check-version.sh)"
./scripts/check-version.sh WebGPU/api.mbt

echo "==> 3. whole-module 0-warning check (native + js)"
./scripts/webgpu-build.sh check

echo "==> 4. package tests (debug: native + js)"
./scripts/webgpu-build.sh test

echo "==> 5. package tests (release: native + js)"
./scripts/webgpu-build.sh test --release

echo "==> 6. .moonignore packaging check"
./scripts/webgpu-build.sh publish-check

echo "==> 7. consumer SDK tarball & standalone check"
./scripts/pack-sdk.sh --check
./scripts/test-sdk-consumer.sh

VERSION="$(sed -n 's/^version *= *"\([^"]*\)".*/\1/p' moon.mod | head -1)"
baseline="${API_BASELINE_DIR:-}"
if [[ -z "${baseline}" ]]; then
  cand="$(cd ../.. && pwd)/mbt-platforms/api-baselines/webgpu/${VERSION}"
  if [[ -d "${cand}" ]]; then
    baseline="${cand}"
  fi
fi
if [[ -n "${baseline}" && -d "${baseline}" ]]; then
  echo "==> 8. public API diff vs ${baseline}"
  ./scripts/api-snapshot.sh diff "${baseline}"
fi

echo "ci: ok"
