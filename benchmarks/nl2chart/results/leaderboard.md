# NL-to-chart leaderboard

10 tasks (tasks.json version 1). Each answer is a chart spec; rbplot renders it and checks it. Pass rate per check, and overall (the mean of the five).

| Model | Format | Runs | valid | renders | type | data | clean | Overall |
|---|---|---|---|---|---|---|---|---|
| reference answers (baseline) | rbplot | - | 100% | 100% | 100% | 100% | 100% | 100% |
| reference answers (baseline) | vega_lite | - | 100% | 100% | 100% | 100% | 100% | 100% |

No model results are published yet. Running a model costs API credits; to add one:

```bash
ruby benchmarks/nl2chart/run.rb --ruby-llm MODEL --format rbplot > answers.jsonl
ruby benchmarks/nl2chart/run.rb --responses answers.jsonl --model MODEL --save
ruby benchmarks/nl2chart/leaderboard.rb
```

The baseline rows score the hand-written reference answers; they show the scorer works and must stay at 100%.
