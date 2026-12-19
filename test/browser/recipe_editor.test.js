// A cookbook recipe page: "Edit and run" boots ruby.wasm (served from node_modules), runs
// the edited recipe and replaces the chart in place. Also checks site search finds it.
// Run: npm install --no-save playwright@1 @ruby/wasm-wasi@2.10.1 @ruby/3.3-wasm-wasi@2.10.1
//      node test/browser/recipe_editor.test.js docs
const { chromium } = require("playwright");
const fs = require("fs");
const path = require("path");
const assert = require("assert");

const docs = path.resolve(process.argv[2] || "docs");
const pkg = (name) => {
  for (const base of require.resolve.paths(name)) {
    const dir = path.join(base, name);
    if (fs.existsSync(dir)) return dir;
  }
  throw new Error(name + " is not installed");
};
const umd = path.join(pkg("@ruby/wasm-wasi"), "dist/browser.umd.js");
const wasm = path.join(pkg("@ruby/3.3-wasm-wasi"), "dist/ruby+stdlib.wasm");
const TYPES = { ".html": "text/html", ".css": "text/css", ".js": "application/javascript", ".svg": "image/svg+xml", ".json": "application/json", ".png": "image/png" };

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
  await page.route("http://site.test/**", (r) => {
    const rel = decodeURIComponent(new URL(r.request().url()).pathname).replace(/^\//, "") || "index.html";
    const file = path.join(docs, rel);
    if (!file.startsWith(docs) || !fs.existsSync(file)) return r.fulfill({ status: 404, body: "" });
    r.fulfill({ body: fs.readFileSync(file), contentType: TYPES[path.extname(file)] || "application/octet-stream" });
  });

  await page.goto("http://site.test/cookbook/waterfall.html");
  const editor = page.locator("[data-recipe-code]");
  assert.ok(await editor.isHidden(), "the editor starts hidden");
  await page.click("[data-recipe-edit]");
  assert.ok(await editor.isVisible(), "Edit shows the editor");
  const code = (await editor.inputValue()).replace(/ax\.title = "[^"]*"/, 'ax.title = "Edited in the browser"');
  await editor.fill(code.includes("Edited in the browser") ? code : code.replace(/\nfig\s*$/, '\nax.title = "Edited in the browser"\nfig'));
  await page.click("[data-recipe-edit]");
  await page.waitForFunction(() => /Rendered in/.test(document.querySelector("[data-recipe-status]").textContent), null, { timeout: 180000 });
  const svg = await page.locator("[data-recipe-out] svg").innerHTML();
  assert.match(svg, /Edited in the browser/, "the chart was redrawn from the edited code");

  await page.keyboard.press("Escape");
  await page.locator("body").click();
  await page.keyboard.press("/");
  await page.keyboard.type("sankey");
  await page.waitForSelector("#search ol a");
  const first = await page.locator("#search ol a").first().getAttribute("href");
  assert.match(first, /cookbook\/sankey\.html$/, "search finds the recipe");

  assert.deepStrictEqual(errors, [], "no page errors");
  console.log("recipe editor and search: ok");
  await browser.close();
})().catch((e) => { console.error(e); process.exit(1); });
