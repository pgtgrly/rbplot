# Chart Arena

The same 18 chart tasks drawn by several plotting libraries, each with its defaults, then
compared on things anyone can check in the files, by a blind model judge, and by blind
human votes.

```bash
ruby benchmarks/arena/run.rb                       # tasks, every available adapter, scores, blind-vote data
ARENA_PYTHON=.venv/bin/python ruby benchmarks/arena/run.rb
ruby benchmarks/arena/run.rb --only rbplot,matplotlib
ruby benchmarks/arena/judge.rb                     # dry run: the plan and a cost estimate
ruby benchmarks/arena/judge.rb --yes --max-tasks 3 # blind judging by Claude (API credits)
```

| File | What it does |
|---|---|
| `make_tasks.rb` | Writes `tasks.json` (seeded, so it is the same everywhere). `run.rb` makes it when missing. |
| `adapters/` | One adapter per library: rbplot, matplotlib, Vega-Lite (through vl-convert). |
| `run.rb` | Runs every adapter that can run here, checks its output against the contract, then `score.rb` and `blind.rb`. |
| `score.rb` | Objective checks: render time, SVG size, deterministic output, title as real text, accessible name, description, dark mode, responsive viewBox, and a Critic lint for libraries that expose a spec. Writes `results/objective.{json,md}`. |
| `judge.rb` | Optional blind judging by Claude. Writes `results/judge.{json,md}`. |
| `blind.rb` | Data for blind voting on the site. Writes `results/pairs.json`, `results/pairs-reveal.json` and `results/blind/*.png`. |

Outputs go to `out/<library>/` and `results/` (both ignored by git). The monthly
`arena` workflow runs everything and uploads both folders as an artifact.

The tasks use made-up data with international names (stores in Lisbon, Osaka, Nairobi,
Toronto, São Paulo and Melbourne; regions, couriers, products). They cover bars near a
maximum, long category labels, negative values, dates, gaps in a series, 20,000 and 60,480
points, log scales, stacks, groups, a pie, a heatmap and box plots.

## Adding a library: the adapter contract

An adapter is any program that takes two arguments, the task file and an output folder:

```bash
ADAPTER tasks.json OUTDIR
```

and draws every task with the library's **defaults** (what a typical program would get),
writing into `OUTDIR`:

| File | Content |
|---|---|
| `<id>.svg` | The chart as SVG (required: the objective checks read it) |
| `<id>.png` | The chart as PNG (required: the judge and the blind vote show it) |
| `meta.json` | `{"library": "name", "version": "1.2.3", "tasks": {"<id>": {"render_ms": 12.3, "deterministic": true}}}` |
| `<id>.spec.json` / `<id>.vl.json` | Optional: an rbplot Chart Spec or Vega-Lite spec, linted by score.rb |

- `render_ms`: median of three in-process renders of the task to SVG, in milliseconds,
  without interpreter start-up.
- `deterministic`: whether those three renders gave identical bytes.
- Exit with status 0. Anything printed goes to `out/<name>/log.txt`.

`tasks.json` is `{"version": 1, "tasks": [...]}`; each task has `id`, `kind`, `title`,
usually `xlabel` / `ylabel`, and data fields that depend on `kind`:

| kind | data |
|---|---|
| `bar`, `barh` | `x` (categories), `y` (values) |
| `line`, `area`, `scatter`, `scatter_log` | `x`, `y` (`null` marks a missing value; ISO dates as strings; `x_is_seconds` for plain numbers) |
| `multi_line` | `x` (dates), `series` (`{name: [values]}`) |
| `hist` | `values` |
| `stacked_bar`, `grouped_bar` | `categories`, `series` (`{name: [values]}`) |
| `pie` | `labels`, `values` |
| `heatmap` | `xlabels`, `ylabels`, `z` (rows of values) |
| `boxplot` | `labels`, `groups` (one list of values per label) |

To join, either drop `NAME_adapter.rb`, `NAME_adapter.py` or an executable `NAME_adapter.*`
into `adapters/`, or pass it on the command line:

```bash
ruby benchmarks/arena/run.rb --adapter plotly="node path/to/plotly_adapter.mjs"
```

Python adapters run with `$ARENA_PYTHON`, else the first of `python3` / `python` that can
import the modules on the adapter's `# arena-requires: ...` line; when none can, the adapter
is skipped with a note (shown in the output and in `results/run.json`). `run.rb` reports an
adapter as `incomplete` when files or `meta.json` fields are missing.

## Blind judging (`judge.rb`)

For each task, the PNGs from every library are shuffled (seeded per task), labelled A, B,
C..., stripped of PNG text chunks, and sent to Claude (default `claude-opus-5-5`) with a
brief of the task and its data. The judge never sees library or file names. It scores each
chart 1-10 on readability, labelling, honesty (scales, baselines, missing data), aesthetics
and overall, with a one-sentence note, and names the best chart; the labels are mapped back
afterwards. Replies use structured JSON output; refusals and cut-off replies are recorded,
not retried.

- Without `--yes` nothing is sent: it prints the number of requests and an estimate of
  tokens and cost.
- `--max-tasks N`, `--only bar,pie`, `--model`, `--effort`, `--seed`.
- Needs the `anthropic` gem and credentials it can find (`ant auth login`, or
  `ANTHROPIC_API_KEY`). Without either it prints how to run it and exits 0.

`results/judge.json` has, per task, the label order, each library's scores and note, and the
pick; `summary` has the mean per library per criterion and the number of tasks each library
won. `results/judge.md` is the same as tables.

A model judge has its own taste and can recognise a library's house style, so read the
scores as one opinion next to the objective checks and the human votes.

## Blind voting data (`blind.rb`)

`results/pairs.json`:

```json
{
  "format": "rbplot-arena-pairs/1",
  "generated_at": "2026-12-19T06:42:38Z",
  "seed": 20261218,
  "reveal": "pairs-reveal.json",
  "libraries": 3,
  "tasks": [
    {
      "task": "bar",
      "title": "Orders by day of week",
      "kind": "bar",
      "brief": "Bar chart titled \"Orders by day of week\". ... Data (category: value): Mon: 61, ...",
      "entries": [
        { "id": "fa1007afb1d2", "png": "blind/fa1007afb1d2.png", "width": 720, "height": 450 }
      ],
      "pairs": [["fa1007afb1d2", "990d1de68a5c"], ["82faeeddb568", "fa1007afb1d2"]]
    }
  ]
}
```

- `entries`: one per library that drew the task, in a seeded random order. `png` is relative
  to the results folder. Ids are random for each run, so they can't be derived from library
  names; the PNGs are renamed copies with text, time and EXIF chunks removed.
- `pairs`: every pair of entries for the task, each in a random left/right order.
- `pairs-reveal.json`: `{"format": ..., "ids": {"<id>": {"library": "rbplot", "version": "0.7.0", "task": "bar"}}}`.
  Load it only after a vote.

Images keep their native size, which differs between libraries; show both charts of a pair
in boxes of the same size. A static page can't hide the reveal file from a determined
visitor, so treat static votes as informal; count votes on a server to publish results.
