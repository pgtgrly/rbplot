// node browser-test.mjs: loads browser.js in Chromium through an import map and renders a spec.
import http from "node:http";
import { readFile } from "node:fs/promises";
import { extname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";
import assert from "node:assert/strict";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const root = fileURLToPath(new URL(".", import.meta.url));
const types = { ".js": "text/javascript", ".mjs": "text/javascript", ".json": "application/json", ".wasm": "application/wasm", ".rb": "text/plain", ".html": "text/html" };
const page = `<!doctype html><script type="importmap">{"imports": {
  "@ruby/wasm-wasi/dist/browser": "/node_modules/@ruby/wasm-wasi/dist/esm/browser.js",
  "@bjorn3/browser_wasi_shim": "/node_modules/@bjorn3/browser_wasi_shim/dist/index.js",
  "tslib": "/node_modules/tslib/tslib.es6.mjs"}}</script>
<div id="out"></div>
<script type="module">
  import { createRenderer } from "/browser.js";
  const r = await createRenderer({ wasm: "/node_modules/@ruby/3.3-wasm-wasi/dist/ruby+stdlib.wasm" });
  const spec = { schema: "rbplot.spec.v1", width: 400, height: 260, axes: [{ title: "Browser", series: [{ type: "bar", x: ["a", "b"], y: [2, 3] }] }] };
  document.getElementById("out").innerHTML = r.render(spec);
  window.result = { version: r.version, png: r.render(spec, { format: "png" }).length, valid: r.validate(spec).valid };
</script>`;

const server = http.createServer(async (req, res) => {
  const path = req.url === "/" ? null : normalize(join(root, decodeURIComponent(req.url.split("?")[0])));
  if (!path) { res.writeHead(200, { "content-type": "text/html" }); return res.end(page); }
  if (!path.startsWith(root)) { res.writeHead(403); return res.end(); }
  try { const body = await readFile(path); res.writeHead(200, { "content-type": types[extname(path)] || "application/octet-stream" }); res.end(body); }
  catch { res.writeHead(404); res.end(); }
}).listen(0);
const port = server.address().port;

const browser = await chromium.launch();
const tab = await browser.newPage();
const errors = [];
tab.on("pageerror", (e) => errors.push(e.message));
await tab.goto(`http://127.0.0.1:${port}/`);
await tab.waitForFunction(() => window.result || null, null, { timeout: 120000 });
const result = await tab.evaluate(() => window.result);
assert.ok(result.png > 1000);
assert.equal(result.valid, true);
assert.match(await tab.innerHTML("#out"), /<svg[\s\S]*Browser/);
assert.deepEqual(errors, []);
await browser.close();
server.close();
console.log(`@rbplot/wasm ${result.version} in Chromium: ok`);
