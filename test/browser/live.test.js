// Live WebGL charts: points appended by event, by API and by a Turbo Stream action.
// Run after build_fixtures.rb:  node test/browser/live.test.js tmp/browser
const { chromium } = require("playwright");
const path = require("path");
const assert = require("assert");

const dir = path.resolve(process.argv[2] || "tmp/browser");

(async () => {
  const browser = await chromium.launch(process.env.CHROMIUM_PATH ? { executablePath: process.env.CHROMIUM_PATH } : {});
  const page = await browser.newPage({ viewport: { width: 900, height: 500 } });
  const errors = [];
  page.on("pageerror", (e) => errors.push(e.message));
  await page.goto("file://" + path.join(dir, "live.html"));
  await page.waitForFunction(() => document.querySelector(".rp-gl[data-renderer]"));
  const state = () => page.evaluate(() => {
    const a = document.querySelector(".rp-gl").rbplot.areas[0];
    const L = a.layers[0];
    return { n: L.n, cur: a.cur.slice(), follow: a.follow, last: L.xyArr[2 * L.n - 2] + a.origin[0] };
  });
  const t0 = Date.UTC(2026, 0, 1, 12) / 1000;
  let s = await state();
  assert.strictEqual(s.n, 60);

  // A DOM event appends and the 60 s window follows the newest point.
  await page.evaluate((t0) => {
    document.dispatchEvent(new CustomEvent("rbplot:append", { detail: { stream: "metrics", series: "load", x: [t0 + 60, t0 + 61, t0 + 62], y: [3, 4, 5] } }));
  }, t0);
  s = await state();
  assert.strictEqual(s.n, 63);
  assert.ok(Math.abs(s.cur[1] - (t0 + 62)) < 1e-3 && Math.abs(s.cur[0] - (t0 + 2)) < 1e-3, "window follows: " + s.cur);
  assert.ok(s.cur[3] > 5, "y refits to the new maximum: " + s.cur);

  // Events for another stream are ignored.
  await page.evaluate(() => document.dispatchEvent(new CustomEvent("rbplot:append", { detail: { stream: "other", x: [1], y: [1] } })));
  assert.strictEqual((await state()).n, 63);

  // Zooming by hand pauses following; reset resumes it.
  const box = await (await page.$("svg.rp-over")).boundingBox();
  await page.mouse.move(box.x + box.width * 0.5, box.y + box.height * 0.5);
  await page.mouse.wheel(0, -300);
  const zoomed = (await state()).cur;
  await page.evaluate((t0) => document.querySelector(".rp-gl").rbplot.append({ series: 0, x: [t0 + 63], y: [1] }), t0);
  s = await state();
  assert.strictEqual(s.follow, false);
  assert.deepStrictEqual(s.cur, zoomed, "view stays where the reader put it");
  await page.click(".rp-gl-reset");
  s = await state();
  assert.ok(s.follow && Math.abs(s.cur[1] - (t0 + 63)) < 1e-3, "reset returns to the live window");

  // max_points: 500 drops the oldest.
  await page.evaluate((t0) => {
    const xs = [], ys = [];
    for (let i = 0; i < 600; i++) { xs.push(t0 + 100 + i); ys.push(Math.cos(i / 9)); }
    document.querySelector(".rp-gl").rbplot.append({ series: "load", x: xs, y: ys });
  }, t0);
  s = await state();
  assert.strictEqual(s.n, 500);
  assert.ok(Math.abs(s.last - (t0 + 699)) < 1e-3);

  // Turbo Streams: the rbplot_append action dispatches the payload.
  await page.evaluate(() => {
    window.Turbo = { StreamActions: {} };
    document.dispatchEvent(new Event("turbo:load"));
  });
  await page.evaluate((t0) => {
    const el = document.createElement("turbo-stream");
    el.setAttribute("action", "rbplot_append");
    el.setAttribute("target", "metrics");
    const tpl = document.createElement("template");
    tpl.innerHTML = JSON.stringify({ series: "load", x: [t0 + 700], y: [9] });
    el.appendChild(tpl);
    el.templateContent = tpl.content;
    window.Turbo.StreamActions.rbplot_append.call(el);
  }, t0);
  s = await state();
  assert.ok(Math.abs(s.last - (t0 + 700)) < 1e-3, "turbo stream appended");

  assert.deepStrictEqual(errors, [], "no page errors");
  await browser.close();
  console.log("live charts: ok");
})().catch((e) => { console.error(e); process.exit(1); });
