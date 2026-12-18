# Security

## Reporting a vulnerability

Please report security issues privately through GitHub's
[security advisories](https://github.com/pgtgrly/rbplot/security/advisories/new)
rather than a public issue.

## What rbplot guarantees

rbplot is often used to chart user-supplied data in web pages and emails, so:

- **Text is always escaped.** Titles, labels, tick labels, legend entries, tooltips,
  annotations and data values are XML-escaped in SVG and HTML output. Data can never
  inject elements, attributes or scripts. This is covered by `test/test_security.rb`.
- **Interactive HTML is self-contained.** No CDN, no external scripts or fonts, no
  network requests. Tooltip and link templates are escaped before display, and links
  only navigate on an explicit click.
- **Strict Content Security Policy works.** `fig.to_interactive_html(nonce: "...")`
  puts the nonce on its single inline `<style>` and `<script>`; the Rails helpers pass
  `content_security_policy_nonce` automatically. Static SVG output contains no script.
- **No code execution from specs.** Chart Specs and Vega-Lite specs are data: they
  only call plotting methods with values. Procs (tooltip/href templates, formatters)
  can be set from Ruby but are never deserialized from JSON.
- **File access is explicit.** Only `save`, the CLI and `Geo` (when given a file
  path) touch the file system, at paths you pass.
