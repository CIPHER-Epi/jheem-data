#!/usr/bin/env bash
# Counts and results from a syphilis validation report (the output of
# data_processing/syphilis.manager/validation/run_validation.R), as JSON for the build's
# log and summary. Only integers and fixed words are taken, each from a line matching
# its exact format (manager_spec_tools.R's print_validation_results and
# data_quality_report.R's print_quality_report); anything else is null. No message,
# value, path or label from the report is copied.
#
#   outcome         pass | additions | fail (from the RESULT line, consistent with the
#                   exit status: 0, 2, 1), or error (no RESULT line, or one that
#                   disagrees with the exit status: the validation did not complete)
#   structural      checks, passed, failed, and the number of listed failures, warnings
#                   and notices; and the SHA-256 of each listed message line (failure_digests,
#                   warning_digests, notice_digests), so two reports' messages can be matched
#                   without copying their text
#   dimension_sanity  issues and known issues suppressed
#   marginals       outcomes checked, ok, with discrepancies, errors; or skipped
#
# Usage: bash scripts/ci/syphilis_validation_summary.sh <validation_report.txt> <exit-status|-> <out.json>
#   "-" for a report whose exit status was not recorded (a published release's report):
#   the outcome is then its RESULT line's, or error without one.
#        bash scripts/ci/syphilis_validation_summary.sh --compare <build.json> <reference.json> <out.json>
#   --compare writes {match, fields: {<name>: {build, reference, same}}, messages: {failures|
#   warnings|notices: {same, only_build, only_reference}}} over the counts a review compares
#   (structural result and counts, dimension issues, marginal results) and the structural
#   messages; match is true only if every count and every message is the same.
set -uo pipefail

if [[ "${1:-}" == --compare ]]; then
  (( $# == 4 )) || { echo "Usage: syphilis_validation_summary.sh --compare <build.json> <reference.json> <out.json>" >&2; exit 64; }
  jq -n --slurpfile b "$2" --slurpfile r "$3" '
    def pick: {outcome, structural_checks: .structural.checks, structural_passed: .structural.passed,
               structural_failed: .structural.failed, structural_warnings: .structural.warnings,
               structural_notices: .structural.notices, dimension_issues: .dimension_sanity.issues,
               dimension_known_suppressed: .dimension_sanity.known_suppressed,
               marginals_checked: .marginals.checked, marginals_ok: .marginals.ok,
               marginals_discrepancies: .marginals.discrepancies, marginals_errors: .marginals.errors,
               marginals_skipped: .marginals.skipped};
    def msgs(k): {same: ([$b[0].structural[k][]? | select(. as $d | ($r[0].structural[k] // []) | index($d))] | length),
                  only_build: ([$b[0].structural[k][]? | select(. as $d | ($r[0].structural[k] // []) | index($d) | not)] | length),
                  only_reference: ([$r[0].structural[k][]? | select(. as $d | ($b[0].structural[k] // []) | index($d) | not)] | length),
                  recorded: (($b[0].structural[k] | type) == "array" and ($r[0].structural[k] | type) == "array")};
    ($b[0] | pick) as $x | ($r[0] | pick) as $y
    | {schema_version: 1,
       fields: ($x | keys | map({(.): {build: $x[.], reference: $y[.], same: ($x[.] == $y[.] and $x[.] != null)}}) | add),
       messages: {failures: msgs("failure_digests"), warnings: msgs("warning_digests"), notices: msgs("notice_digests")}}
    | .match = (([.fields[] | .same] | all) and ([.messages[] | .recorded and .only_build == 0 and .only_reference == 0] | all))' \
    > "$4" || { echo "Could not compare the review findings" >&2; exit 1; }
  exit 0
fi

(( $# == 3 )) || { echo "Usage: syphilis_validation_summary.sh <validation_report.txt> <exit-status> <out.json>" >&2; exit 64; }
report=$1 status=$2 out=$3
known_status=true
if [[ "$status" == - ]]; then known_status=false; status=-1
elif [[ ! "$status" =~ ^[0-9]+$ ]]; then status=-1; fi
[[ -f "$report" ]] || report=/dev/null

# The first line matching <ERE>, with its groups (\1, \2, ...) as given by <replacement>,
# kept only if the result is digits and spaces.
field() {  # <ERE> <replacement>
  local v
  v=$(sed -nE "s/$1/$2/p" "$report" 2>/dev/null | head -1)
  [[ "$v" =~ ^[0-9]+( [0-9]+)*$ ]] && echo "$v"
}
int() { [[ "${1:-}" =~ ^[0-9]+$ ]] && echo "$1" || echo null; }
# Listed items in one section of the structural report (lines indented under its header).
items() {  # <header>: the item lines
  awk -v h="$1" '/^=== DATA QUALITY REPORT ===/ {exit} $0 == h {on = 1; next} on && /^$/ {on = 0} on && /^  / {print}' "$report"
}
listed() { items "$1" | wc -l | tr -d ' '; }
digests() {  # <header>: a JSON array of the SHA-256 of each item line (trimmed), sorted
  local line
  items "$1" | while IFS= read -r line; do
    printf '%s' "$(sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' <<< "$line")" | sha256sum | cut -d' ' -f1
  done | sort | jq -R . | jq -s -c .
}

checks=$(field '^Checked [0-9]+ outcomes, [0-9]+ sources, [0-9]+ ontologies, [0-9]+ stratifications \(([0-9]+) total\)$' '\1')
read -r passed failed < <(field '^Result: ([0-9]+) passed, ([0-9]+) failed$' '\1 \2'; echo)

result=none
if grep -qxE 'RESULT: PASS \(no changes\)' "$report" 2>/dev/null; then result=pass
elif grep -qE '^RESULT: PASS with additions \([0-9]+ warnings?, [0-9]+ notices? .*spec will be auto-updated\)$' "$report" 2>/dev/null; then result=additions
elif grep -qxE 'RESULT: FAIL \([0-9]+ failures?, [0-9]+ warnings?\)' "$report" 2>/dev/null; then result=fail
fi
if [[ $known_status == false ]]; then
  outcome=$result; [[ $result == none ]] && outcome=error
else
  case "$status:$result" in
    0:pass) outcome=pass ;;
    2:additions) outcome=additions ;;
    1:fail) outcome=fail ;;
    *) outcome=error ;;
  esac
fi

issues=$(field '^  ([0-9]+) issue\(s\) found( \([0-9]+ known issue\(s\) suppressed\))?:$' '\1')
suppressed=$(field '^  [0-9]+ issue\(s\) found \(([0-9]+) known issue\(s\) suppressed\):$' '\1')
if [[ -z "$issues" ]]; then
  suppressed=$(field '^  All clear \(([0-9]+) known issue\(s\) suppressed\)$' '\1')
  if [[ -n "$suppressed" ]] || grep -qx '  All dimension values look reasonable' "$report" 2>/dev/null; then issues=0; fi
fi
[[ -z "$suppressed" && -n "$issues" ]] && suppressed=0
read -r m_checked m_ok m_disc m_err < <(field '^  Outcomes checked: ([0-9]+) \(ok: ([0-9]+), with discrepancies: ([0-9]+), errors: ([0-9]+)\)$' '\1 \2 \3 \4'; echo)
m_skipped=false; grep -qE '^  SKIPPED: ' "$report" 2>/dev/null && m_skipped=true

jq -n --arg outcome "$outcome" --argjson exit_status "$( [[ $status -ge 0 ]] && echo "$status" || echo null )" \
  --argjson checks "$(int "$checks")" --argjson passed "$(int "${passed:-}")" --argjson failed "$(int "${failed:-}")" \
  --argjson lf "$(listed FAILURES:)" --argjson lw "$(listed WARNINGS:)" --argjson ln "$(listed NOTICES:)" \
  --argjson df "$(digests FAILURES:)" --argjson dw "$(digests WARNINGS:)" --argjson dn "$(digests NOTICES:)" \
  --argjson issues "$(int "$issues")" --argjson suppressed "$(int "$suppressed")" \
  --argjson mc "$(int "${m_checked:-}")" --argjson mo "$(int "${m_ok:-}")" --argjson md "$(int "${m_disc:-}")" \
  --argjson me "$(int "${m_err:-}")" --argjson ms "$m_skipped" '
  {schema_version: 1, outcome: $outcome, exit_status: $exit_status,
   structural: {checks: $checks, passed: $passed, failed: $failed,
                failures: $lf, warnings: $lw, notices: $ln,
                failure_digests: $df, warning_digests: $dw, notice_digests: $dn},
   dimension_sanity: {issues: $issues, known_suppressed: $suppressed},
   marginals: {checked: $mc, ok: $mo, discrepancies: $md, errors: $me, skipped: $ms}}' > "$out"
