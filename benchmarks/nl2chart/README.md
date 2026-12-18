# NL-to-chart benchmark

Ten tasks that ask for a chart in plain language, each with inline data and
machine-checkable expectations (chart type, category labels, aggregated values,
point counts). Answers can be rbplot Chart Specs or Vega-Lite specs; both are
rendered by rbplot and scored the same way:

| Check   | Passes when |
|---------|-------------|
| valid   | the spec is accepted |
| renders | it renders to SVG |
| type    | the chart type is one the task expects |
| data    | labels, aggregated values and counts match |
| clean   | `fig.critique` reports no errors |

```bash
ruby benchmarks/nl2chart/run.rb --reference rbplot        # self-test, must be 100%
ruby benchmarks/nl2chart/run.rb --reference vega_lite     # self-test, must be 100%
ruby benchmarks/nl2chart/run.rb --ruby-llm claude-sonnet-5-5 --format rbplot > rbplot.jsonl
ruby benchmarks/nl2chart/run.rb --ruby-llm claude-sonnet-5-5 --format vega_lite > vl.jsonl
ruby benchmarks/nl2chart/run.rb --responses rbplot.jsonl
```

No model results are published yet; running a model costs API credits. The
reference answers show the scorer works and CI keeps them at 100%.
