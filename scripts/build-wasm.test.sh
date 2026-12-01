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

# A rebuild starts from scratch: stale files in .work/<port> and dist/<port> are gone even when the
# build itself then fails (a fake port whose binding cannot compile fails fast in wasm-pack).
t="_stale_test"
mkdir -p "$root/ports/$t/binding" "$root/dist/$t" "$root/.work/$t"
printf '# marker-from-port\n' > "$root/ports/$t/workspace.toml"
printf 'not toml [' > "$root/ports/$t/binding/Cargo.toml"
touch "$root/dist/$t/stale.wasm" "$root/.work/$t/stale.rs"
"$here/build-wasm.sh" "$t" >/dev/null 2>&1
check "rebuild removes stale dist files" '[ ! -e "$root/dist/$t/stale.wasm" ]'
check "rebuild removes stale work files" '[ ! -e "$root/.work/$t/stale.rs" ]'
check "workspace = header + profile + port" 'grep -q "members = \[\"binding\"\]" "$root/.work/$t/Cargo.toml" && grep -q "^\[profile.wasm\]" "$root/.work/$t/Cargo.toml" && grep -q "marker-from-port" "$root/.work/$t/Cargo.toml"'
rm -rf "$root/ports/$t" "$root/dist/$t" "$root/.work/$t"

exit $((fails > 0))
