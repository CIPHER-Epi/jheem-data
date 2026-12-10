#!/usr/bin/env bash
# Data-bearing build output stays in runner-local files. Runs the commands the build uses
# for it (scripts/ci/quiet_step.sh, scripts/summarize_build_failure.sh) on fabricated
# merge and comparison output (tests/import/fixtures/canary_*.R: made-up totals and
# reconciliation rows, printed on stdout and stderr, as R warnings and in the R error),
# for a successful and a failing build, and checks that:
#   - no made-up value (fixtures/canaries.txt) reaches the console or the failure summary;
#   - no console line could become an annotation (setup-r's problem matchers);
#   - the runner-local logs do hold them (so the checks above are not vacuous);
#   - the exit status of the command is kept, and the error is shown with digits masked.
# Run from the repository root: bash tests/import/test_log_safety.sh
set -euo pipefail
[[ -f scripts/ci/quiet_step.sh && -f tests/import/fixtures/canaries.txt ]] || { echo "Run from the repository root" >&2; exit 2; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
canaries=tests/import/fixtures/canaries.txt
failures=0
check() { local d=$1; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; failures=$((failures + 1)); fi; }
leaks() { grep -c -F -f "$canaries" "$1" || true; }
# setup-r's problem matchers (r-lib/actions setup-r/.github/{r,rcmdcheck,testthat}.json)
matchable() { grep -cE '^(Error|Warning)( in .* )?: .*$|^.* [.][.][.] (ERROR|WARNING)$|^.*:[0-9]+: [A-Za-z0-9_]+: [A-Za-z0-9_]+$' "$1" || true; }

for outcome in success failure; do
  out="$work/$outcome"; mkdir -p "$out"
  set +e
  bash scripts/ci/quiet_step.sh "$out/build_log.txt" Rscript tests/import/fixtures/canary_merge.R "$outcome" "$out" \
    > "$work/$outcome.console" 2>&1
  merge_status=$?
  bash scripts/ci/quiet_step.sh "$out/active_baseline_summary.txt" Rscript tests/import/fixtures/canary_compare.R \
    "$out/report.json" >> "$work/$outcome.console" 2>&1
  compare_status=$?
  set -e
  if [[ $outcome == success ]]; then
    check "$outcome: the merge exits 0" test "$merge_status" -eq 0
  else
    check "$outcome: the merge's non-zero exit status is kept" test "$merge_status" -ne 0
  fi
  check "$outcome: the comparison exits 0" test "$compare_status" -eq 0
  check "$outcome: no made-up value on the console" test "$(leaks "$work/$outcome.console")" -eq 0
  check "$outcome: no console line a problem matcher would turn into an annotation" \
    test "$(matchable "$work/$outcome.console")" -eq 0
  check "$outcome: the console names each log and its status" \
    test "$(grep -cE '^(build_log|active_baseline_summary)\.txt: exit status [0-9]+; [0-9]+ lines kept on the runner, not shown; [0-9]+ s$' "$work/$outcome.console")" -eq 2
  check "$outcome: the runner-local logs hold the made-up values" \
    test "$(cat "$out/build_log.txt" "$out/active_baseline_summary.txt" | grep -c -F -f "$canaries")" -ge 10
  check "$outcome: safe fields from the report reach the console" bash -c \
    "jq -r '\"Structural checks: \\(.n_checks), failed: \\(.n_failed)\"' '$out/report.json' | grep -q 'Structural checks: 3, failed: 0'"

  bash scripts/summarize_build_failure.sh "$out/build_log.txt" "$out/active_baseline_summary.txt" > "$work/$outcome.summary"
  check "$outcome: no made-up value in the failure summary" test "$(leaks "$work/$outcome.summary")" -eq 0
done

# The failing build's summary names the log written last (here the comparison's, which
# has no R error), so check the merge log on its own too, as when the merge step fails.
bash scripts/summarize_build_failure.sh "$work/failure/build_log.txt" > "$work/merge-failure.summary"
check "failed merge: the summary names the log and the error's line" \
  grep -qE '^The R error in `build_log.txt` is on line [0-9]+ of [0-9]+' "$work/merge-failure.summary"
check "failed merge: a message that may quote data is withheld" \
  grep -qE '^- Message: withheld \([0-9]+ characters\)' "$work/merge-failure.summary"
check "failed merge: no line before the error is shown" bash -c \
  "! grep -qE 'immigration|itemized|Area counties|put data|reconciliation failed' '$work/merge-failure.summary'"
check "failed merge: no made-up value in the summary" test "$(leaks "$work/merge-failure.summary")" -eq 0
check "a message raised in a function: the function is named, the message withheld" bash -c \
  "bash scripts/summarize_build_failure.sh '$work/success/build_log.txt' > '$work/in-function.summary' && \
   grep -q '^- Raised in: \`check.totals()\`' '$work/in-function.summary' && \
   grep -q '^- Message: withheld' '$work/in-function.summary' && ! grep -qF -f '$canaries' '$work/in-function.summary'"

# Known environment and code errors are shown (digits masked); a size made of made-up
# digits shows only as #.
Rscript -e 'library(notapackagecanary)' > "$work/missing-package.txt" 2>&1 || true
check "a missing package: the message is shown" bash -c \
  "bash scripts/summarize_build_failure.sh '$work/missing-package.txt' | grep -qE '^- Message: .there is no package called .notapackagecanary.'"
Rscript -e 'f <- function() stop("cannot allocate vector of size 8675309.7 Mb"); f()' > "$work/memory.txt" 2>&1 || true
check "running out of memory: shown with its digits masked" bash -c \
  "bash scripts/summarize_build_failure.sh '$work/memory.txt' > '$work/memory.summary' && \
   grep -q '^- Message: .cannot allocate vector of size #######.# Mb.' '$work/memory.summary' && \
   grep -q '^- Raised in: .f().' '$work/memory.summary' && ! grep -qF -f '$canaries' '$work/memory.summary'"
grep -v '^Error' "$work/success/build_log.txt" > "$work/no-error.txt"
check "a log without an R error: none of its lines are shown" bash -c \
  "bash scripts/summarize_build_failure.sh '$work/no-error.txt' > '$work/no-error.summary' && \
   grep -q 'has no R error; its last lines are not shown' '$work/no-error.summary' && \
   ! grep -qF -f '$canaries' '$work/no-error.summary'"
check "no log written: a fixed message" bash -c \
  "bash scripts/summarize_build_failure.sh '$work/none.txt' | grep -q 'stopped before writing any of its logs'"
check "quiet_step.sh: a bad call is not a success" bash -c '! bash scripts/ci/quiet_step.sh only-a-log 2>/dev/null'

if [[ $failures -gt 0 ]]; then echo "$failures check(s) failed"; exit 1; fi
echo "Log safety checks passed: the made-up values stayed in the runner-local logs"
