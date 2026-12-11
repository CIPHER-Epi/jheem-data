#!/usr/bin/env bash
# scripts/ci/run_writes.sh with fabricated release and cache listings: what existed before a
# run (a release, its assets, a cache on the same ref, a cache saved for another ref during
# the run) is not a write; a release published, an asset uploaded, or a cache saved for the
# run's ref after the run started is; unreadable listings never pass.
# Run from the repository root: bash tests/import/test_run_writes.sh
set -uo pipefail
box=$(mktemp -d); trap 'rm -rf "$box"' EXIT
failures=0
check() { local d=$1; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; failures=$((failures + 1)); fi; }
START=2026-12-12T15:00:00Z REF=refs/pull/5/merge

# Before the run: a published release with one asset, a cache for this ref, and one for main.
cat > "$box/releases.json" <<'EOF'
[{"tag_name": "syphilis-manager-v2026.12.20", "published_at": "2026-12-12T09:00:00Z",
  "assets": [{"name": "syphilis.manager.rdata", "created_at": "2026-12-12T08:59:00Z", "updated_at": "2026-12-12T08:59:30Z"}]}]
EOF
cat > "$box/caches.json" <<'EOF'
[{"key": "r-packages-Linux-r4.6.2-old", "ref": "refs/pull/5/merge", "created_at": "2026-12-11T10:00:00.123456Z"},
 {"key": "r-packages-Linux-r4.6.2-main", "ref": "refs/heads/main", "created_at": "2026-12-12T15:01:00Z"}]
EOF
run() {  # <name> <releases> <caches>; sets status and out
  out="$box/$1.json"
  bash scripts/ci/run_writes.sh "$2" "$3" "$START" "$REF" "$out" > "$box/$1.txt" 2>&1
  status=$?
}
with() {  # <base file> <jq filter> <new file>: a copy with one change
  jq "$2" "$1" > "$3"
}

run baseline "$box/releases.json" "$box/caches.json"
check "a pre-existing release and caches (one saved for main during the run) with no writes: passes" \
  bash -c "[[ $status -eq 0 && \$(jq .writes '$out') -eq 0 && \$(jq .pre_existing_releases '$out') -eq 1 && \$(jq .pre_existing_caches '$out') -eq 2 ]]"

with "$box/releases.json" '. + [{"tag_name": "syphilis-manager-v2026.12.12", "published_at": "2026-12-12T15:05:00Z", "assets": []}]' "$box/r-new.json"
run release "$box/r-new.json" "$box/caches.json"
check "a release published after the run started is a write, beside the pre-existing one" \
  bash -c "[[ $status -eq 1 && \$(jq -r '.releases[0]' '$out') == syphilis-manager-v2026.12.12 && \$(jq .pre_existing_releases '$out') -eq 1 ]]"

with "$box/releases.json" '.[0].assets += [{"name": "validation_report.txt", "created_at": "2026-12-12T15:02:00Z", "updated_at": "2026-12-12T15:02:00Z"}]' "$box/r-asset.json"
run asset "$box/r-asset.json" "$box/caches.json"
check "an asset uploaded to the pre-existing release during the run is a write" \
  bash -c "[[ $status -eq 1 && \$(jq -r '.assets[0]' '$out') == syphilis-manager-v2026.12.20/validation_report.txt ]]"

with "$box/releases.json" '.[0].assets[0].updated_at = "2026-12-12T15:03:00Z"' "$box/r-replaced.json"
run replaced "$box/r-replaced.json" "$box/caches.json"
check "a pre-existing asset replaced during the run is a write" bash -c "[[ $status -eq 1 ]]"

with "$box/caches.json" '. + [{"key": "r-packages-Linux-r4.6.2-new", "ref": "refs/pull/5/merge", "created_at": "2026-12-12T15:00:00.5Z"}]' "$box/c-new.json"
run cache "$box/releases.json" "$box/c-new.json"
check "a cache saved for the run's ref after it started is a write (fractional seconds included)" \
  bash -c "[[ $status -eq 1 && \$(jq -r '.caches[0]' '$out') == r-packages-Linux-r4.6.2-new ]]"

echo 'not json' > "$box/bad.json"
run unreadable "$box/bad.json" "$box/caches.json"
check "an unreadable listing never passes" bash -c "[[ $status -eq 2 ]]"
bash scripts/ci/run_writes.sh "$box/releases.json" "$box/caches.json" "" "$REF" "$box/x.json" > /dev/null 2>&1
check "a missing start time never passes" bash -c "[[ $? -eq 2 ]]"

(( failures == 0 )) || { echo "$failures run-writes check(s) failed"; exit 1; }
echo "Run write attribution checks passed"
