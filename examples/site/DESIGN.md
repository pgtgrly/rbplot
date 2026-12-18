# rbplot site: design

Development notes for `examples/build_site.rb`. Not published.

## Direction contract

**THESIS.** rbplot is the chart library whose charts are drawn by the same Ruby you read beside
them. The site owns one idea: a rail system's diagram, the timetable chart (the Marey "train
graph") that Japanese railways still run on, drawn live by rbplot. It refuses the developer-tool
default (dark gradient hero, a code window, three feature cards) and the editorial default the
previous site wore (cream paper, serif display, italic accents).

**OWN-WORLD.** Tokyo station signage. Signage navy (#0e2240) carries the masthead, the route
rail and the home page's opening field; a white, slightly cool reading ground (#f7f9fb) holds
the documents. Line colours are the categorical palette and the only accents: Yamanote green
#5fae3c, Chuo orange #ef6c24, Keihin-Tohoku sky #00a0d8, Sobu yellow #f2c200, Marunouchi red
#e23b35 (also the action colour, close to Ruby's own red). Type is M PLUS 1 (display and text)
and M PLUS 1 Code, a Japanese family, self-hosted. Signature move: the route line. Navigation is
a line with stations; the current page is a filled station; guides end with the next and previous
station; a coloured band runs under the masthead like a platform sign.

**STORY.** A Ruby developer sees a real chart drawn by rbplot in the first viewport, reads the
dozen lines that drew it, copies the install command, and either tries the playground or reads a
guide. On the way down they learn it renders everywhere (SVG, PNG, PDF/A, terminal, WebGL), works
in Rails, handles Indian numbers and scripts, and is honest about misleading charts.

**FIRST VIEWPORT.** Full-width navy field. Left third: the headline "Charts in Ruby, drawn by
Ruby." at about 4.5rem, a two-line lede, the install command with Copy (primary action) and
"Try it in your browser". Right two thirds: the train diagram (12 stations, a morning of
trains in four line colours) drawn by rbplot, animated once as the trains run their paths.
Under the field, the code that drew it.

**FORM.** Ordered list position 2 of 7 (railway signage and train diagrams). seed: none
(unavailable): the impeccable engine could not be run in this environment, so the roll and the
decision page were replaced by a written derivation and a choice on audience identification and
product clarity.

**FINISH.** "unreviewed and undocumented is unfinished; this build ends with the finish review,
the verdict, DESIGN.md, and every shipping raster carrying its provenance"

## Tokens

| Token | Light | Dark |
|---|---|---|
| `--navy` (frame) | #0e2240 | #0a1830 |
| `--ground` | #f7f9fb | #0d1522 |
| `--surface` | #ffffff | #131d2d |
| `--ink` | #142033 | #e4eaf2 |
| `--ink-2` | #46556b | #a9b6c8 |
| `--rule` | #d9e0e8 | #24324a |
| `--red` (action) | #d7322c | #ff6a5e |
| line colours | green #5fae3c, orange #ef6c24, sky #00a0d8, yellow #f2c200, red #e23b35 | same |

Charts on the site use `Rbplot::Theme.from_tokens` with these values, so rbplot draws the site in
the site's own colours.
