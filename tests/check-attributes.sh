#!/usr/bin/env bash
# Render the fixture and check the attribute names the filter writes on list items.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/
QUARTO_SCHEMA_STRICT=1 quarto render _attributes-fixture.qmd >/dev/null

fail=0
if grep -qE '<li [^>]*data-(data-|style=|title=|aria-)' _attributes-fixture.html; then
  echo "FAIL: a list item has an attribute with a wrong data- prefix." >&2
  fail=1
fi
for attribute in 'data-fragment-index="2"' 'data-fragment-index="1"' 'style="color: red"' \
  'title="Tip"' 'aria-label="First"' 'data-key="x"' 'data-other="y"'; do
  if ! grep -qE "<li [^>]*${attribute}" _attributes-fixture.html; then
    echo "FAIL: no list item has ${attribute}." >&2
    fail=1
  fi
done
if [ "${fail}" -eq 0 ]; then
  echo "OK: the attribute names are correct."
fi
exit "${fail}"
