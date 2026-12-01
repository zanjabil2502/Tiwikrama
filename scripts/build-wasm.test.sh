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

# Path traversal: a port name is a plain folder name. "../ports/example" must not reach rm -rf.
# The target is a decoy port, so a regression deletes the decoy, not a real or tracked port.
mkdir -p "$root/ports/_decoy/binding"; : > "$root/ports/_decoy/workspace.toml"; : > "$root/ports/_decoy/binding/Cargo.toml"
err=$("$here/build-wasm.sh" ../ports/_decoy 2>&1 >/dev/null); code=$?
check "port name with a slash is refused" '[ "$code" = 2 ] && [[ "$err" == *"bad port name"* ]]'
check "refused name leaves the target port intact" '[ -f "$root/ports/_decoy/workspace.toml" ]'
rm -rf "$root/ports/_decoy"

# A stub wasm-pack records what it is given, writes a lockfile like cargo would, and makes the out dir.
stub="$(mktemp -d)"; rec="$stub/record"
cat > "$stub/wasm-pack" <<STUB
#!/usr/bin/env bash
{ echo "args: \$*"; echo "rustflags: \$RUSTFLAGS"; [ -f "\$2/../Cargo.lock" ] && echo "lock-in: \$(cat "\$2/../Cargo.lock")"; } > "$rec"
echo "fresh-lock" > "\$2/../Cargo.lock"
out=""; while [ \$# -gt 0 ]; do [ "\$1" = --out-dir ] && out="\$2"; shift; done
mkdir -p "\$out"
STUB
chmod +x "$stub/wasm-pack"
t="_stub_test"
mkdir -p "$root/ports/$t/binding"; : > "$root/ports/$t/workspace.toml"; : > "$root/ports/$t/binding/Cargo.toml"
trap 'rm -rf "$root/ports/_stub_test" "$root/dist/_stub_test" "$root/.work/_stub_test" "$root/ports/_stale_test" "$root/dist/_stale_test" "$root/.work/_stale_test" "$stub"' EXIT

PATH="$stub:$PATH" RUSTFLAGS="--cfg extra_flag" "$here/build-wasm.sh" "$t" >/dev/null 2>&1
check "caller RUSTFLAGS are kept, simd128 added" 'grep -q "rustflags: .*--cfg extra_flag.*+simd128" "$rec"'
check "profile defaults to wasm" 'grep -q -- "--profile wasm " "$rec"'
check "first build saves Cargo.lock into the port" '[ "$(cat "$root/ports/$t/Cargo.lock" 2>/dev/null)" = fresh-lock ]'

echo "pinned-lock" > "$root/ports/$t/Cargo.lock"
PATH="$stub:$PATH" WASM_PROFILE=wasm-dev "$here/build-wasm.sh" "$t" >/dev/null 2>&1
check "WASM_PROFILE picks the profile" 'grep -q -- "--profile wasm-dev " "$rec"'
check "the port's Cargo.lock is used for the build" 'grep -q "lock-in: pinned-lock" "$rec"'

exit $((fails > 0))
