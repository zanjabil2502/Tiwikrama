#!/usr/bin/env node
// Precompress a build for static hosting: <file>.br (brotli 11) and <file>.gz (gzip 9) next to every
// .wasm and .js in <dir>, always rewritten so a rebuild never leaves a stale copy. Prints the sizes.
import { readdirSync, readFileSync, writeFileSync, existsSync, statSync } from "node:fs";
import { join } from "node:path";
import zlib from "node:zlib";

const dir = process.argv[2];
if (!dir || !existsSync(dir) || !statSync(dir).isDirectory()) {
  console.error(`usage: compress.mjs <dir> (not a directory: ${dir ?? "none"})`);
  process.exit(1);
}

const mb = (n) => `${(n / 1e6).toFixed(1)} MB`;
for (const name of readdirSync(dir).filter((f) => /\.(wasm|js)$/.test(f)).sort()) {
  const raw = readFileSync(join(dir, name));
  const br = zlib.brotliCompressSync(raw, {
    params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 11, [zlib.constants.BROTLI_PARAM_SIZE_HINT]: raw.length },
  });
  const gz = zlib.gzipSync(raw, { level: 9 });
  writeFileSync(join(dir, `${name}.br`), br);
  writeFileSync(join(dir, `${name}.gz`), gz);
  console.log(`${name}  raw ${mb(raw.length)}  br ${mb(br.length)}  gz ${mb(gz.length)}`);
}
