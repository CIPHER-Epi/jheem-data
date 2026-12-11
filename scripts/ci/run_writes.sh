#!/usr/bin/env bash
# Releases and caches attributable to one workflow run, from the repository's listings, for
# checks that must show a run wrote nothing (.github/workflows/syphilis-log-safety-check.yml).
# Anything that existed before the run (an earlier release, another branch's cache) is not
# counted, so the check keeps working once this repository has releases and caches.
#
# Attributed to the run:
#   - a release published at or after the run started (published_at);
#   - an asset created or updated at or after the run started, in any release (an upload to an
#     existing release);
#   - a cache created at or after the run started for the run's ref (caches are scoped to the
#     ref whose run saved them; restoring one does not change its created_at).
# Not visible: draft releases (only to tokens that can push; a run with contents: read can't
# create them either) and bare tags (no timestamp in the API; the run's checkout has no
# push credentials). Another workflow writing a release in the same minutes would be counted:
# a false alarm, never a missed write.
#
# Usage: bash scripts/ci/run_writes.sh <releases.json> <caches.json> <run-started-at> <ref> <out.json>
#   releases.json  a JSON array of release objects (GET /repos/{repo}/releases, all pages)
#   caches.json    a JSON array of cache objects (GET /repos/{repo}/actions/caches, .actions_caches, all pages)
#   run-started-at the run's run_started_at (ISO 8601, UTC)
#   ref            the run's ref (github.ref, e.g. refs/pull/5/merge)
# Writes <out.json> {releases, assets, caches, writes, pre_existing_releases, pre_existing_caches}
# and prints one line. Exit status: 0 no writes; 1 writes attributed to the run; 2 the
# listings or the start time can't be read (never a pass).
set -uo pipefail
(( $# == 5 )) || { echo "Usage: run_writes.sh <releases.json> <caches.json> <run-started-at> <ref> <out.json>" >&2; exit 64; }
releases=$1 caches=$2 start=$3 ref=$4 out=$5
[[ "$start" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?Z$ ]] \
  || { echo "Not an ISO 8601 UTC start time: '$start'" >&2; exit 2; }
[[ "$ref" =~ ^refs/[A-Za-z0-9._/-]+$ ]] || { echo "Not a ref: '$ref'" >&2; exit 2; }
for f in "$releases" "$caches"; do
  jq -e 'type == "array"' "$f" > /dev/null 2>&1 || { echo "Not a JSON array: $f" >&2; exit 2; }
done
jq -n --slurpfile r "$releases" --slurpfile c "$caches" --arg start "$start" --arg ref "$ref" '
  def t: if type == "string" then sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601 else null end;
  ($start | t) as $s
  | [$r[0][] | select((.published_at | t) as $p | $p != null and $p >= $s) | .tag_name] as $rel
  | [$r[0][] | .tag_name as $tag | .assets[]?
     | select(([.created_at, .updated_at] | map(t) | map(select(. != null)) | max // 0) >= $s)
     | "\($tag)/\(.name)"] as $assets
  | [$c[0][] | select(.ref == $ref and ((.created_at | t) // 0) >= $s) | .key] as $caches
  | {schema_version: 1, run_started_at: $start, ref: $ref,
     releases: $rel, assets: $assets, caches: $caches,
     writes: (($rel | length) + ($assets | length) + ($caches | length)),
     pre_existing_releases: (($r[0] | length) - ($rel | length)),
     pre_existing_caches: (($c[0] | length) - ($caches | length))}' > "$out" \
  || { echo "Could not read the listings" >&2; exit 2; }
jq -r '"Writes attributable to this run: \(.writes) (releases published: \(.releases | length); assets uploaded: \(.assets | length); caches saved for \(.ref): \(.caches | length)); not counted, from before the run or other refs: \(.pre_existing_releases) releases, \(.pre_existing_caches) caches"' "$out"
jq -r '(.releases[] | "  release published: \(.)"), (.assets[] | "  asset uploaded: \(.)"), (.caches[] | "  cache saved: \(.)")' "$out"
[[ "$(jq -r .writes "$out")" == 0 ]]
