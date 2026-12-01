// Smoke test for a built port, run by build-wasm.sh as `node ports/<port>/smoke.mjs dist/<port>`.
// It loads the package in Node (no browser) and walks the binding once: new, size, render, save,
// reopen, bad command. Adapt the names to your binding; keep the checks.
import { readFileSync, readdirSync } from "node:fs";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import assert from "node:assert/strict";

const dist = resolve(process.argv[2]);
const glue = readdirSync(dist).find((f) => f.endsWith(".js") && !f.endsWith("_bg.js"));
const wasm = readdirSync(dist).find((f) => f.endsWith("_bg.wasm"));
const m = await import(pathToFileURL(join(dist, glue)).href);
const { memory } = m.initSync({ module: readFileSync(join(dist, wasm)) });

const e = new m.Engine();
const [w, h] = e.pixel_size(0, 1);
assert.ok(w > 0 && h > 0, `pixel_size ${w}x${h}`);

const len = e.render_in_place(0, 1);
assert.equal(len, w * h * 4, "raster is w*h*4 bytes");
// The view is made after rendering: memory may have grown and detached any earlier one.
const px = new Uint8Array(memory.buffer, e.pixels_ptr(), len);
assert.ok(px.some((b) => b !== 0), "raster is not all zero");

const bytes = e.save("native");
assert.ok(bytes.length > 0, "save returns bytes");
const again = m.Engine.open("roundtrip.native", bytes);
assert.deepEqual([...again.pixel_size(0, 1)], [w, h], "reopened document has the same size");

assert.throws(() => e.run("does.not.exist", "{}"), "an unknown command is an Error, not a trap");
console.log("smoke ok");
