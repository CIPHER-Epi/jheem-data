#!/usr/bin/env bash
# What a manager build may publish and show (scripts/ci/publication_plan.sh), for every
# combination of hold, reference rebuild, private retention, publish and branch. In
# particular, with the hold cleared:
#   - a routine build on main uploads its evidence, saves the package cache, releases, and
#     shows the full summary (as before the hold);
#   - a reference rebuild uploads nothing, saves no cache (unless a private caller keeps its
#     candidate), never releases, and shows the compact summary.
# Run from the repository root: bash tests/import/test_publication_plan.sh
set -uo pipefail
[[ -f scripts/ci/publication_plan.sh ]] || { echo "Run from the repository root" >&2; exit 2; }
failures=0
plan() {  # <held> <reference> <retain> <publish> <ref>: prints "evidence cache release detail"
  local out; out=$(mktemp)
  HELD=$1 REFERENCE=$2 RETAIN=$3 PUBLISH=$4 GIT_REF=$5 GITHUB_OUTPUT=$out bash scripts/ci/publication_plan.sh > /dev/null
  printf '%s %s %s %s' "$(sed -n 's/^evidence_artifact=//p' "$out")" "$(sed -n 's/^package_cache=//p' "$out")" \
    "$(sed -n 's/^release=//p' "$out")" "$(sed -n 's/^detail=//p' "$out")"
  rm -f "$out"
}
expect() {  # <description> <expected> <held> <reference> <retain> <publish> <ref>
  local d=$1 want=$2; shift 2
  local got; got=$(plan "$@")
  if [[ "$got" == "$want" ]]; then echo "ok   $d: $got"; else echo "FAIL $d: got '$got', expected '$want'"; failures=$((failures + 1)); fi
}
REF=hiv-surveillance-manager-v2026.12.02 MAIN=refs/heads/main BRANCH=refs/heads/feature
#                                                            evidence cache release detail     held  reference retain publish ref
expect "cleared, routine, main (the operator's build)"       "true true true full"             false ""   ""   true  $MAIN
expect "cleared, routine, another branch (a check)"          "true true false full"            false ""   ""   true  $BRANCH
expect "cleared, routine, publish off (check-jheem2-dev)"    "true true false full"            false ""   ""   false $MAIN
expect "cleared, reference rebuild, main"                    "false false false compact"       false $REF ""   true  $MAIN
expect "cleared, reference rebuild, another branch"          "false false false compact"       false $REF ""   true  $BRANCH
expect "cleared, reference rebuild, private caller"          "false true false compact"        false $REF true true  $MAIN
expect "held, routine, main"                                 "false false false compact"       true  ""   ""   true  $MAIN
expect "held, reference rebuild"                             "false false false compact"       true  $REF ""   true  $MAIN
expect "held, reference rebuild, private caller"             "false false false compact"       true  $REF true true  $MAIN
expect "hold result missing (counts as held)"                "false false false compact"       ""    ""   ""   true  $MAIN
expect "hold result unexpected (counts as held)"             "false false false compact"       maybe ""   ""   true  $MAIN
if [[ $failures -gt 0 ]]; then echo "$failures check(s) failed"; exit 1; fi
echo "Publication plan checks passed"
