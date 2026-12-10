#!/usr/bin/env bash
# The run summary of a held or public reference build: fixed labels, counts, yes/no
# results, verified digests and release tags, read from the build's JSON reports and
# nothing else. The reports' messages, dimension values, array paths and check names, and
# the data-quality report, are not shown: they are in CANDIDATE.md, which stays with the
# candidate (on the runner, in a private caller's artifact, or in the release notes once
# publishing is cleared). Each value is taken only if it has the expected type; a tag or
# digest only if it matches its pattern; anything else is shown as "not recorded".
# Usage: bash scripts/ci/compact_summary.sh <outputs-dir> <manager-name>
set -uo pipefail
dir=${1:?usage: compact_summary.sh <outputs-dir> <manager-name>}
manager=${2:?usage: compact_summary.sh <outputs-dir> <manager-name>}
name_pattern='^[A-Za-z][A-Za-z ]{0,40}$'
[[ "$manager" =~ $name_pattern ]] || manager="Manager"

# <file> <jq path>: a boolean or a non-negative integer at that path, else nothing.
value() {
  [[ -f "$dir/$1" ]] || return 0
  jq -r "($2) as \$v | if (\$v | type) == \"boolean\" then \$v
         elif (\$v | type) == \"number\" and \$v >= 0 and (\$v | floor) == \$v then \$v else empty end" \
     "$dir/$1" 2>/dev/null
}
text() {  # <file> <jq path>: a string at that path, else nothing (checked by the caller)
  [[ -f "$dir/$1" ]] || return 0
  jq -r "($2) | if type == \"string\" then . else empty end" "$dir/$1" 2>/dev/null
}
yes_no() { case "$1" in true) echo yes ;; false) echo no ;; *) echo "not recorded" ;; esac; }
count() { [[ "$1" =~ ^[0-9]+$ ]] && echo "$1" || echo "not recorded"; }
digest() { [[ "$1" =~ ^[0-9a-f]{64}$ ]] && echo "\`$1\`" || echo "not recorded"; }
tag() { [[ "$1" =~ ^[a-z][a-z0-9-]{0,60}-(v[0-9][0-9.]{0,20}|latest)$ ]] && echo "\`$1\`" || echo "not recorded"; }

status=build_status.json active=active_baseline_report.json
echo "## $manager candidate: compact summary"
echo
echo "| Check | Result |"
echo "|---|---|"
echo "| Needs review | $(yes_no "$(value $status .needs_review)") |"
echo "| Compared against | $(tag "$(text $status .baseline_release)") |"
echo "| Structural checks | $(count "$(value $active .n_checks)") run; $(count "$(value $active .n_failed)") failed; $(count "$(value $active '.warnings | length')") warnings; $(count "$(value $active '.notices | length')") notices |"
echo "| Arrays compared | $(count "$(value $active .value_delta.arrays_compared)"); $(count "$(value $active .value_delta.arrays_with_differences)") with value differences; $(count "$(value $active .value_delta.changed_overlap_cells)") changed cells |"
echo "| Data identical to the baseline | $(yes_no "$(value $status .data_identical_to_baseline)") |"
echo "| Metadata fields that differ | $(count "$(value $status '.metadata_differences | length')") |"
consumer=$(text $status .consumer_check)
if [[ "$consumer" == pending ]]; then
  echo "| Consumer check | pending (run by the application side) |"
elif [[ -f "$dir/consumer_report.json" ]]; then
  checks=$(value consumer_report.json '.checks | if type == "object" then [.[]] else . end | length')
  passed=$(value consumer_report.json '.checks | if type == "object" then [.[]] else . end | map(select(.passed == true)) | length')
  echo "| Consumer checks | $(count "$passed") of $(count "$checks") passed; all passed: $(yes_no "$(value consumer_report.json .passed)") |"
elif [[ "$consumer" == local ]]; then
  echo "| Consumer check | passed: $(yes_no "$(value $status .consumer_check_passed)") |"
fi
if [[ -f "$dir/reference_check.json" ]]; then
  echo "| Reproduces the reference | $(yes_no "$(value reference_check.json .reproduced)"); $(count "$(value reference_check.json '.requirements | map(select(.ok == true)) | length')") of $(count "$(value reference_check.json '.requirements | length')") requirements met |"
  echo "| Reference | $(tag "$(text reference_check.json .reference.release)") $(digest "$(text reference_check.json .reference.sha256)") |"
fi
echo "| Candidate SHA-256 | $(digest "$(cut -d' ' -f1 "$dir/candidate_sha256.txt" 2>/dev/null)") |"
echo
echo "The structural and value changes, the consumer check details and the data-quality report"
echo "are in \`CANDIDATE.md\`, which stays with the candidate: on the runner (discarded after the"
echo "run), in a private caller's artifact, or in the release notes once publishing is cleared."
