# Porting guide

How to turn an engine-first Rust application into a headless WebAssembly package. The steps are in
the order you will meet them.

## 0. Check the shape of the engine

Read the upstream workspace before writing anything:

- **Which crate is the engine?** Look for the type that owns a document and runs commands
  (`Session`, `Editor`, `App` minus the UI). Note how it is created empty and from bytes.
- **Which crate renders?** You want a function from (document, page/slide index, options) to an
  image buffer. A CPU rasteriser (for example `vello_cpu` or `tiny-skia`) works in wasm as is; a
  renderer tied to a GPU surface or a UI toolkit does not.
- **How are fonts found?** On the desktop they come from the system. In the browser there are none:
  look for a global font database with an `add_font(bytes)`-style entry point.
- **What does the upstream workspace patch?** Copy its `[patch.crates-io]` table; you will need it.
- **Does upstream already build for the web?** If it ships a wasm build of its full app, the core
  crates already compile for `wasm32-unknown-unknown`.

Quick probe, before any binding exists:

```bash
git clone --depth 1 <url> /tmp/probe && cd /tmp/probe
cargo build -p <engine-crate> --target wasm32-unknown-unknown
```

## 1. Create the port

```bash
cp -r ports/example ports/<name>
```

`ports/<name>/` is git-ignored: real ports never leave your machine through this repository.

## 2. Pin the engine (`workspace.toml`)

`build-wasm.sh` writes `.work/<name>/Cargo.toml` as:

```
[workspace] members = ["binding"]   ← fixed
profiles/wasm.toml                  ← shared profile
ports/<name>/workspace.toml         ← yours
```

Fill in three things:

1. **`[workspace.dependencies]`**: each engine crate the binding uses, as
   `{ git = "<url>", rev = "<full sha>" }`. Use the same `rev` for all of them. Cargo resolves the
   upstream crates' own `workspace = true` dependencies from the upstream workspace, so you only list
   what the binding names directly.
2. **`[patch.crates-io]`**: the upstream root `Cargo.toml`'s table, copied verbatim. Git
   dependencies do not carry their workspace's patches; leaving them out makes cargo resolve other
   versions or fail. Unused entries only warn.
3. **Hot crates**: `[profile.wasm.package.<crate>] opt-level = 3` for the rasteriser, the text
   shaper and layout. The rest of the build is size-optimised (`opt-level = "s"`); interactive paths
   should not be.

Why the profile lives here and not upstream: cargo reads profiles only from the workspace root, and
the root is ours. Upstream stays untouched. Do not redefine `[profile.wasm]` here (it comes from
`profiles/wasm.toml`); add profiles of your own instead and pick one with `WASM_PROFILE`.

The first successful build also writes `ports/<name>/Cargo.lock`. Keep it: it pins every crates.io
version, so the same `rev` always builds the same crates.

## 3. Write the binding (`binding/src/lib.rs`)

One `#[wasm_bindgen]` struct owns the session and a pixel buffer. Keep the surface small:

| Function | Purpose |
|---|---|
| `new()` / `open(name, bytes)` | Empty document / document from file bytes |
| `add_font(bytes)` | Feed fonts; the browser has none |
| `run(id, params_json) -> json` | Every edit, through the engine's command registry |
| `state() -> json` | What the host needs to draw its own chrome |
| `pixel_size(i, scale)`, `render_in_place(i, scale) -> len`, `pixels_ptr()` | Zero-copy raster |
| `save(format) -> bytes` | Native format, PDF, exports |

Rules that saved real ports:

- **Install a panic hook** in every constructor (`console.error` before the trap). Otherwise a panic
  reads as "unreachable" with no message.
- **Return `Result<_, JsError>`**, never `unwrap`. A bad command must be a JavaScript `Error`, not a
  trap that kills the instance.
- **Structured data as JSON strings** (`serde_json`), binary as `Vec<u8>`/`&[u8]`. Simple and fast
  enough; no `serde-wasm-bindgen` needed.
- **Render into a buffer you keep** and expose its pointer. A `Vec<u8>` return copies several MB per
  paint; a view over wasm memory copies nothing.
- **Clamp inputs** that size allocations (scale, page index).
- Add engine-specific entry points only when the host needs them: input events (`pointer`, `key`,
  `type_text`) for engines that edit interactively, dirty regions for incremental repaint, grouping
  several commands into one undo step for assistant edits.

## 4. Fix what panics on wasm32

Code that is fine on the desktop can panic in the browser. Typical spots:

| Call | In the browser | Fix |
|---|---|---|
| `std::process::id()` | panics | `#[cfg(not(target_arch = "wasm32"))]` |
| `std::time::SystemTime::now()` / `Instant::now()` | panics | skip, or take the time from the host |
| `std::thread::spawn` | fails | do the work inline, or let the host schedule it |
| `std::fs`, `std::env::temp_dir` | no filesystem | bytes in, bytes out |
| system font discovery | nothing found | `add_font` from the host |
| `getrandom` 0.3 (via `rand`, `uuid`, `ahash`) | compile error | `RUSTFLAGS='--cfg getrandom_backend="wasm_js"'` + feature `wasm_js` |

Find them by running the smoke test: the panic hook prints the location. Fixes belong upstream
(open a pull request; projects with a web build usually accept them). Until one is merged, override
the git dependency with a local checkout:

```toml
# ports/<name>/workspace.toml
[patch."https://github.com/OWNER/REPO"]
my-engine = { path = "/abs/path/to/checkout/crates/engine" }
```

## 5. Write the smoke test (`smoke.mjs`)

`build-wasm.sh` runs `node ports/<name>/smoke.mjs dist/<name>` after every build. It loads the
package in Node with `initSync` and must at least: create a document, render one page and check the
length is `w*h*4` and the pixels are not all zero, save, reopen what it saved, and check an unknown
command throws. Print `smoke ok` at the end.

## 6. Build

```bash
scripts/build-wasm.sh <name>
```

What happens:

1. The port name is checked (a plain folder name; no slashes, no leading dot).
2. `.work/<name>/` and `dist/<name>/` are deleted and assembled again: no stale binding, manifest or
   hashed file survives a rebuild. `ports/<name>/Cargo.lock`, if present, is copied in.
3. `wasm-pack build --target web --profile wasm --no-opt` with `-C target-feature=+simd128` added
   to your `RUSTFLAGS` and `CARGO_BUILD_JOBS=1`. The resulting lockfile is copied back to the port.
4. `.br`/`.gz` are written and sizes printed.
5. The smoke test runs.

| Variable | Default | Effect |
|---|---|---|
| `WASM_PROFILE` | `wasm` | cargo profile to build with (define others in the port's `workspace.toml`) |
| `CARGO_BUILD_JOBS` | `1` | parallel jobs; raise it if you have the RAM |
| `RUSTFLAGS` | empty | extra compiler flags; `+simd128` is always appended |

A failed build leaves `dist/<name>/` empty: the previous package was deleted at step 2. Copy it
somewhere first if a host still needs it.

Expect a large engine to take 15–20 minutes and ~3.5 GiB of RAM: fat LTO links everything in one
unit. See [troubleshooting](troubleshooting.md) if the build is killed.

`--no-opt` skips `wasm-opt`. Measure before turning it on: with `opt-level = "s"` and fat LTO the
gain is small and the pass is slow and memory hungry.

## 7. Keep it current

- **New upstream version:** change `rev`, build (the lockfile follows; see step 2). If it fails, the binding is the only code of yours
  that can break; the compiler points at it.
- **Check the surface:** diff `dist/<name>/*.d.ts` against the previous build before handing the
  package to a host.
- **Record sizes:** the printed raw/brotli sizes are the download your users pay; note them per bump.
