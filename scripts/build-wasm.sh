#!/usr/bin/env bash
# Build a port into a headless WASM package:
#   ports/<port>/workspace.toml + ports/<port>/binding/  →  .work/<port>/  →  dist/<port>/
# The workspace is assembled from scratch every run, so a changed rev or binding never meets stale files.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
port="${1:-}"
if [ -z "$port" ]; then
  echo "usage: build-wasm.sh <port>" >&2
  exit 2
fi
src="$root/ports/$port"
if [ ! -f "$src/workspace.toml" ] || [ ! -f "$src/binding/Cargo.toml" ]; then
  echo "error: ports/$port not found (need workspace.toml and binding/)" >&2
  exit 2
fi

work="$root/.work/$port"
out="$root/dist/$port"
rm -rf "$work" "$out"
mkdir -p "$work"
cp -r "$src/binding" "$work/binding"
{
  printf '[workspace]\nmembers = ["binding"]\nresolver = "3"\n'
  cat "$root/profiles/wasm.toml"
  printf '\n'
  cat "$src/workspace.toml"
} > "$work/Cargo.toml"

start=$SECONDS
# +simd128: without it the vector rasterisers take their scalar fallback, several times slower.
# One job by default: fat LTO on a large engine needs ~3.5 GiB of RAM.
RUSTFLAGS="-C target-feature=+simd128" CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-1}" \
  wasm-pack build "$work/binding" --target web --profile wasm --no-opt --out-dir "$out"
rm -f "$out/.gitignore"
echo "built in $(( (SECONDS - start) / 60 )) min $(( (SECONDS - start) % 60 )) s"

node "$root/scripts/compress.mjs" "$out"
if [ -f "$src/smoke.mjs" ]; then
  node "$src/smoke.mjs" "$out"
fi
