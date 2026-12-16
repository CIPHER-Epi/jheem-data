#!/usr/bin/env bash
# Data-bearing build output stays in runner-local files, and a held or reference build's
# public summaries carry fixed fields only. Uses fabricated output and reports
# (tests/import/fixtures/: made-up totals, reconciliation rows and ordinary-looking data
# labels, in R output, R errors, R's Calls line, structural messages, dimension values,
# array paths and check names) with the commands the build uses:
#   - scripts/ci/quiet_step.sh: nothing reaches the console, the exit status is kept;
#   - scripts/summarize_build_failure.sh: a fixed category and no log text (held), or the
#     detailed summary as before (--detail, a routine build once publishing is cleared);
#   - the success renderer: the managers' own summarize_candidate.R, then
#     scripts/ci/compact_summary.sh: counts, results, tags and digests only.
# None of the made-up values (fixtures/canaries.txt) may reach the console or a held
# summary; the runner-local files and CANDIDATE.md do hold them (so the checks are not
# vacuous). Run from the repository root: bash tests/import/test_log_safety.sh
set -euo pipefail
[[ -f scripts/ci/quiet_step.sh && -f tests/import/fixtures/canaries.txt ]] || { echo "Run from the repository root" >&2; exit 2; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
canaries=$PWD/tests/import/fixtures/canaries.txt
failures=0
check() { local d=$1; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; failures=$((failures + 1)); fi; }
leaks() { grep -c -F -f "$canaries" "$1" || true; }
none() { [[ "$(leaks "$1")" -eq 0 ]]; }
# setup-r's problem matchers (r-lib/actions setup-r/.github/{r,rcmdcheck,testthat}.json)
matchable() { grep -cE '^(Error|Warning)( in .* )?: .*$|^.* [.][.][.] (ERROR|WARNING)$|^.*:[0-9]+: [A-Za-z0-9_]+: [A-Za-z0-9_]+$' "$1" || true; }

# --- Console: quiet_step.sh -------------------------------------------------------------
for outcome in success failure missing-object missing-file; do
  out="$work/$outcome"; mkdir -p "$out"
  set +e
  bash scripts/ci/quiet_step.sh "$out/build_log.txt" Rscript tests/import/fixtures/canary_merge.R "$outcome" "$out" \
    > "$work/$outcome.console" 2>&1
  status=$?
  set -e
  if [[ $outcome == success ]]; then check "$outcome: the merge exits 0" test "$status" -eq 0
  else check "$outcome: the merge's non-zero exit status is kept" test "$status" -ne 0; fi
  check "$outcome: no made-up value on the console" none "$work/$outcome.console"
  check "$outcome: no console line a problem matcher would turn into an annotation" test "$(matchable "$work/$outcome.console")" -eq 0
  check "$outcome: the console names the log and its status" \
    grep -qE '^build_log\.txt: exit status [0-9]+; [0-9]+ lines kept on the runner, not shown; [0-9]+ s$' "$work/$outcome.console"
  check "$outcome: the runner-local log holds the made-up values" test "$(leaks "$out/build_log.txt")" -ge 8
done
bash scripts/ci/quiet_step.sh "$work/compare.txt" Rscript tests/import/fixtures/canary_compare.R "$work/report.json" > "$work/compare.console" 2>&1
check "comparison: no made-up value on the console" none "$work/compare.console"
check "comparison: safe fields from its report" bash -c \
  "jq -r '\"Structural checks: \\(.n_checks), failed: \\(.n_failed)\"' '$work/report.json' | grep -q 'Structural checks: 3, failed: 0'"
check "quiet_step.sh: a bad call is not a success" bash -c '! bash scripts/ci/quiet_step.sh only-a-log 2>/dev/null'

# --- Failure summaries ------------------------------------------------------------------
fsum() { bash scripts/summarize_build_failure.sh "$@" 2> /dev/null; }
expect_category() {  # <outcome or log> <category>
  local log=$1 name=$2; [[ -f "$log" ]] || log="$work/$1/build_log.txt"
  fsum "$log" > "$work/summary-$(basename "$(dirname "$log")")-$(basename "$log")"
  local s="$work/summary-$(basename "$(dirname "$log")")-$(basename "$log")"
  check "held failure summary ($1): category '$name'" grep -qx -- "- Category: $name" "$s"
  check "held failure summary ($1): no made-up value or label" none "$s"
  check "held failure summary ($1): no line of the log" bash -c \
    "! grep -qE 'Calls:|Error|Execution halted|immigration|itemized|reconciliation|put data' '$s'"
}
expect_category failure "Another R error"
expect_category missing-object "A missing object"
expect_category missing-file "A missing file or connection"
Rscript -e 'library(notapackagecanaryville)' > "$work/missing-package.txt" 2>&1 || true
expect_category "$work/missing-package.txt" "A missing R package"
Rscript -e 'merge_canaryville <- function() stop("cannot allocate vector of size 8675309.7 Mb"); merge_canaryville()' > "$work/memory.txt" 2>&1 || true
expect_category "$work/memory.txt" "Out of memory"
Rscript -e 'stop("full.census.manager.rdata is not the Full Census Manager: it lacks the 2020-2025 single-year age tables")' \
  > "$work/census.txt" 2>&1 || true
expect_category "$work/census.txt" "The census input is not the Full Census Manager"
grep -v '^Error' "$work/success/build_log.txt" > "$work/no-error.txt"
expect_category "$work/no-error.txt" "No R error in the log"
printf '\tCommand terminated by signal 9\n' > "$work/time.txt"
check "held failure summary: a killed process is reported by its signal" bash -c \
  "TIME_METRICS='$work/time.txt' bash scripts/summarize_build_failure.sh '$work/no-error.txt' | grep -q 'stopped by signal 9'"
check "no log written: a fixed message" bash -c \
  "bash scripts/summarize_build_failure.sh '$work/none.txt' | grep -q 'stopped before writing any of its logs'"
fsum --detail "$work/missing-object/build_log.txt" > "$work/detail.summary"
check "routine failure summary (--detail): the R error and the lines before it, as before" bash -c \
  "grep -q \"object 'canaryville_total' not found\" '$work/detail.summary' && grep -q '^Calls: ' '$work/detail.summary' && grep -q 'full logs are in this run' '$work/detail.summary'"

# --- Success summaries: the managers' renderers, then the compact summary ---------------
render() {  # <name> <manager-dir> <reference: yes|no> [consumer report: keep|drop]
  local dir="$work/render-$1"
  Rscript tests/import/fixtures/canary_reports.R "$dir" "$3"
  [[ "${4:-keep}" == drop ]] && rm -f "$dir/consumer_report.json"
  Rscript "data_processing/$2/summarize_candidate.R" "$dir" fixture-manager-v2026.11.12 > /dev/null 2>&1
  bash scripts/ci/compact_summary.sh "$dir" "Fixture Manager" > "$dir/compact.md"
  echo "$dir"
}
dir=$(render hiv hiv.surveillance.manager yes)
check "HIV renderer: CANDIDATE.md holds the made-up labels (stays with the candidate)" test "$(leaks "$dir/CANDIDATE.md")" -ge 3
check "HIV compact summary: no made-up value or label" none "$dir/compact.md"
check "HIV compact summary: needs review, from build_status.json" grep -qF '| Needs review | yes |' "$dir/compact.md"
check "HIV compact summary: structural counts" grep -qF '| Structural checks | 12 run; 1 failed; 1 warnings; 0 notices |' "$dir/compact.md"
check "HIV compact summary: value counts" grep -qF '| Arrays compared | 4; 1 with value differences; 7 changed cells |' "$dir/compact.md"
check "HIV compact summary: metadata count" grep -qF '| Metadata fields that differ | 2 |' "$dir/compact.md"
check "HIV compact summary: consumer counts" grep -qF '| Consumer checks | 2 of 2 passed; all passed: yes |' "$dir/compact.md"
check "HIV compact summary: the reference result and its verified digest" bash -c \
  "grep -qF '| Reproduces the reference | yes; 9 of 9 requirements met |' '$dir/compact.md' && grep -qF \"| Reference | \\\`fixture-manager-v2026.12.02\\\` \\\`$(printf 'a%.0s' {1..64})\\\` |\" '$dir/compact.md'"
check "HIV compact summary: the baseline tag and candidate digest" bash -c \
  "grep -qF '| Compared against | \`fixture-manager-v2026.11.12\` |' '$dir/compact.md' && grep -qF \"| Candidate SHA-256 | \\\`$(printf 'c%.0s' {1..64})\\\` |\" '$dir/compact.md'"
dir=$(render census census.manager no drop)
check "census renderer (no application source): compact summary shows the pending consumer check" \
  grep -qF '| Consumer check | pending (run by the application side) |' "$dir/compact.md"
check "census compact summary: no made-up value or label" none "$dir/compact.md"
# Values of an unexpected type or shape are not shown.
dir="$work/render-hiv"
jq '.baseline_release = "Canaryville baseline" | .needs_review = "CANARY-SOURCE"' "$dir/build_status.json" > "$dir/b.json" && mv "$dir/b.json" "$dir/build_status.json"
jq '.n_checks = "Canaryville" | .reproduction.candidate_sha256 = "CANARY-SOURCE"' "$dir/active_baseline_report.json" > "$dir/a.json" && mv "$dir/a.json" "$dir/active_baseline_report.json"
bash scripts/ci/compact_summary.sh "$dir" "Fixture Manager" > "$dir/odd.md"
check "compact summary: text where a tag, flag or count belongs is not shown" bash -c \
  "none() { ! grep -qF -f '$canaries' \"\$1\"; }; none '$dir/odd.md' && grep -qF '| Compared against | not recorded |' '$dir/odd.md' && grep -qF '| Needs review | not recorded |' '$dir/odd.md'"

if [[ $failures -gt 0 ]]; then echo "$failures check(s) failed"; exit 1; fi
echo "Log safety checks passed: the made-up values stayed in the runner-local files and CANDIDATE.md"
