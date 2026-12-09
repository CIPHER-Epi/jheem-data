#!/usr/bin/env bash
# Exit 0 if <kind> is on the publication hold (.github/publication-hold), 1 if not.
# Workflows use it to skip or refuse publishing; see that file for the kinds.
# PUBLICATION_HOLD_FILE names another hold file (the tests use it).
# Usage: bash scripts/ci/publication_hold.sh <kind>
set -euo pipefail
[[ $# -eq 1 && -n "$1" ]] || { echo "Usage: $0 <kind>" >&2; exit 2; }
file="${PUBLICATION_HOLD_FILE:-$(dirname "$0")/../../.github/publication-hold}"
[[ -f "$file" ]] || exit 1
sed -e 's/#.*$//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$file" | grep -qxF -- "$1"
