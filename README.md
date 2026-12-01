# Tiwikrama

A small, repeatable process for porting an engine-first Rust application to a **headless
WebAssembly package**: the engine runs in the browser, a JavaScript host calls it, and the host
draws its own UI.

```
upstream engine (git, pinned rev)          your binding (ports/<name>/binding)
          │                                             │
          └──────────────► .work/<name>/ ◄──────────────┘
                     (generated workspace + wasm profile)
                                   │  wasm-pack, +simd128
                                   ▼
                    dist/<name>/  engine_bg.wasm · engine.js · engine.d.ts · .br · .gz
```

This repository holds only the process: scripts, the build profile, an example port and the
guides. Engine sources, real ports and build output stay on your machine (`.work/`, `ports/<name>/`
and `dist/` are git-ignored).

## Is my engine a candidate?

The recipe fits an application that is built **engine first**:

- a `Session` (or similar) that owns the document, the selection and undo, separate from the UI;
- a **command registry**: `execute(id, params)` that the UI, a CLI or automation all go through;
- a renderer that draws to an **RGBA buffer on the CPU** (no GPU, no windowing toolkit);
- file I/O from **bytes** (`open(name, bytes)`, `save(format) -> bytes`), not only from paths.

If the upstream project already ships a web build of its own (an egui/eframe app, for example), its
core already compiles for `wasm32`, and the port is mostly writing the binding.

## Quick start

Prerequisites: Rust with the `wasm32-unknown-unknown` target, [wasm-pack](https://rustwasm.github.io/wasm-pack/) 0.13 or newer (for `--profile`), Node 20+.

```bash
rustup target add wasm32-unknown-unknown
cp -r ports/example ports/my-engine        # your port: stays local
$EDITOR ports/my-engine/workspace.toml     # pin the engine, copy its patches, mark hot crates
$EDITOR ports/my-engine/binding/src/lib.rs # map the binding to the engine's API
$EDITOR ports/my-engine/smoke.mjs          # adapt the smoke test to the binding's names
scripts/build-wasm.sh my-engine            # → dist/my-engine/, sizes printed, smoke test run
```

Bumping the engine later: change `rev` in `ports/my-engine/workspace.toml` and build again. The
first build writes `ports/my-engine/Cargo.lock`; keep it so the same `rev` builds the same crates.

Environment: `WASM_PROFILE` (default `wasm`), `CARGO_BUILD_JOBS` (default `1`), `RUSTFLAGS` (kept;
`+simd128` is appended). See the [porting guide](docs/porting-guide.md#6-build).

## Layout

| Path | What it is |
|---|---|
| `scripts/build-wasm.sh <port>` | Assembles `.work/<port>/` from scratch, builds with wasm-pack, precompresses, runs the port's smoke test |
| `scripts/compress.mjs <dir>` | Writes `.br` (brotli 11) and `.gz` (gzip 9) next to every `.wasm`/`.js`, prints raw/br/gz sizes |
| `profiles/wasm.toml` | The `wasm` cargo profile: size-optimised, fat LTO, stripped |
| `ports/example/` | A placeholder port: `workspace.toml`, the binding pattern, a smoke test |
| `docs/` | The guides below |

## Guides

- [Porting guide](docs/porting-guide.md): the whole recipe, step by step, with the reasons.
- [Using the package in the browser](docs/using-in-the-browser.md): loading, fonts, drawing pixels, hosting.
- [Troubleshooting](docs/troubleshooting.md): panics, out-of-memory builds, slow rendering, size.

## Tests

```bash
node --test scripts/*.test.mjs   # compress.mjs
bash scripts/build-wasm.test.sh  # build-wasm.sh argument handling
```

A real build is verified by its port's `smoke.mjs`, which `build-wasm.sh` runs after every build.

## License

Not chosen yet. Ported engines keep their own licenses; their code is fetched at build time and
never stored here.
