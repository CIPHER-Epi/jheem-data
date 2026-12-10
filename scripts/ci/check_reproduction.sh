#!/usr/bin/env bash
# Whether a built manager reproduces a reference release, for builds with their own
# workflow (build-syphilis-manager.yml): the same strict check, logging and labels as
# manager-build.yml's "Check that the candidate reproduces the reference" step.
# census/compare.R compares the reference with the candidate (a generic manager
# comparison, as the November 5 reproduction uses); validation/assess_reproduction.R then
# requires that comparison to have exited 0 with a complete report about exactly these two
# files, no structural difference, every array compared, no changed cell, identical data
# and every verified metadata field equal.
#
# The reference is read like any input (scripts/ci/manager_build.sh, fetch_input): from its
# original repository with its listed SHA-256 if .github/historical-inputs.tsv lists it,
# otherwise from DATA_REPO. Both commands' output stays in files under <out-dir>
# (scripts/ci/quiet_step.sh); the job log gets the requirement names and results, the
# comparison's counts and the reference digest.
#
# Usage, from the repository root (REPO or DATA_REPO and GH_TOKEN set):
#   bash scripts/ci/check_reproduction.sh <reference-tag> <asset> <candidate-file> <out-dir>
# Writes <out-dir>/reference_report.json, reference_summary.txt, reference_assessment.txt
# and reference_check.json. Exit status: 0 reproduced; 1 not reproduced, or the check could
# not be completed.
set -uo pipefail
(( $# == 4 )) || { echo "Usage: check_reproduction.sh <reference-tag> <asset> <candidate-file> <out-dir>" >&2; exit 64; }
tag=$1 asset=$2 candidate=$3 out=$4
# shellcheck source=manager_build.sh
source scripts/ci/manager_build.sh
mkdir -p "$out"
rm -f "$out/reference_report.json" "$out/reference_check.json"
[[ -f "$candidate" ]] || { echo "No candidate file"; exit 1; }
fetch_input "$tag" _ci_inputs/reference "$asset" || { echo "Could not read the reference $tag"; exit 1; }
# The digest the reference was verified against (its listed SHA-256 for a historical
# input, GitHub's published one otherwise), as the shared step takes it.
reference_sha=$(awk -F'\t' -v t="$tag" -v a="$asset" '$1 == t && $2 == a {d = $5} END {print d}' _ci_outputs/input_sources.tsv 2>/dev/null)
[[ "$reference_sha" =~ ^[0-9a-f]{64}$ ]] || reference_sha=$(sha256sum "_ci_inputs/reference/$asset" | cut -d' ' -f1)
candidate_sha=$(sha256sum "$candidate" | cut -d' ' -f1)
bash scripts/ci/quiet_step.sh "$out/reference_summary.txt" \
  Rscript census/compare.R "_ci_inputs/reference/$asset" "$candidate" "$out/reference_report.json"
compared=$?
bash scripts/ci/quiet_step.sh "$out/reference_assessment.txt" \
  Rscript validation/assess_reproduction.R "$out/reference_report.json" "$compared" \
  "$tag" "$reference_sha" "$candidate_sha" "$out/reference_check.json"
assessed=$?
[[ -s "$out/reference_check.json" ]] || { echo "The reproduction assessment wrote no result"; exit 1; }
# Fixed labels only: each known requirement's name and result, and the comparison's counts.
jq -r '["Comparison completed", "Report complete", "Report is for these files", "No structural difference",
        "Every array compared", "No changed cells", "Stored data identical", "Verified metadata equivalent",
        "Managers equivalent"] as $known
       | .requirements | to_entries[]
       | "\(if .value.ok == true then "ok  " else "FAIL" end) \(if (.value.requirement | IN($known[])) then .value.requirement else "requirement \(.key + 1)" end)"' \
  "$out/reference_check.json"
jq -r '"Arrays compared: \(.value_delta.arrays_compared | numbers), with differences: \(.value_delta.arrays_with_differences | numbers), changed cells: \(.value_delta.changed_overlap_cells | numbers) of \(.value_delta.cells_compared | numbers); data identical: \(.reproduction.data_identical | booleans)"' \
  "$out/reference_report.json" 2>/dev/null || true
if [[ $assessed -ne 0 ]] || ! jq -e '.reproduced == true' "$out/reference_check.json" > /dev/null; then
  echo "The candidate does not reproduce $tag (comparison exit $compared, assessment exit $assessed)"
  exit 1
fi
echo "Reproduces $tag (${reference_sha:0:12}): every requirement in reference_check.json holds."
