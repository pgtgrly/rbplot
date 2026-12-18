// Browser checks for fig.to_webgl_html: GPU drawing, zoom with live axes, pan, box zoom,
// nearest-point tooltips and z-order. Run after build_fixtures.rb:
//   node test/browser/webgl.test.js tmp/browser
const { chromium } = require("playwright");
const path = require("path");
const assert = require("assert");

const dir = path.resolve(process.argv[2] || "tmp/browser");

(async () => {
  const opts = process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {};
  const browser = await chromium.launch(opts);
  const page = await browser.newPage({ viewport: { width: 1100, height: 800 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  page.on("console", (m) => { if (m.type() === "error") errors.push(m.text()); });
  await page.goto("file://" + path.join(dir, "webgl.html"));
  await page.waitForFunction(() => document.querySelector(".rp-gl[data-renderer]"));
  const renderer = await page.getAttribute(".rp-gl", "data-renderer");
  assert.ok(["webgl2", "canvas2d"].includes(renderer), "renderer: " + renderer);

  // Pixels reach the canvas: the dense area is mostly covered.
  const inked = await page.evaluate(() => {
    document.querySelector(".rp-gl").rbplot.render(); // read back in the same task as the draw
    const c = document.querySelectorAll(".rp-gl canvas")[0];
    const tmp = document.createElement("canvas");
    tmp.width = c.width; tmp.height = c.height;
    const ctx = tmp.getContext("2d");
    ctx.drawImage(c, 0, 0);
    const d = ctx.getImageData(0, 0, tmp.width, tmp.height).data;
    let n = 0;
    for (let i = 3; i < d.length; i += 4) if (d[i] > 0) n++;
    return n / (d.length / 4);
  });
  assert.ok(inked > 0.15, "canvas has ink: " + inked);

  const ticks = (cls, ai) => page.$$eval(
    `svg.rp-over .${cls}-live[data-area="${ai}"] text, svg.rp-over .${cls}[data-area="${ai}"]:not([style*="none"]) text`,
    (ts) => ts.map((t) => t.textContent));
  const before = await ticks("rp-xaxis", 0);
  const over = await (await page.$("svg.rp-over")).boundingBox();
  const area0 = await page.evaluate(() => document.querySelector(".rp-gl").rbplot.areas[0].cur.slice());

  // Wheel zoom re-ticks both axes.
  await page.mouse.move(over.x + over.width * 0.25, over.y + over.height * 0.25);
  for (let i = 0; i < 5; i++) await page.mouse.wheel(0, -250);
  await page.waitForTimeout(150);
  const afterX = await ticks("rp-xaxis", 0), afterY = await ticks("rp-yaxis", 0);
  assert.notDeepStrictEqual(afterX, before, "x ticks change on zoom");
  assert.ok(afterY.length >= 2, "y ticks redrawn: " + afterY);
  const zoomed = await page.evaluate(() => document.querySelector(".rp-gl").rbplot.areas[0].cur.slice());
  assert.ok(zoomed[1] - zoomed[0] < (area0[1] - area0[0]) * 0.5, "view narrowed");
  assert.ok(await page.isVisible(".rp-gl-reset"), "reset button shown");

  // Drag pans.
  await page.mouse.move(over.x + over.width * 0.25, over.y + over.height * 0.3);
  await page.mouse.down();
  await page.mouse.move(over.x + over.width * 0.2, over.y + over.height * 0.3, { steps: 4 });
  await page.mouse.up();
  const panned = await page.evaluate(() => document.querySelector(".rp-gl").rbplot.areas[0].cur.slice());
  assert.ok(panned[0] > zoomed[0], "drag pans right in data");

  // Reset, then hover over dense data shows the nearest point.
  await page.click(".rp-gl-reset");
  await page.evaluate(() => document.querySelector(".rp-gl").rbplot.zoom(0, [1.4, 1.8, 1.0, 2.6]));
  const a0 = await page.evaluate(() => { const a = document.querySelector(".rp-gl").rbplot.areas[0]; return { x: a.x, y: a.y, w: a.width, h: a.height }; });
  const k = over.width / 1000;
  await page.mouse.move(over.x + (a0.x + a0.w * 0.5) * k, over.y + (a0.y + a0.h * 0.5) * k);
  await page.waitForTimeout(100);
  const tip = await page.$eval(".rp-gl-tip", (e) => e.style.display + "|" + e.textContent);
  assert.match(tip, /^block\|dense: /, "tooltip: " + tip);

  // Bars drawn before the line sit under the canvas; the line's legend stays above.
  assert.ok(await page.$('svg.rp-under .rp-series[data-area="1"] rect'), "bars in the under layer");
  // Box zoom on the log axis keeps decade labels sensible.
  await page.evaluate(() => document.querySelector(".rp-gl").rbplot.zoom(2, [100, 3000, 0, 3]));
  const logTicks = await ticks("rp-yaxis", 2);
  assert.ok(logTicks.includes("10") && logTicks.includes("1,000"), "log ticks: " + logTicks);
  await page.evaluate(() => document.querySelector(".rp-gl").rbplot.zoom(3, [1704067200, 1709251200, -1, 1]));
  const dateTicks = await ticks("rp-xaxis", 3);
  assert.ok(dateTicks.some((t) => /Jan|Feb/.test(t)), "date ticks: " + dateTicks);

  assert.deepStrictEqual(errors, [], "no page errors");
  await browser.close();
  console.log("webgl widget: ok (" + renderer + ")");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
