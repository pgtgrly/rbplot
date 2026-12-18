// Browser checks for the interactive HTML widget (zoom re-ticking, linked zoom,
// tooltips, links). Run: ruby test/browser/build_fixtures.rb tmp/browser && node test/browser/interactive.test.js tmp/browser
const { chromium } = require("playwright");
const path = require("path");
const assert = require("assert");

const dir = path.resolve(process.argv[2] || "tmp/browser");

(async () => {
  const browser = await chromium.launch(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {});
  const page = await browser.newPage({ viewport: { width: 900, height: 500 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));

  await page.goto("file://" + path.join(dir, "zoom.html"));
  const svg = await page.$("svg");
  const box = await svg.boundingBox();
  const drag = async (from, to, b = box) => {
    await page.mouse.move(b.x + b.width * from, b.y + b.height * 0.5);
    await page.mouse.down();
    await page.mouse.move(b.x + b.width * to, b.y + b.height * 0.5, { steps: 6 });
    await page.mouse.up();
    await page.waitForTimeout(100);
  };

  const before = await page.$$eval(".rp-xaxis text", (ts) => ts.map((t) => t.textContent));
  await drag(0.2, 0.4);
  const after = await page.$$eval(".rp-xaxis-live text", (ts) => ts.map((t) => t.textContent));
  assert.ok(after.length >= 3, "zoom draws new ticks: " + after);
  assert.notDeepStrictEqual(after, before.slice(0, after.length), "ticks change after zoom");
  assert.ok(after.every((l) => /^[A-Z][a-z]{2} \d+$/.test(l)), "zoomed date ticks are day labels: " + after);
  const fontSize = await page.$eval(".rp-xaxis-live text", (t) => getComputedStyle(t).fontSize);
  assert.ok(parseFloat(fontSize) < 20, "tick text keeps its size");

  const reset = await page.$(".rp-reset");
  assert.ok(await reset.isVisible(), "reset button appears");
  await reset.click();
  assert.strictEqual(await page.$$eval(".rp-xaxis-live", (g) => g.length), 0, "reset removes live ticks");

  const nonces = await page.$$eval("script[nonce], style[nonce]", (els) => els.map((e) => e.nonce || e.getAttribute("nonce")));
  assert.ok(nonces.length >= 2, "CSP nonce on inline style and script");

  await page.goto("file://" + path.join(dir, "linked.html"));
  const svgs = await page.$$("svg");
  await drag(0.3, 0.6, await svgs[0].boundingBox());
  const live = await page.$$eval(".rp-xaxis-live", (gs) => gs.map((g) => g.textContent));
  assert.strictEqual(live.length, 2, "linked chart zooms too");
  assert.strictEqual(live[0], live[1], "linked charts share the range");

  assert.deepStrictEqual(errors, [], "no page errors");
  await browser.close();
  console.log("interactive widget: all browser checks passed");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
