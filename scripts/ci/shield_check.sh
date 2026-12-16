#!/usr/bin/env bash
# Ask the private analysis repository to check one census pair with SHIELD, wait, and write
# the answer. The check itself, SHIELD and its logs stay there; only the answer comes back.
# Usage: shield_check.sh <pair.json> <answer.json>
#        shield_check.sh --connection-test <answer.json>
# Environment: APP_TOKEN (the GitHub App's one-hour token, Actions read and write on
# CHECK_REPO only), CHECK_REPO, CHECK_WORKFLOW, CHECK_REF; WAIT_MINUTES and POLL_SECONDS
# optionally.
# The answer is {result, detail, private_run}:
#   pass, fail      what the check's Result job said
#   inconclusive    what it said, or no usable answer: no token, the check did not start or
#                   finish in time, or it ended in any way that isn't one clear result
# Exits 0 once an answer is written, whatever it is. Never reads the private run's logs.
# --connection-test sends a request the check refuses in its first step (no data, no
# SHIELD). The connection works if the answer is the check's own "inconclusive".
set -euo pipefail
[[ $# -eq 2 ]] || { echo "Usage: shield_check.sh <pair.json>|--connection-test <answer.json>" >&2; exit 64; }
pair=$1 answer=$2 run_url=""
WAIT_MINUTES=${WAIT_MINUTES:-50} POLL_SECONDS=${POLL_SECONDS:-30}
api() { GH_TOKEN="$APP_TOKEN" gh api -H "X-GitHub-Api-Version: 2026-03-10" "$@"; }
finish() {  # <result> <detail>
  jq -n --arg r "$1" --arg d "$2" --arg u "$run_url" '{result: $r, detail: $d, private_run: $u}' > "$answer"
  echo "SHIELD check: $1${2:+ ($2)}"
  exit 0
}
[[ -n "${APP_TOKEN:-}" ]] || finish inconclusive "the check is not connected: no GitHub App token"

if [[ "$pair" == --connection-test ]]; then
  zeros=$(printf '0%.0s' {1..64})
  request=$(jq -n --arg z "$zeros" '{full_tag: "connection-test", full_sha256: $z, smaller_tag: "connection-test", smaller_sha256: $z}')
else
  request=$(jq -e '{full_tag: .full.tag, full_sha256: .full.sha256, smaller_tag: .smaller.tag, smaller_sha256: .smaller.sha256}' "$pair")
fi
started=$(jq -n --arg ref "$CHECK_REF" --argjson inputs "$request" '{ref: $ref, inputs: $inputs}' \
  | api -X POST "repos/$CHECK_REPO/actions/workflows/$CHECK_WORKFLOW/dispatches" --input - 2> /dev/null) \
  || finish inconclusive "the check did not start"
id=$(jq -r '.workflow_run_id // empty' <<< "$started" 2> /dev/null || true)
[[ "$id" =~ ^[0-9]+$ ]] || finish inconclusive "GitHub did not say which run it started"
run_url="https://github.com/$CHECK_REPO/actions/runs/$id"
echo "Started the private check: run $id"

deadline=$((SECONDS + WAIT_MINUTES * 60)) run=""
while :; do
  # A failed lookup is retried until the deadline.
  run=$(api "repos/$CHECK_REPO/actions/runs/$id" 2> /dev/null) || run=""
  [[ "$(jq -r '.status // empty' <<< "${run:-null}" 2> /dev/null)" == completed ]] && break
  (( SECONDS < deadline )) || finish inconclusive "no answer within $WAIT_MINUTES minutes"
  sleep "$POLL_SECONDS"
done
# The Result job has one step per answer; exactly the one that applies runs.
said=$(api "repos/$CHECK_REPO/actions/runs/$id/jobs?per_page=100" 2> /dev/null \
  | jq -r '[.jobs[] | select(.name == "Result") | .steps[]? | select(.conclusion == "success") | .name
            | capture("^Result: (?<r>pass|fail|inconclusive)$").r] | join(" ")' 2> /dev/null) || said=""
conclusion=$(jq -r '.conclusion // empty' <<< "$run")
case "$said $conclusion" in
  "pass success") finish pass "" ;;
  "fail failure") finish fail "" ;;
  "inconclusive failure") finish inconclusive "" ;;
  *) finish inconclusive "the run ended without a clear result" ;;
esac
