# Using the package in the browser

`dist/<name>/` holds an ES module (`<crate>.js`), the wasm (`<crate>_bg.wasm`) and types
(`<crate>.d.ts`). This page shows how a host page uses them.

## Load

```js
const m = await import("/wasm/my_engine_wasm.js");
const { memory } = await m.default({ module_or_path: "/wasm/my_engine_wasm_bg.wasm" });
```

- Load it **once** per page (guard against double mounting in frameworks that run effects twice).
- Start downloading fonts **in parallel** with compiling the wasm; both are large.
- Version the URLs (`?v=<content hash>`) so they can be cached as `immutable`.

## Fonts

The browser exposes no system fonts to wasm. Before opening a document, feed every face it needs:

```js
const faces = await Promise.all(urls.map((u) => fetch(u).then((r) => r.arrayBuffer())));
faces.forEach((b) => m.Engine.add_font(new Uint8Array(b)));
```

Use metric-compatible substitutes for proprietary fonts (for example Liberation for
Arial/Times New Roman/Courier New, Carlito for Calibri, Caladea for Cambria), or pagination will
drift from the original application. Fonts added after a document is laid out need a relayout.

## Edit

```js
const doc = m.Engine.open(file.name, new Uint8Array(await file.arrayBuffer()));
const result = JSON.parse(doc.run("some.command", JSON.stringify({ value: true })));
const state = JSON.parse(doc.state());   // draw toolbar, caret, selection from this
```

Wrap `run` in `try/catch`: an unknown command or bad parameters throw an `Error`. A
`WebAssembly.RuntimeError` is different: the engine trapped (a panic). The instance must not be used
again; import the glue under a new URL (`?i=2`) to get a fresh instance and reload the document from
your last saved copy.

## Draw

```js
const [w, h] = doc.pixel_size(page, scale);
const len = doc.render_in_place(page, scale);
// Make the view AFTER rendering: memory growth detaches older views.
const px = new Uint8ClampedArray(memory.buffer, doc.pixels_ptr(), len);
canvas.width = w; canvas.height = h;
canvas.getContext("2d").putImageData(new ImageData(px, w, h), 0, 0);
```

- `scale` is pixels per point: `zoom × devicePixelRatio × (96 / 72)` for a 1:1 page at 100 %.
- Never cache the `Uint8ClampedArray`; build it right before `ImageData`.
- Draw carets, selections and handles as DOM/SVG overlays from `state()`, not into the raster:
  moving the caret then costs nothing.
- Only render pages near the viewport (`IntersectionObserver`), and release far canvases
  (`width = 0`).
- While zooming, scale the existing canvas with CSS and re-render after the input settles.

## Save

```js
const bytes = doc.save("pdf");
const url = URL.createObjectURL(new Blob([bytes]));
```

Saving to the user's disk: the File System Access API (`showSaveFilePicker`) where available,
otherwise a download link.

## Host

Static hosting is enough: there is no server code.

- Serve `.wasm` as `Content-Type: application/wasm`; streaming compilation requires it.
- Serve the precompressed `.br`/`.gz` (or let the CDN compress). The wasm shrinks to about a third.
- `Cache-Control: public, max-age=31536000, immutable` on versioned `.wasm`/`.js`/fonts,
  `no-cache` on the HTML.
- Check the host's per-file size limit against the raw `.wasm` size printed by the build. Some
  static hosts cap single files (for example at 25 MiB); a larger engine then needs object storage
  or a precompressed copy served with `Content-Encoding: br` by a small function.
- No cross-origin isolation headers are needed unless the package uses `SharedArrayBuffer`.
