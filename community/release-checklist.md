# Release checklist

For a release `X.Y.Z` (1.0.0 first).

## Before tagging

1. `bundle exec rake test`, `rake test:native`, `rake test:core`, `rake coverage` and
   `ruby script/generate_rbs.rb --check` pass locally; CI is green on `main`.
2. Versions match: `lib/rbplot/version.rb`, `native/lib/rbplot_native/version.rb`,
   `packages/wasm/package.json`, `packages/python/pyproject.toml`, `server.json` (a test
   checks the last one).
3. CHANGELOG: move `Unreleased` to the date; check the Security, Fixed and Changed sections.
4. Rebuild the site (`bundle exec rake docs`) and the Arena results
   (`ruby benchmarks/arena/run.rb`), commit `docs/`.

## Accounts (once)

- RubyGems: trusted publishers for `rbplot`, `rbplot-maps`, `rbplot-admin`, `rbplot-native`
  pointing at `.github/workflows/release.yml` and `native-gems.yml` (pending publishers for
  gems that don't exist yet). Trusted publishing also attaches signed build attestations.
- npm: the `@rbplot` scope and an `NPM_TOKEN` repository secret.
- Optional: `ANTHROPIC_API_KEY` secret for the monthly Arena judge.

## Tag

- `git tag vX.Y.Z && git push origin vX.Y.Z`: the core gem, rbplot-maps, rbplot-admin, SBOMs
  and a GitHub release.
- `git tag native-vX.Y.Z && git push origin native-vX.Y.Z`: precompiled native gems.
- `git tag wasm-vX.Y.Z && git push origin wasm-vX.Y.Z`: `@rbplot/wasm` on npm.

## After

- `gem install rbplot rbplot-maps` in a clean container; render a chart and a map.
- Post the drafts in `community/launch-1.0.md`.
- MCP registry: publish the OCI image and run `mcp-publisher publish` (see
  `community/listings.md`).
