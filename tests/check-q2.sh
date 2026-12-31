#!/usr/bin/env bash
# Check the options that Quarto 2 does not give in the writer options: a marked
# item with a heading renders, and `incremental` steps the items without a marker.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/

fail=0
report() {
  echo "FAIL: $1" >&2
  fail=1
}

# Expect a fixed text in a page, read on one line with no space between a tag
# and what is next to it. Quarto 2 nests the sections of a slide level 3 deck, so
# the slides are not cut apart.
expect() {
  local page
  page="$(tr '\n' ' ' <"$1" | sed -E 's/ +/ /g; s/ *(<[^>]*>) */\1/g')"
  if [[ "${page}" != *"$2"* ]]; then
    report "$1, ${engine}: ${3}."
  fi
}

engines=(quarto)
if command -v q2 >/dev/null 2>&1; then
  engines+=(q2)
else
  echo "SKIP: q2 is not on PATH, so only Quarto 1 is checked."
fi

for engine in "${engines[@]}"; do
  for fixture in q2-default q2-options; do
    rm -rf "${fixture}.html" "${fixture}_files"
    if ! "${engine}" render "${fixture}.qmd" </dev/null >"${fixture}.log" 2>&1; then
      report "${fixture}.qmd does not render with ${engine}."
      cat "${fixture}.log" >&2
      continue
    fi
    expect "${fixture}.html" '<h3 id="level-three">Level three</h3><p>Text.</p></li>' 'the level-three heading left its item'
    expect "${fixture}.html" '<h2 id="level-two">Level two</h2></blockquote>' 'the level-two heading left its quote'
  done
  if [ -f q2-default.html ]; then
    expect q2-default.html '<li><p>Second.</p></li>' 'an item without a marker has a step'
  fi
  if [ -f q2-options.html ]; then
    expect q2-options.html '<li class="fragment"><p>Second.</p></li>' 'the incremental option is ignored'
  fi
done

if [ "${fail}" -eq 0 ]; then
  echo "OK: the slide level and the incremental option are read."
fi
exit "${fail}"
