#!/usr/bin/env bash
# Whether a build may keep its candidate as an artifact for a private check. Only a
# caller of manager-build.yml that asks for it (retain_candidate) runs this. The answer
# is yes (retain=true on GITHUB_OUTPUT, exit 0) only when GitHub reports the repository
# running the build as private and it is not the repository the build code comes from:
# the candidate then goes to that private repository's own artifacts. This repository's
# own builds never keep one (see .github/publication-hold). Anything else, including a
# failed or unexpected API answer, writes retain=false and exits 1, so a requested
# private check fails instead of going ahead without its candidate.
# Usage: bash scripts/ci/private_retention.sh <running-repository> <source-repository>
set -uo pipefail
running=${1:-} source=${2:-}
refuse() { echo "retain=false" >> "${GITHUB_OUTPUT:-/dev/null}"; echo "Not keeping the candidate: $*" >&2; exit 1; }
[[ "$running" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ && "$source" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] \
  || refuse "usage: private_retention.sh <running-repository> <source-repository>"
lower() { tr '[:upper:]' '[:lower:]' <<< "$1"; }
[[ "$(lower "$running")" != "$(lower "$source")" ]] || refuse "$running is the build code's own repository"
answer=$(gh api "repos/$running" --jq '"\(.private) \(.visibility)"' 2>/dev/null) \
  || refuse "could not read the visibility of $running"
[[ "$answer" == "true private" ]] || refuse "$running is not private (GitHub reports: ${answer:-nothing})"
echo "retain=true" >> "${GITHUB_OUTPUT:-/dev/null}"
echo "Keeping the candidate as an artifact of the private repository $running"
