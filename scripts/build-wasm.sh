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
# A port is a plain folder name: anything with a slash or a leading dot could point rm -rf below
# at a folder outside .work/ and dist/ (e.g. "../ports/<name>" is the port's own source).
case "$port" in
  */* | .*) echo "error: bad port name '$port' (a folder name in ports/)" >&2; exit 2 ;;
esac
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
# The port's lockfile pins every crates.io version, so the same rev builds the same crates. The first
# build writes one; commit-free ports keep it next to workspace.toml.
if [ -f "$src/Cargo.lock" ]; then cp "$src/Cargo.lock" "$work/Cargo.lock"; fi

start=$SECONDS
# +simd128: without it the vector rasterisers take their scalar fallback, several times slower.
# One job by default: fat LTO on a large engine needs ~3.5 GiB of RAM.
# Caller RUSTFLAGS are kept (e.g. --cfg getrandom_backend="wasm_js"). WASM_PROFILE picks another
# cargo profile (one the port defines, e.g. a thin-LTO wasm-dev for iteration).
RUSTFLAGS="${RUSTFLAGS:-} -C target-feature=+simd128" CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-1}" \
  wasm-pack build "$work/binding" --target web --profile "${WASM_PROFILE:-wasm}" --no-opt --out-dir "$out"
cp "$work/Cargo.lock" "$src/Cargo.lock"
rm -f "$out/.gitignore"
echo "built in $(( (SECONDS - start) / 60 )) min $(( (SECONDS - start) % 60 )) s"

node "$root/scripts/compress.mjs" "$out"
if [ -f "$src/smoke.mjs" ]; then
  node "$src/smoke.mjs" "$out"
fi
