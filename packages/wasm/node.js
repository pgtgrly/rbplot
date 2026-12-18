// Node entry point: `import { createRenderer } from "@rbplot/wasm"`.
import { readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { DefaultRubyVM } from "@ruby/wasm-wasi/dist/node";
import { makeRenderer, RUBY_PRELUDE } from "./core.js";

const require = createRequire(import.meta.url);
export const VERSION = JSON.parse(await readFile(new URL("./package.json", import.meta.url), "utf8")).version;

/** Starts Ruby (once, about a second) and returns { render, validate, version }. */
export async function createRenderer({ wasm, bundle } = {}) {
  const wasmPath = wasm || require.resolve("@ruby/3.3-wasm-wasi/dist/ruby+stdlib.wasm");
  const module = await WebAssembly.compile(await readFile(wasmPath));
  const { vm } = await DefaultRubyVM(module, { env: { RUBYOPT: "--disable-gems" } });
  vm.eval(await readFile(bundle || fileURLToPath(new URL("./rbplot.rb", import.meta.url)), "utf8"));
  vm.eval(RUBY_PRELUDE);
  return makeRenderer(vm, VERSION);
}

let shared;
/** One-call rendering with a shared renderer. */
export async function renderSpec(spec, options) {
  shared ||= createRenderer();
  return (await shared).render(spec, options);
}
