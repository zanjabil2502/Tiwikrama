#!/usr/bin/env bash
# Checks build-wasm.sh's argument handling (the build itself is proven by a real port's smoke test).
set -u
here="$(cd "$(dirname "$0")" && pwd)"; root="$(dirname "$here")"
fails=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

err=$("$here/build-wasm.sh" 2>&1 >/dev/null); code=$?
check "no argument exits 2 with usage" '[ "$code" = 2 ] && [[ "$err" == *"usage: build-wasm.sh <port>"* ]]'

err=$("$here/build-wasm.sh" does-not-exist 2>&1 >/dev/null); code=$?
check "missing port exits 2 and names it" '[ "$code" = 2 ] && [[ "$err" == *"ports/does-not-exist not found"* ]]'
check "missing port leaves no .work dir" '[ ! -e "$root/.work/does-not-exist" ]'

exit $((fails > 0))
