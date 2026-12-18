# @rbplot/wasm

Render [rbplot](https://pranavgarg.in/rbplot/) Chart Spec JSON in the browser or in Node.
It is the real rbplot, running on Ruby compiled to WebAssembly
([ruby.wasm](https://github.com/ruby/ruby.wasm)): the same SVG, PNG, PDF and interactive
HTML your Rails app produces, with no server round trip.

```sh
npm install @rbplot/wasm
```

```js
import { createRenderer } from "@rbplot/wasm";

const rbplot = await createRenderer();      // starts Ruby once (about a second)
const svg = rbplot.render({
  schema: "rbplot.spec.v1",
  axes: [{ title: "Signups", series: [{ type: "line", x: [1, 2, 3, 4], y: [3, 5, 4, 8] }] }]
});
document.querySelector("#chart").innerHTML = svg;
```

`render(spec, { format, scale, theme })` takes a spec object or JSON string:

| format | returns |
|---|---|
| `"svg"` (default) | SVG string |
| `"html"` | interactive SVG widget (tooltips, zoom, data table) |
| `"webgl"` | WebGL widget for large data |
| `"png"`, `"pdf"` | `Uint8Array` |
| `"spec"` | the normalized spec |
| `"audit"`, `"describe"` | JSON: the chart critique, or a statistical summary |

`validate(spec)` returns `{ valid, errors }` without rendering. `renderSpec(spec, options)`
does both steps with a shared renderer.

In the browser, Ruby itself (about 8 MB, cached afterwards) is fetched from jsDelivr by
default; pass `createRenderer({ wasm: "/assets/ruby+stdlib.wasm" })` to serve it yourself,
for example under a strict Content-Security-Policy. Specs come from `fig.to_spec` in Ruby,
from `rbplot render`, or from an LLM using rbplot's MCP tools; the schema is at
https://pranavgarg.in/rbplot/schemas/spec.v1.json.

The package version matches the rbplot gem it bundles. MIT licensed.
