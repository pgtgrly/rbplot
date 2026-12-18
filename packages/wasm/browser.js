// Browser entry point (bundlers pick it through the "browser" export condition; it also
// works from an ESM CDN). Ruby is fetched once (about 8 MB, then cached by the browser).
import { DefaultRubyVM } from "@ruby/wasm-wasi/dist/browser";
import { makeRenderer, RUBY_PRELUDE } from "./core.js";
import pkg from "./package.json" with { type: "json" };

export const VERSION = pkg.version;
const RUBY_WASM = "https://cdn.jsdelivr.net/npm/@ruby/3.3-wasm-wasi@2.10.1/dist/ruby+stdlib.wasm";

/**
 * Starts Ruby and rbplot. Options: wasm (URL of ruby+stdlib.wasm, defaults to jsDelivr),
 * bundle (URL of rbplot.rb, defaults to the copy next to this file).
 */
export async function createRenderer({ wasm = RUBY_WASM, bundle } = {}) {
  const module = await WebAssembly.compileStreaming(fetch(wasm));
  const { vm } = await DefaultRubyVM(module, { consolePrint: false });
  const src = await (await fetch(bundle || new URL("./rbplot.rb", import.meta.url))).text();
  vm.eval(src);
  vm.eval(RUBY_PRELUDE);
  return makeRenderer(vm, VERSION);
}

let shared;
export async function renderSpec(spec, options) {
  shared ||= createRenderer();
  return (await shared).render(spec, options);
}
