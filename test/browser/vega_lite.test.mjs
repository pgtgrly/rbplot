// Compiles and renders every rbplot Vega-Lite export with the official libraries.
// Run: ruby test/browser/build_fixtures.rb tmp/browser && node test/browser/vega_lite.test.mjs tmp/browser
import * as vl from "vega-lite";
import * as vega from "vega";
import fs from "fs";
import path from "path";

const dir = path.resolve(process.argv[2] || "tmp/browser");
const specs = JSON.parse(fs.readFileSync(path.join(dir, "vega_lite_exports.json"), "utf8"));
let failed = 0;
for (const [name, spec] of Object.entries(specs)) {
  try {
    const view = new vega.View(vega.parse(vl.compile(spec).spec), { renderer: "none" });
    const svg = await view.toSVG();
    if (!svg.includes("<svg")) throw new Error("no SVG");
    console.log("ok", name);
  } catch (e) {
    failed++;
    console.log("FAIL", name, e.message);
  }
}
if (failed) process.exit(1);
console.log("vega-lite exports: all compiled and rendered");
