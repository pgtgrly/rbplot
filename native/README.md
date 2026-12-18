# rbplot-native

Optional C accelerator for [rbplot](https://pranavgarg.in/rbplot/). Add it next to rbplot
and it is used automatically:

```ruby
gem "rbplot"
gem "rbplot-native"   # needs a C compiler at install time
```

It replaces rbplot's hottest Ruby loops with C. Same pictures, faster:

| Benchmark (`benchmarks/native.rb`) | Ruby | native | speed-up |
|---|---:|---:|---:|
| datashade 1M points (PNG) | 1.06 s | 0.22 s | 4.9x |
| scatter 100k points (PNG) | 0.85 s | 0.20 s | 4.3x |
| line 1M points, LTTB (SVG) | 1.41 s | 0.60 s | 2.4x |
| line 1M points, M4 (SVG) | 1.39 s | 0.66 s | 2.1x |
| KDE of 200k values (SVG) | 1.25 s | 0.19 s | 6.7x |
| network, 300 nodes (SVG) | 2.91 s | 0.14 s | 21x |

Accelerated: LTTB and M4 downsampling, the dense-scatter rasterizer, datashade binning,
spreading and shading, Gaussian KDE, the force-directed network layout, and the statistics
behind chart descriptions (alt text).

**Identical output.** Each function repeats the Ruby arithmetic in the same order (Ruby's
compensated `Array#sum` included) and is compiled without FMA contraction. CI runs rbplot's
whole test suite, golden images included, against the extension, plus equivalence tests on
random data. Anything it does not handle (non-numeric data, log axes) falls back to Ruby.

Turn it off with `RBPLOT_NATIVE=0`, or for a block with `Rbplot::Native.disable { ... }`.
`Rbplot.native?` tells you whether it is active.

Development, from the rbplot repository:

```sh
rake native:compile   # builds native/lib/rbplot_native/rbplot_native.so
rake test:native      # whole suite with the extension loaded
RUBYLIB=native/lib ruby -Ilib benchmarks/native.rb
```
