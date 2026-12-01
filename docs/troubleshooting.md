# Troubleshooting

## The page shows `RuntimeError: unreachable`

The engine panicked. With the binding's panic hook the console shows the message and location just
before the trap. Common causes are listed in the porting guide, step 4 (process ids, clocks,
threads, filesystem, system fonts). After a trap the instance is unusable: start a new one.

## The build is killed or the machine freezes

Fat LTO links the whole engine in one unit and can need ~3.5 GiB of RAM or more.

- Keep `CARGO_BUILD_JOBS=1` (the default here) and close other heavy programs.
- On WSL, raise the memory limit in `.wslconfig`.
- For iteration only, build with thin LTO. Define a profile of your own in the port's
  `workspace.toml` (not `[profile.wasm]` again: that table already comes from `profiles/wasm.toml`)
  and select it with `WASM_PROFILE`:

  ```toml
  [profile.wasm-dev]
  inherits = "wasm"
  lto = "thin"
  codegen-units = 16
  ```

  ```bash
  WASM_PROFILE=wasm-dev scripts/build-wasm.sh <port>
  ```

  Never ship it: it is larger and slower.

## Rendering is much slower than on the desktop

- Check that the build ran with `RUSTFLAGS="-C target-feature=+simd128"`. Vector rasterisers fall
  back to scalar code without it; the difference is several times.
- Check the hot crates have `opt-level = 3` in the port's `workspace.toml`.
- Profile with a build that keeps names: `[profile.wasm-prof] inherits = "wasm-dev"` with
  `strip = false` in the port's `workspace.toml`, built with `WASM_PROFILE=wasm-prof`. DevTools then
  shows Rust function names. Compare such builds with each other, not with the shipped one.
- Repaint less: only near pages, only changed regions if the engine can report them.

## The package is too large

- Look at what the binding pulls in: `cargo tree -p <binding> --target wasm32-unknown-unknown`. A
  dependency on the upstream UI crate brings the whole toolkit (GPU, windowing, widgets).
- Depend on the engine and render crates only. Feature-gate optional formats or media decoders
  upstream if they dominate.
- Report the brotli size, not the raw one: that is what users download.

## cargo picks different crate versions than upstream

- The upstream workspace's `[patch.crates-io]` was not copied into the port's `workspace.toml`, or it
  changed in the new `rev`. Copy it again from the upstream root `Cargo.toml` at that `rev`.
- The port has no `Cargo.lock` yet, or it was deleted: cargo then resolves the newest compatible
  versions. The first successful build writes `ports/<port>/Cargo.lock`; keep it. After a `rev`
  bump, delete it once if cargo cannot satisfy the new requirements, and keep the new one.

## A dependency fails with "the wasm32-unknown-unknown target is not supported" (getrandom)

`getrandom` 0.3 needs a backend chosen at build time on `wasm32-unknown-unknown`. It usually comes in
through `rand`, `uuid` or `ahash`. Pass the flag through the environment; the script keeps your
`RUSTFLAGS` and adds its own:

```bash
RUSTFLAGS='--cfg getrandom_backend="wasm_js"' scripts/build-wasm.sh <port>
```

and enable the crate's `wasm_js` feature from the binding (`getrandom = { version = "0.3", features =
["wasm_js"] }`).

## Text is measured or wrapped differently than in the original application

Fonts. The browser has no system fonts: every face the document uses must be added with
`add_font`, ideally before opening it. Missing faces fall back to another font with other metrics.

## Warnings that are expected

- **`patch ... was not used in the crate graph`**: the copied `[patch.crates-io]` lists crates the
  upstream UI needs and your binding does not pull in. Harmless; keep the table whole so a later
  `rev` that does use them resolves the same way upstream does.
- **`the target_features custom section is missing, likely due to strip = true`** (wasm-bindgen):
  stripping removes the section wasm-bindgen reads to detect enabled features. The SIMD code is
  still in the module; with `--no-opt` nothing downstream depends on that detection.

## What a first build looks like

A mid-sized engine (presentation editor: model, text shaping, CPU rasteriser, PDF export, media
decoders) built with one job and fat LTO: about 19 minutes on a laptop, a 15 MB `.wasm` that
compresses to about 3.7 MB with brotli. Use those as a sanity check for your own numbers.
