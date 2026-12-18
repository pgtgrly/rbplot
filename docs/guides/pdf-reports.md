# PDF reports

`Rbplot::Report` builds multi-page PDFs in pure Ruby: headings, wrapped paragraphs, vector
charts and tables, with page numbers. No Prawn or headless browser needed.

```ruby
report = Rbplot.report(title: "Q4 revenue review", subtitle: "Prepared 5 January", author: "Finance") do |r|
  r.heading("Summary")
  r.text("Revenue grew 18% quarter over quarter. Enterprise accounted for most of the increase.")

  fig, ax = Rbplot.subplots(figsize: [7, 3.5])
  ax.title = "ARR by quarter"
  ax.bar(%w[Q1 Q2 Q3 Q4], [120, 165, 218, 284], show_values: true)
  r.figure(fig, caption: "Figure 1. Annual recurring revenue, $K.")

  r.heading("By region", level: 2)
  r.table([["Region", "MRR", "Growth"],
           ["Europe", 1_200_000, "12%"],
           ["India", 950_000, "31%"]])
end

report.save("q4-review.pdf")
```

From a Rails controller:

```ruby
send_data report.to_pdf, filename: "q4-review.pdf", type: "application/pdf"
```

Charts stay vector (sharp at any zoom); dense scatter layers are embedded as images.
Numbers in tables are formatted with `Rbplot.config.locale`, and numeric columns align
right.

If you already use Prawn, embed a chart as a high-resolution image:

```ruby
Rbplot::Prawn.image(pdf, fig, width: 480)
```
