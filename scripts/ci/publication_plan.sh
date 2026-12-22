#!/usr/bin/env bash
# What a manager build may publish and show, decided once from its settings and read by
# each step of .github/workflows/manager-build.yml. Writes to GITHUB_OUTPUT:
#   evidence_artifact  true only for a routine build once its builds kind is cleared: the
#                      ordinary upload of _ci_outputs (candidate, logs, reports)
#   package_cache      true when cleared and the build is routine, or a reference rebuild
#                      whose candidate a private caller keeps (its cache is private too)
#   release            true only for a routine build on main, cleared, with publish on
#   detail             "full" (CANDIDATE.md and the detailed failure summary) only for a
#                      routine build once cleared; otherwise "compact" (fixed fields only)
# A reference rebuild (REFERENCE set) is a check: it never uploads evidence or releases,
# and shows the compact summary. Anything unexpected (a missing or odd hold result) counts
# as held, so the answer is the most restrictive one.
# Environment: HELD (the hold step's output), REFERENCE (reference_release_tag), RETAIN
# (the private-retention step's output), PUBLISH (true/false), GIT_REF (github.ref).
set -uo pipefail
cleared=false; [[ "${HELD:-}" == false ]] && cleared=true
routine=true; [[ -n "${REFERENCE:-}" ]] && routine=false
retained=false; [[ "${RETAIN:-}" == true ]] && retained=true
evidence=false cache=false release=false detail=compact
if [[ $cleared == true && $routine == true ]]; then
  evidence=true cache=true detail=full
  [[ "${PUBLISH:-}" == true && "${GIT_REF:-}" == refs/heads/main ]] && release=true
elif [[ $cleared == true && $retained == true ]]; then
  cache=true
fi
{
  echo "evidence_artifact=$evidence"
  echo "package_cache=$cache"
  echo "release=$release"
  echo "detail=$detail"
} >> "${GITHUB_OUTPUT:-/dev/stdout}"
echo "Publication plan: evidence artifact $evidence; package cache $cache; release $release; summary $detail ($( [[ $cleared == true ]] && echo cleared || echo held ); $( [[ $routine == true ]] && echo routine || echo 'reference rebuild' ))"
