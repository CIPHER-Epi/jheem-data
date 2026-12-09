#!/usr/bin/env bash
# Exit 0 only if publishing <kind> is cleared: the publication hold file
# (.github/publication-hold) is readable, not empty, and does not list <kind>.
# Any other exit means held: 1 if the file lists <kind>; 2 if the file is missing, empty
# or unreadable, which holds every kind. Callers publish only on exit 0, so a read error,
# a bad argument or a missing copy of this script (127) never counts as cleared.
# PUBLICATION_HOLD_FILE names another hold file (the tests use it).
# Usage: bash scripts/ci/publication_cleared.sh <kind>
set -uo pipefail
[[ $# -eq 1 && -n "$1" ]] || { echo "Usage: $0 <kind>" >&2; exit 64; }
file="${PUBLICATION_HOLD_FILE:-$(dirname "$0")/../../.github/publication-hold}"
if [[ ! -f "$file" || ! -r "$file" || ! -s "$file" ]]; then
  echo "Publication hold file $file is missing, empty or unreadable: every kind is held" >&2
  exit 2
fi
if ! entries=$(sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$file"); then
  echo "Could not read publication hold file $file: every kind is held" >&2
  exit 2
fi
if grep -qxF -- "$1" <<<"$entries"; then
  echo "Publication hold: '$1' is held ($file)" >&2
  exit 1
fi
exit 0
