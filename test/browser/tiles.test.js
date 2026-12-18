// Map tiles in the WebGL widget follow zoom and pan. Run after build_fixtures.rb:
//   node test/browser/tiles.test.js tmp/browser
const { chromium } = require("playwright");
const path = require("path");
const assert = require("assert");

const dir = path.resolve(process.argv[2] || "tmp/browser");

(async () => {
  const browser = await chromium.launch(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {});
  const page = await browser.newPage({ viewport: { width: 900, height: 700 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await page.route("http://127.0.0.1:9/**", (route) => route.abort());
  await page.goto("file://" + path.join(dir, "tiles.html"));
  await page.waitForFunction(() => document.querySelector(".rp-gl[data-renderer]"));
  const tiles = () => page.evaluate(() => Array.from(document.querySelectorAll(".rp-tiles image")).map((im) => {
    const m = (im.getAttribute("xlink:href") || im.getAttribute("href")).match(/\/(\d+)\/(\d+)\/(\d+)\.png$/);
    return { z: +m[1], x: +m[2], y: +m[3], left: parseFloat(im.getAttribute("x")), width: parseFloat(im.getAttribute("width")) };
  }));

  const before = await tiles();
  assert.ok(before.length > 0, "static tiles are in the SVG");
  const z0 = before[0].z;
  assert.ok(before.every((t) => t.z === z0), "one zoom level");

  // Zoom in with the wheel: tiles switch to a deeper zoom level.
  const box = await (await page.$("svg.rp-over")).boundingBox();
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  for (let i = 0; i < 6; i++) await page.mouse.wheel(0, -240);
  await page.waitForTimeout(200);
  const zoomed = await tiles();
  assert.ok(zoomed.length > 0);
  assert.ok(zoomed[0].z > z0, `zoom level rose from ${z0} to ${zoomed[0].z}`);
  assert.ok(zoomed.every((t) => t.z === zoomed[0].z), "old tiles were dropped");
  const series = await page.evaluate(() => Array.from(document.querySelectorAll(".rp-series")).filter((g) => g.querySelector(".rp-tiles")).map((g) => g.getAttribute("transform")));
  assert.ok(series.every((t) => !t), "the tile group is re-laid out, not stretched");

  // Pan: the same tiles move with the drag.
  const first = zoomed[0];
  await page.mouse.move(box.x + box.width / 2, box.y + box.height / 2);
  await page.mouse.down();
  await page.mouse.move(box.x + box.width / 2 + 60, box.y + box.height / 2, { steps: 4 });
  await page.mouse.up();
  await page.waitForTimeout(100);
  const panned = (await tiles()).find((t) => t.x === first.x && t.y === first.y && t.z === first.z);
  assert.ok(panned && panned.left > first.left, "tiles follow the pan");

  // Reset returns to the original tiles.
  await page.focus(".rp-gl");
  await page.keyboard.press("0");
  await page.waitForTimeout(100);
  assert.strictEqual((await tiles())[0].z, z0);
  assert.match(await page.textContent(".rp-gl"), /Test tiles/, "attribution is shown");

  assert.deepStrictEqual(errors, [], "no page errors");
  await browser.close();
  console.log("map tiles: ok");
})().catch((e) => { console.error(e); process.exit(1); });
