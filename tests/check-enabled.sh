#!/usr/bin/env bash
# Render the fixtures and check that `enabled: false` leaves the page untouched.
set -euo pipefail

cd "$(dirname "$0")"
rsync -a --delete ../_extensions/ _extensions/
QUARTO_SCHEMA_STRICT=1 quarto render . >/dev/null

fail=0
if ! grep -q '<li class="fragment"' _enabled-fixture.html; then
  echo "FAIL: the enabled page has no fragment on its list items." >&2
  fail=1
fi
if grep -q '<span class="fragment"' _enabled-fixture.html; then
  echo "FAIL: the enabled page still has the marker span." >&2
  fail=1
fi
if ! grep -q '<span class="fragment"' _disabled-fixture.html; then
  echo "FAIL: the disabled page lost its marker span." >&2
  fail=1
fi
if grep -q '<li class="fragment"' _disabled-fixture.html; then
  echo "FAIL: the disabled page got fragments on its list items." >&2
  fail=1
fi
if [ "${fail}" -eq 0 ]; then
  echo "OK: the enabled switch works."
fi
exit "${fail}"
