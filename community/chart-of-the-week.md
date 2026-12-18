# Chart of the week

A short weekly post: one chart, the question it answers, the twenty lines of Ruby that draw it,
and one thing about charts worth knowing. Each comes from the cookbook (examples/cookbook), so
the code is tested.

**Where:** the blog on pranavgarg.in, cross-posted to Ruby Weekly's submission form, the Ruby
subreddit and Mastodon (#ruby). Keep each post under 300 words.

**Format:**

1. The chart (PNG at 2x, with alt text from `fig.describe`).
2. One sentence on the question it answers.
3. The code.
4. "Worth knowing": one design or data point (why direct labels beat legends, why a log axis
   here, why this colour scale is safe for colour-blind readers).

## First eight

1. **Lakh and crore on an axis** (`bar` with the Indian locale): number formats readers trust.
2. **Direct labels instead of a legend** (`direct-labels`): less eye travel.
3. **The ARR bridge** (`waterfall`): how a number becomes another number.
4. **Survival curves for churn** (`survival`): Kaplan-Meier for SaaS, with confidence bands.
5. **A million points, no browser** (`datashade`): why plotting every point lies.
6. **Fiscal quarters that start in April** (`fiscal-quarters`): Q1 FY26 labels for free.
7. **A dot density map of India** (`dot-density`): when a choropleth misleads.
8. **Your chart from a screenshot** (`Rbplot.from_image`): turning an old report back into code.
