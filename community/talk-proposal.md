# Talk proposal

**Title:** Charts without JavaScript: plotting in pure Ruby, from Rails views to PDF/A

**Format:** 30 minutes, with live demos.

## Abstract

Ruby teams draw charts by shipping JSON to a JavaScript library, or by shelling out to Python.
Both work, and both leave the chart outside the code that owns the data: it cannot be tested
like the rest of the app, cached with the view, attached to an email, or archived in a report.

rbplot is a plotting library written in Ruby: one figure renders to SVG, PNG, PDF (including
PDF/A and accessible tagged PDF), interactive HTML and WebGL, and Hindi or Arabic labels shape
correctly through HarfBuzz. This talk shows what it takes to do that well in Ruby: tick
placement that reads like a designer chose it, text measurement without a browser, a WebGL
widget that streams a million points over Turbo, and a chart spec that language models can
write, critique and fix without ever seeing pixels.

## Outline

1. Why charts belong next to the data (3 min): the round trip through JSON and JavaScript, and
   what it costs in tests, caching and email.
2. Good defaults are most of the work (7 min): ticks, number formats (lakh and crore,
   fiscal quarters), direct labels, colour that survives colour-vision deficiency.
3. One figure, every output (7 min): the backend interface; rendering PDF/A-2b that passes
   veraPDF; shaping Devanagari with HarfBuzz via Fiddle and no compiler.
4. Scale (6 min): datashading a million rows, pushing aggregation into SQL, a C accelerator
   that is bit-for-bit identical to the Ruby code, live charts over Turbo Streams.
5. Charts for agents (5 min): a JSON chart spec with a schema, an MCP server, and a critique
   that catches misleading charts before a person sees them.
6. What is next (2 min).

## Why this talk

Most Ruby developers draw charts weekly and assume Ruby cannot do it natively. The talk is
practical (every demo is a few lines of Ruby that attendees can paste), and it covers
techniques that apply beyond charts: testing visual output with golden images, fuzzing parsers
with ruzzy, and shipping a C extension that cannot change results.

## Speaker notes for reviewers

The library, its docs and a ruby.wasm playground are at https://pranavgarg.in/rbplot/. The demos
run offline.
