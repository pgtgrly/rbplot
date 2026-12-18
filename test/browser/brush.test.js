// Linked brushing between WebGL charts. Run after build_fixtures.rb:
//   node test/browser/brush.test.js tmp/browser
const { chromium } = require("playwright");
const path = require("path");
const assert = require("assert");

const dir = path.resolve(process.argv[2] || "tmp/browser");

(async () => {
  const browser = await chromium.launch(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {});
  const page = await browser.newPage({ viewport: { width: 1200, height: 600 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await page.goto("file://" + path.join(dir, "brush.html"));
  await page.waitForFunction(() => document.querySelectorAll(".rp-gl[data-renderer]").length === 2);
  const selected = (i) => page.evaluate((i) => document.querySelectorAll(".rp-gl")[i].rbplot.selected(), i);

  // Ctrl-drag a box in the first chart.
  const svg = await page.$$("svg.rp-over");
  const box = await svg[0].boundingBox();
  await page.keyboard.down("Control");
  await page.mouse.move(box.x + box.width * 0.3, box.y + box.height * 0.3);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width * 0.6, box.y + box.height * 0.75, { steps: 5 });
  await page.mouse.up();
  await page.keyboard.up("Control");
  const a = await selected(0), b = await selected(1);
  assert.ok(a && a.length > 50, "rows selected: " + (a && a.length));
  assert.deepStrictEqual(b.slice().sort((p, q) => p - q), a.slice().sort((p, q) => p - q), "the linked chart highlights the same rows");
  const view = await page.evaluate(() => document.querySelectorAll(".rp-gl")[0].rbplot.areas[0].cur.slice());
  const base = await page.evaluate(() => document.querySelectorAll(".rp-gl")[0].rbplot.areas[0].base.slice());
  assert.deepStrictEqual(view, base, "selecting does not zoom");
  assert.match(await page.textContent(".rp-gl-read"), /selected/);

  // Escape clears both.
  await page.focus(".rp-gl");
  await page.keyboard.press("Escape");
  assert.strictEqual(await selected(0), null);
  assert.strictEqual(await selected(1), null);

  // API selection in the second chart reaches the first.
  const n = await page.evaluate(() => document.querySelectorAll(".rp-gl")[1].rbplot.select(0, [2, -10], [4, 10]));
  assert.ok(n > 100);
  assert.strictEqual((await selected(0)).length, n);

  assert.deepStrictEqual(errors, [], "no page errors");
  await browser.close();
  console.log("linked brushing: ok");
})().catch((e) => { console.error(e); process.exit(1); });
