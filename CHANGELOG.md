# Changelog

## Unreleased

## 0.5.1 (2027-01-01)

- fix: A wrong option no longer stops a Quarto 2 build. Both versions now show a warning and write the page. (#39)
- fix: A marked item that holds a heading no longer stops a Quarto 2 build, and Quarto 2 follows the `incremental` option. (#40)
- fix: A heading inside a marked item or block quote stays on its slide when the slide starts with a heading above the slide level. Before, that heading and the text after it were on no slide. (#42)

## 0.5.0 (2026-12-31)

- fix: Keep the content of marked list items, definitions and block quotes as Quarto content, so cross-references, citations, footnotes, shortcodes and maths work in them. (#37)
- fix: Keep the incremental steps of the items without a marker when another item of the same list has one. (#37)
- fix: Keep the paragraph spacing of a marked list with several paragraphs per item, as in the same list without a marker. (#37)
- docs: Say that a term is visible before its marked definition, and correct how attribute names are written. (#37)

## 0.4.1 (2026-12-30)

- fix: Keep attribute names such as `data-fragment-index`, `style` and `title` as written on list items, definitions and block quotes, so Reveal.js follows the fragment order. (#34)

## 0.4.0 (2026-12-02)

- feat: Add the `enabled` switch to turn the filter off on a page.

## 0.3.0 (2026-12-01)

- feat: Check `fragment-index` on every `.fragment` span and div, and on table rows and cells, against the extension schema in Reveal.js output, so a value that is not an integer is reported.

## 0.2.2 (2026-09-23)

### Documentation

- docs: Serve the extension's social card as the Open Graph image, so a shared link shows the card rather than the first image on the page. (#18)

## 0.2.1 (2026-08-01)

### Documentation

- docs: Add a documentation website under `docs/`, built on the `atelier` project type and published to <https://m.canouil.dev/quarto-revealjs-fragmention/>, including a Reveal.js deck whose first two slides are the same list with and without the filter.
- docs: Correct the rendered-output link, which pointed at `quarto-fragmention` rather than this repository.
- docs: Trim `README.md` to a landing page pointing at the website, and `example.qmd` to a short starting point to copy.
- docs: Add the Pages workflow, which renders `docs/` on pull requests and deploys it from the release tag.
- docs: Add the Quarto Extensions Updates workflow, scanning `docs` for the website's own dependencies.

### Bug Fixes

- fix: Strip every leading whitespace token (`Space`, `SoftBreak`, `LineBreak`) after removing the empty fragment marker, not just the first one, so marker spans on their own line do not leave whitespace artefacts.
- fix: Escape HTML special characters in hoisted class, identifier and attribute values, so values containing `&`, `<`, `>` or `"` produce well-formed output.

### Internal Changes

- refactor: Walk lists with a top-down AST traversal that builds nested HTML in a single pass, avoiding repeated `pandoc.write()` round-trips through `RawBlock` at every nesting level.
- chore: Reset module-level state (`css_injected`) in the `Meta` pass so batch renders do not carry state between documents.

## 0.2.0 (2026-05-24)

### New Features

- feat: Hoist fragment attributes from an empty marker span to the rendered `<dd>` of a definition list, so a glossary or Q&A definition reveals as one fragment.
- feat: Hoist fragment attributes from a leading empty marker span to the rendered `<blockquote>`, so a whole quote reveals as one fragment.

## 0.1.0 (2026-04-05)

- feat: Initial release.
