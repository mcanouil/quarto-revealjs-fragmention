#!/usr/bin/env bash
# Check that the content of a marked item is rendered as Quarto renders it
# without a marker. The fixture is rendered twice, with its markers and without
# them, and each slide must be the same apart from the fragment attributes.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
  echo "FAIL: $1" >&2
  fail=1
}

# Print one slide on one line, with no space between a tag and what is next to it.
slide() {
  awk -v id="id=\"$2\"" '
    /<section/ { on = index($0, id) > 0 }
    /<div class="quarto-auto-generated-content"/ { on = 0 }
    on
  ' "$1" | tr '\n' ' ' | sed -E 's/ +/ /g; s/ *(<[^>]*>) */\1/g; s/caption-[0-9a-f-]{36}/caption-ID/g'
}

# Expect a fixed text in a slide.
expect() {
  if [[ "$(slide "$1" "$2")" != *"$3"* ]]; then
    report "$1, slide ${2}: ${4}."
  fi
}

# Remove the marker spans, so the same source gives the unmarked slides.
sed -E 's/\[\]\{\.fragment[^}]*\} ?//' _content-fixture.qmd >_content-plain.qmd
for fixture in _content-fixture _content-plain _incremental-fixture; do
  QUARTO_SCHEMA_STRICT=1 quarto render "${fixture}.qmd" --quiet
done
# The same slides, with every list incremental from the options of the format.
QUARTO_SCHEMA_STRICT=1 quarto render _incremental-fixture.qmd -M incremental:true \
  --output _incremental-option.html --quiet

page=_content-fixture.html
for id in content second-note nested ordered loose definitions quotes breaks layout containers tail; do
  marked="$(slide "${page}" "${id}" |
    sed -E 's/<(li|dd|blockquote) class="fragment"( data-fragment-index="[0-9]+")?>/<\1>/g')"
  plain="$(slide _content-plain.html "${id}")"
  if [ -z "${plain}" ]; then
    report "the slide ${id} is absent."
  elif [ "${marked}" != "${plain}" ]; then
    report "the slide ${id} is not the same as without the markers."
    diff <(printf '%s\n' "${plain//></>$'\n'<}") <(printf '%s\n' "${marked//></>$'\n'<}") >&2 || true
  fi
done

if [[ "$(slide "${page}" content)" == *"<math"* ]]; then
  report "the maths of a marked item is MathML."
fi
expect "${page}" content '<li class="fragment" data-fragment-index="1">Maths<span class="math inline">' 'the item has no native maths'
expect "${page}" content 'class="quarto-xref"' 'the cross-reference is not resolved'
expect "${page}" content 'role="doc-biblioref"' 'the citation is not resolved'
expect "${page}" content 'The note of the marked item.' 'the footnote text is absent'
expect "${page}" content '<kbd' 'the shortcode printed nothing'
expect "${page}" content '<li class="fragment" data-fragment-index="2">Nested marked item.</li>' 'the nested item is not a fragment'
expect "${page}" second-note 'The note of the plain item.' 'the slide does not show its own footnote'
expect "${page}" nested '<li class="fragment">Deep item.</li>' 'the deep item is not a fragment'
expect "${page}" nested '<li class="fragment">Marked grandchild.</li>' 'the grandchild is not a fragment'
expect "${page}" nested '<li class="fragment">List in a div in an item.</li>' 'the item in a div is not a fragment'
expect "${page}" ordered '<ol start="3" type="a"><li class="fragment">Letter.</li>' 'the letters are wrong'
expect "${page}" ordered '<ol start="4" type="i"><li class="fragment">Roman.</li>' 'the roman numbers are wrong'
expect "${page}" ordered '<ol start="5" type="1"><li class="fragment">Number.</li>' 'the start number is wrong'
expect "${page}" loose '<li class="fragment"><p>First paragraph.</p>' 'the loose item is not a fragment'
expect "${page}" definitions '<dd class="fragment">Definition with' 'the definition is not a fragment'
expect "${page}" definitions '<li class="fragment">Marked nested.</li>' 'the list in a definition is not a fragment'
expect "${page}" quotes '<blockquote class="fragment"><p>Quote with' 'the quote is not a fragment'
expect "${page}" quotes '<li class="fragment">List in the quote.</li>' 'the list in the quote is not a fragment'
expect "${page}" quotes '<blockquote class="fragment"><p>Quote in the item.</p>' 'the quote in an item is not a fragment'
expect "${page}" layout '<li class="fragment">Left.</li>' 'the list in a layout is not a fragment'
expect "${page}" containers '<li class="fragment">In a callout.</li>' 'the list in a callout is not a fragment'
expect "${page}" containers '<li class="fragment">In a column.</li>' 'the list in a column is not a fragment'
expect "${page}" containers '<li class="fragment">In a tab.</li>' 'the list in a tab is not a fragment'
expect "${page}" alone '<li class="fragment"><p>After the marker.</p></li>' 'the marker alone in its paragraph left something'

page=_incremental-fixture.html
expect "${page}" div '<li class="fragment grow">Marked.</li><li class="fragment">Plain.<ul><li class="fragment">Plain nested.</li></ul></li>' 'a plain item lost its step'
expect "${page}" div '<dt class="fragment">Term</dt><dd class="fragment grow">Marked.</dd><dt class="fragment">Plain term</dt><dd class="fragment">Plain.</dd>' 'a definition list lost its steps'
expect "${page}" div '<li class="fragment grow">Marked.</li><li>Still.</li>' 'an item in a nonincremental div has a step'
expect "${page}" div '<li class="fragment grow">Marked again.</li><li class="fragment">Plain again.</li>' 'the state is lost after a nested div'
expect "${page}" div '<li class="fragment grow">Marked outside.</li><li>Still outside.</li>' 'the state leaks out of the div'
expect "${page}" quote '<h2>Quote</h2><blockquote><ul><li class="fragment grow">Marked.</li><li>Plain.</li></ul></blockquote>' 'a list alone in a quote got steps or lost its quote'
expect "${page}" quote '<blockquote><ul><li class="fragment grow">Marked in a div.</li><li class="fragment">Plain in a div.</li></ul></blockquote>' 'a quote in an incremental div lost its steps'
expect "${page}" quote '<li>Plain parent.<ul><li class="fragment grow">Marked nested.</li><li>Plain nested.</li></ul></li>' 'a nested list in a quote got steps'
expect "${page}" marked-quote '<blockquote class="fragment grow"><p>Text.</p><ul><li>Still.</li></ul></blockquote>' 'the marked quote changed its list'
expect "${page}" callouts '<li class="fragment grow">Marked.</li><li class="fragment">Plain.</li>' 'an incremental callout lost its steps'
expect "${page}" callouts '<li class="fragment grow">Marked quietly.</li><li>Still.</li>' 'a nonincremental callout got steps'
expect "${page}" callouts '<li class="fragment grow">Marked inside.</li><li class="fragment">Plain inside.</li>' 'a callout in an incremental div lost its steps'
expect "${page}" tabs '<li class="fragment grow">Marked.</li><li class="fragment">Plain.</li>' 'an incremental tabset lost its steps'
expect "${page}" tabs '<li class="fragment">Plain in a tab.</li>' 'an unmarked list in an incremental tabset lost its steps'
expect "${page}" notes '<li class="fragment grow">Marked.</li><li>Still.</li>' 'the notes have wrong steps'

page=_incremental-option.html
expect "${page}" div '<li class="fragment grow">Marked.</li><li>Still.</li>' 'the nonincremental div does not win over the option'
expect "${page}" div '<li class="fragment grow">Marked outside.</li><li class="fragment">Still outside.</li>' 'the incremental option is ignored'
expect "${page}" quote '<h2>Quote</h2><blockquote><ul><li class="fragment grow">Marked.</li><li class="fragment">Plain.</li></ul></blockquote>' 'the option is ignored in a quote'
expect "${page}" notes '<li class="fragment grow">Marked.</li><li>Still.</li>' 'the option adds steps to the notes'

if [ "${fail}" -eq 0 ]; then
  echo "OK: the content of the marked items is correct."
fi
exit "${fail}"
