// Boots the docs playground (ruby.wasm + docs/playground/rbplot.rb) in Chromium and
// renders a line chart and a map. The CDN scripts are served from node_modules.
// Run: npm install --no-save playwright@1 @ruby/wasm-wasi@2.10.1 @ruby/3.3-wasm-wasi@2.10.1
//      node test/browser/playground.test.js docs
const { chromium } = require("playwright");
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const docs = path.resolve(process.argv[2] || "docs");
// Package "exports" hide package.json, so find the package directory on the module paths.
const pkg = (name) => {
  for (const base of require.resolve.paths(name)) {
    const dir = path.join(base, name);
    if (fs.existsSync(dir)) return dir;
  }
  throw new Error(name + " is not installed");
};
const umd = path.join(pkg("@ruby/wasm-wasi"), "dist/browser.umd.js");
const wasm = path.join(pkg("@ruby/3.3-wasm-wasi"), "dist/ruby+stdlib.wasm");
const TYPES = { ".html": "text/html", ".css": "text/css", ".js": "application/javascript", ".svg": "image/svg+xml" };

(async () => {
  const browser = await chromium.launch(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {});
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));

  await page.route(/fonts\.(googleapis|gstatic)\.com/, (r) => r.abort());
  await page.route(/cdn\.jsdelivr\.net\/npm\/@ruby\/wasm-wasi@[^/]+\/dist\/browser\.umd\.js/, (r) =>
    r.fulfill({ body: fs.readFileSync(umd), contentType: "application/javascript" }));
  await page.route(/cdn\.jsdelivr\.net\/npm\/@ruby\/3\.3-wasm-wasi@[^/]+\/dist\/ruby\+stdlib\.wasm/, (r) =>
    r.fulfill({ body: fs.readFileSync(wasm), contentType: "application/wasm" }));
  // Chromium blocks fetch() from file://, so serve docs/ from a fake origin.
  await page.route("http://site.test/**", (r) => {
    const file = path.join(docs, new URL(r.request().url()).pathname);
    if (!fs.existsSync(file)) return r.fulfill({ status: 404, body: "" });
    r.fulfill({ body: fs.readFileSync(file), contentType: TYPES[path.extname(file)] || "text/plain" });
  });

  await page.goto("http://site.test/playground.html");
  await page.click("#run");
  await page.waitForFunction(() => document.querySelector("#out svg") || document.querySelector("#status.err"), null, { timeout: 180000 });
  const status = await page.textContent("#status");
  assert.match(status, /Rendered/, "first preset renders: " + status);

  await page.selectOption("#preset", "Indian states");
  await page.click("#run");
  await page.waitForFunction(
    () => /Rendered/.test(document.querySelector("#status").textContent) && document.querySelectorAll("#out svg polygon").length > 30,
    null, { timeout: 60000 });

  await page.fill("#code", "fig, ax = Rbplot.subplots\nax.plot([1, 2, 3]\n");
  await page.click("#run");
  await page.waitForSelector("#status.err", { timeout: 30000 });

  assert.deepStrictEqual(errors, [], "no page errors");
  await browser.close();
  console.log("playground: ok");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
