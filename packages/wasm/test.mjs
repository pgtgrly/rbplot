// node test.mjs: renders specs through the real ruby.wasm VM.
import assert from "node:assert/strict";
import { createRenderer, renderSpec, VERSION } from "./node.js";

const spec = {
  schema: "rbplot.spec.v1", width: 480, height: 300,
  axes: [{ title: "Signups", series: [{ type: "line", x: [1, 2, 3, 4], y: [3, 5, 4, 8], label: "Web" }] }]
};

const t0 = Date.now();
const r = await createRenderer();
const boot = Date.now() - t0;
assert.equal(r.version, VERSION);

const svg = r.render(spec);
assert.match(svg, /^<svg/);
assert.match(svg, /Signups/);

const png = r.render(spec, { format: "png", scale: 2 });
assert.ok(png instanceof Uint8Array);
assert.deepEqual([...png.slice(1, 4)], [80, 78, 71], "PNG signature");

const pdf = r.render(JSON.stringify(spec), { format: "pdf" });
assert.equal(new TextDecoder().decode(pdf.slice(0, 5)), "%PDF-");

assert.match(r.render(spec, { format: "webgl" }), /rp-gl/);
assert.match(r.render(spec, { format: "html" }), /<svg/);
assert.match(r.render(spec, { format: "svg", theme: "dark" }), /<svg/);
const audit = JSON.parse(r.render(spec, { format: "audit" }));
assert.ok("score" in audit);
assert.ok(JSON.parse(r.render(spec, { format: "describe" })));
assert.equal(JSON.parse(r.render(spec, { format: "spec" })).schema, "rbplot.spec.v1");

assert.deepEqual(r.validate(spec), { valid: true, errors: [] });
const bad = r.validate({ schema: "rbplot.spec.v1", axes: [{ series: [{ type: "lnie", x: [1], y: [1] }] }] });
assert.equal(bad.valid, false);
assert.ok(bad.errors.length > 0);
assert.throws(() => r.render(spec, { format: "gif" }), /format must be one of/);

const maps = await renderSpec({ schema: "rbplot.spec.v1", axes: [{ series: [{ type: "choropleth", values: { India: 3, Brazil: 2 } }] }] });
assert.match(maps, /<path|<polygon/);

console.log(`@rbplot/wasm ${VERSION}: ok (boot ${boot} ms)`);
