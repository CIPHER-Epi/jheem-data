#!/usr/bin/env bash
# The run summary of a held or reference syphilis build (build-syphilis-manager.yml), as
# scripts/ci/compact_summary.sh gives it for the shared build: fixed labels, counts, yes/no
# results, verified digests and release tags, read from the build's JSON files and nothing
# else. The validation report itself (structural messages, the data-quality report) is
# not shown: it stays on the runner, or goes into the release notes once publishing is
# cleared. Each value is taken only if it has the expected type; a tag or digest only if
# it matches its pattern; anything else is shown as "not recorded".
#
# Reads from <outputs-dir>: validation_summary.json (scripts/ci/syphilis_validation_summary.sh),
# spec_action.txt, reference_check.json and review_findings.json (a rebuild), and
# candidate_sha256.txt; resource_metrics.txt (/usr/bin/time -v) for the merge's time and memory.
# Usage: bash scripts/ci/syphilis_summary.sh <outputs-dir>
set -uo pipefail
dir=${1:?usage: syphilis_summary.sh <outputs-dir>}

value() {  # <file> <jq path>: a boolean or a non-negative integer at that path, else nothing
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
word() {  # <value> <allowed ...>
  local v=$1; shift
  for a in "$@"; do [[ "$v" == "$a" ]] && { echo "$v"; return; }; done
  echo "not recorded"
}
gnu_time() {  # <label>: the value of a /usr/bin/time -v line, digits, colons and dots only
  local v
  v=$(sed -nE "s/^[[:space:]]*$1: ([0-9:.]+)$/\\1/p" "$dir/resource_metrics.txt" 2>/dev/null | head -1)
  [[ "$v" =~ ^[0-9:.]+$ ]] && echo "$v"
}

v=validation_summary.json
echo "## Syphilis manager build: compact summary"
echo
echo "| Check | Result |"
echo "|---|---|"
echo "| Structural validation (active spec) | $(word "$(text $v .outcome)" pass additions fail error); $(count "$(value $v .structural.checks)") checks, $(count "$(value $v .structural.passed)") passed, $(count "$(value $v .structural.failed)") failed; $(count "$(value $v .structural.warnings)") warnings, $(count "$(value $v .structural.notices)") notices |"
spec=$(tr -d '[:space:]' < "$dir/spec_action.txt" 2>/dev/null)
echo "| Spec | $(word "$spec" none auto_update force_update unchanged_rebuild) |"
echo "| Data quality: dimension values | $(count "$(value $v .dimension_sanity.issues)") issues; $(count "$(value $v .dimension_sanity.known_suppressed)") known issues suppressed |"
if [[ "$(value $v .marginals.skipped)" == true ]]; then
  echo "| Data quality: marginal consistency | skipped |"
else
  echo "| Data quality: marginal consistency | $(count "$(value $v .marginals.checked)") outcomes checked; $(count "$(value $v .marginals.ok)") ok, $(count "$(value $v .marginals.discrepancies)") with discrepancies, $(count "$(value $v .marginals.errors)") errors |"
fi
if [[ -f "$dir/reference_check.json" ]]; then
  echo "| Reproduces the reference | $(yes_no "$(value reference_check.json .reproduced)"); $(count "$(value reference_check.json '.requirements | map(select(.ok == true)) | length')") of $(count "$(value reference_check.json '.requirements | length')") requirements met |"
  echo "| Reference | $(tag "$(text reference_check.json .reference.release)") $(digest "$(text reference_check.json .reference.sha256)") |"
  if [[ -f "$dir/review_findings.json" ]]; then
    differ=$(value review_findings.json '[.fields[] | select(.same != true)] | length')
    echo "| Review findings as the reference's | $(yes_no "$(value review_findings.json .match)"); $(count "$differ") of $(count "$(value review_findings.json '.fields | length')") counts differ |"
    m() { echo "$(count "$(value review_findings.json ".messages.$1.same")") same, $(count "$(value review_findings.json ".messages.$1.only_build")") only here, $(count "$(value review_findings.json ".messages.$1.only_reference")") only in the reference"; }
    echo "| Structural messages as the reference's | failures: $(m failures); warnings: $(m warnings); notices: $(m notices) |"
  else
    echo "| Review findings as the reference's | not recorded |"
  fi
fi
wall=$(gnu_time "Elapsed \\(wall clock\\) time \\(h:mm:ss or m:ss\\)") rss=$(gnu_time "Maximum resident set size \\(kbytes\\)")
if [[ -n "$wall" || -n "$rss" ]]; then
  gib="not recorded"; [[ "$rss" =~ ^[0-9]+$ ]] && gib="$(awk -v k="$rss" 'BEGIN {printf "%.1f GiB", k / 1048576}')"
  echo "| Merge | ${wall:-not recorded} wall; $gib maximum resident |"
fi
echo "| Candidate SHA-256 | $(digest "$(cut -d' ' -f1 "$dir/candidate_sha256.txt" 2>/dev/null)") |"
echo
echo "The validation report (its structural messages and the data-quality report) stays on the"
echo "runner, which is discarded after the run; once publishing is cleared, a routine build shows"
echo "it here and in its release notes."
