import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync, readFileSync, existsSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import zlib from "node:zlib";

const script = join(dirname(fileURLToPath(import.meta.url)), "compress.mjs");
const run = (dir) => spawnSync(process.execPath, [script, dir], { encoding: "utf8" });
const tmp = () => mkdtempSync(join(tmpdir(), "compress-"));

test("writes .br and .gz that decompress to the original", () => {
  const d = tmp();
  const data = Buffer.alloc(100_000);
  writeFileSync(join(d, "a.wasm"), data);
  const r = run(d);
  assert.equal(r.status, 0, r.stderr);
  assert.deepEqual(zlib.brotliDecompressSync(readFileSync(join(d, "a.wasm.br"))), data);
  assert.deepEqual(zlib.gunzipSync(readFileSync(join(d, "a.wasm.gz"))), data);
  assert.match(r.stdout, /a\.wasm\s+raw 0\.1 MB\s+br \d+\.\d MB\s+gz \d+\.\d MB/);
});

test("overwrites a stale .br", () => {
  const d = tmp();
  writeFileSync(join(d, "a.wasm"), Buffer.alloc(1000, 7));
  writeFileSync(join(d, "a.wasm.br"), "stale");
  assert.equal(run(d).status, 0);
  assert.notEqual(readFileSync(join(d, "a.wasm.br"), "utf8"), "stale");
});

test("exits 1 when the directory does not exist", () => {
  const d = join(tmp(), "missing");
  const r = run(d);
  assert.equal(r.status, 1);
  assert.equal(existsSync(d), false);
});
