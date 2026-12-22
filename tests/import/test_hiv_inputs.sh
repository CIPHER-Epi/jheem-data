#!/usr/bin/env bash
# The HIV build's own inputs (data_processing/hiv.surveillance.manager/ci/inputs.sh): the
# movement archive, the census and the consumer check's syphilis manager. Runs the real
# script with a stub gh serving fixture releases from two hosts (no network, no data):
#   - routine defaults: the latest aliases, read from the data repository only, and a blank
#     census input: the declared census (a fixture declaration naming the listed Nov 5
#     census), a historical input read from its original host only; an alias missing from
#     the data repository is an error even
#     when the original host has it (no fallback);
#   - a rebuild: each input by its dated tag, listed historical tags read from their
#     original host only, and the dated consumer recorded as the Dec 2 build recorded it;
#   - a consumer tag that is not a syphilis manager release is refused.
# Run from the repository root: bash tests/import/test_hiv_inputs.sh
set -uo pipefail
root=$(pwd)
[[ -f data_processing/hiv.surveillance.manager/ci/inputs.sh ]] || { echo "Run from the repository root" >&2; exit 2; }
box=$(mktemp -d); trap 'rm -rf "$box"' EXIT
failures=0
check() { local d=$1; shift; if "$@"; then echo "ok   $d"; else echo "FAIL $d"; failures=$((failures + 1)); fi; }
OLD=tfojo1/jheem_analyses NEW=CIPHER-Epi/jheem-data
slug() { printf '%s' "$1" | sed 's#/#__#'; }
release() {  # <repo> <tag> <body> <asset=file-or-text> ...
  local tag=$2 body=$3 dir="$box/hosts/$(slug "$1")/$2"; shift 3
  mkdir -p "$dir"; local assets="[]" pair name src
  for pair in "$@"; do
    name=${pair%%=*}; src=${pair#*=}
    if [[ -f "$src" ]]; then cp "$src" "$dir/$name"; else printf '%s' "$src" > "$dir/$name"; fi
    assets=$(jq --arg n "$name" --arg d "sha256:$(sha256sum "$dir/$name" | cut -d' ' -f1)" '. + [{name: $n, digest: $d}]' <<< "$assets")
  done
  jq -n --arg t "$tag" --arg b "$body" --argjson a "$assets" '{tag_name: $t, body: $b, assets: $a}' > "$dir/release.json"
}
# A tiny movement archive with the path inputs.sh extracts.
mkdir -p "$box/tar/data_raw/movement/county.to.county"; echo "fixture" > "$box/tar/data_raw/movement/county.to.county/a.txt"
tar -czf "$box/movement.tar.gz" -C "$box/tar" data_raw
release "$OLD" data-raw-v2026.11.05 "" "data-raw-movement.tar.gz=$box/movement.tar.gz"
release "$OLD" census-manager-v2026.11.05 "" "census.manager.rdata=census-fixture"
release "$OLD" syphilis-manager-v2026.10.30 "" "syphilis.manager.rdata=syphilis-oct30-fixture"
# The original host still has latest aliases; they must never be read from there.
release "$OLD" syphilis-manager-latest "**Promoted from:** \`syphilis-manager-v2026.10.30\`" "syphilis.manager.rdata=syphilis-oct30-fixture"
release "$NEW" data-raw-latest "**Points to:** \`data-raw-v2027.01.01\`" "data-raw-movement.tar.gz=$box/movement.tar.gz"
release "$NEW" census-manager-latest "**Promoted from:** \`census-manager-v2027.01.01\`" "census.manager.rdata=census-new"
release "$NEW" syphilis-manager-latest "**Promoted from:** \`syphilis-manager-v2027.01.02\`" "syphilis.manager.rdata=syphilis-new"
# On the original host, for a manager reading its shared inputs there (SHARED_INPUTS_REPO): a raw
# data alias and the unlisted dated release it names.
release "$OLD" data-raw-latest "**Points to:** \`data-raw-v2026.12.09\`" "data-raw-movement.tar.gz=$box/movement.tar.gz"
release "$OLD" data-raw-v2026.12.09 "" "data-raw-movement.tar.gz=$box/movement.tar.gz"
# The dated releases the aliases name (each alias is resolved once, then its dated release read).
release "$NEW" data-raw-v2027.01.01 "" "data-raw-movement.tar.gz=$box/movement.tar.gz"
release "$NEW" syphilis-manager-v2027.01.02 "" "syphilis.manager.rdata=syphilis-new"
release "$NEW" syphilis-manager-v2027.01.03 "" "syphilis.manager.rdata=syphilis-newer"
sha() { sha256sum "$box/hosts/$(slug "$1")/$2/$3" | cut -d' ' -f1; }
printf '# fixture list\n%s\t%s\t%s\t%s\n' \
  data-raw-v2026.11.05 data-raw-movement.tar.gz "$OLD" "$(sha "$OLD" data-raw-v2026.11.05 data-raw-movement.tar.gz)" \
  census-manager-v2026.11.05 census.manager.rdata "$OLD" "$(sha "$OLD" census-manager-v2026.11.05 census.manager.rdata)" \
  syphilis-manager-v2026.10.30 syphilis.manager.rdata "$OLD" "$(sha "$OLD" syphilis-manager-v2026.10.30 syphilis.manager.rdata)" \
  > "$box/list.tsv"

mkdir -p "$box/bin"
cat > "$box/bin/gh" <<'STUB'
#!/usr/bin/env bash
# Stub gh: fixture releases; logs "<host> <tag>" for each lookup or download.
box=$GH_STUB_BOX
case "$1 $2" in
  "api repos/"*)
    path=${2#repos/}; jqf=""; [[ "${3:-}" == --jq ]] && jqf=$4
    repo=${path%%/releases/*}; tag=${path##*/tags/}; echo "$repo $tag" >> "$box/calls"
    f="$box/hosts/$(printf '%s' "$repo" | sed 's#/#__#')/$tag/release.json"
    [[ -f "$f" ]] || { echo "HTTP 404: Not Found" >&2; exit 1; }
    if [[ -n "$jqf" ]]; then jq -r "$jqf" "$f"; else cat "$f"; fi ;;
  "release download")
    tag=$3; shift 3; repo= pattern= dir=.
    while (( $# )); do case $1 in --repo) repo=$2; shift 2;; --pattern) pattern=$2; shift 2;; --dir) dir=$2; shift 2;; *) shift;; esac; done
    echo "$repo $tag" >> "$box/calls"
    src="$box/hosts/$(printf '%s' "$repo" | sed 's#/#__#')/$tag/$pattern"
    [[ -f "$src" ]] || { echo "no asset $pattern" >&2; exit 1; }
    mkdir -p "$dir"; cp "$src" "$dir/" ;;
  "release view")
    tag=$3; repo=$5; echo "$repo $tag" >> "$box/calls"
    d="$box/hosts/$(printf '%s' "$repo" | sed 's#/#__#')/$tag"; f="$d/release.json"
    [[ -f "$f" ]] || { echo "release not found" >&2; exit 1; }
    jq -r .body "$f"
    # A promotion right after this lookup: the alias then names, and holds, another release.
    if [[ -d "$d.promoted" ]]; then rm -rf "$d"; mv "$d.promoted" "$d"; fi ;;
  *) echo "stub gh: unexpected $*" >&2; exit 2 ;;
esac
STUB
chmod +x "$box/bin/gh"

run() {  # <name> <env assignments ...>: the real inputs.sh in a fresh workspace
  local name=$1; shift
  local work="$box/work-$name"; mkdir -p "$work/_ci_outputs" "$work/data_processing/hiv.surveillance.manager/ci" "$work/scripts/ci"
  cp "$root/data_processing/hiv.surveillance.manager/ci/inputs.sh" "$work/data_processing/hiv.surveillance.manager/ci/"
  cp "$root/scripts/ci/manager_build.sh" "$work/scripts/ci/"
  # Fixture declaration: the census before any change (listed below), whatever the repository declares
  mkdir -p "$work/data_processing/census.manager"
  echo census-manager-v2026.11.05 > "$work/data_processing/census.manager/FULL_CENSUS_RELEASE"
  : > "$work/_ci_outputs/input_identity.txt"; : > "$work/_ci_outputs/build_info_rows.md"; : > "$box/calls"
  (cd "$work" && env PATH="$box/bin:$PATH" GH_STUB_BOX="$box" REPO="$NEW" DATA_REPO="$NEW" \
     HISTORICAL_INPUTS="$box/list.tsv" SYPHILIS_CONSUMER_RELEASE= GITHUB_ENV="$work/github_env" \
     CENSUS_DECLARATION=data_processing/census.manager/FULL_CENSUS_RELEASE "$@" \
     bash data_processing/hiv.surveillance.manager/ci/inputs.sh) > "$box/out-$name" 2>&1
}
hosts() { cut -d' ' -f1 "$box/calls" | sort -u | paste -sd' ' -; }
identity() { cat "$box/work-$1/_ci_outputs/input_identity.txt"; }

run routine RAW_RELEASE=data-raw-latest CENSUS_RELEASE=
check "routine defaults: inputs.sh succeeds" test $? -eq 0
check "routine defaults: every input but the declared census read from $NEW only" \
  test "$(grep -v ' census-manager-v2026.11.05$' "$box/calls" | cut -d' ' -f1 | sort -u)" == "$NEW"
check "routine defaults: the declared census read from $OLD only" \
  test "$(grep ' census-manager-v2026.11.05$' "$box/calls" | cut -d' ' -f1 | sort -u)" == "$OLD"
check "routine defaults: the census recorded as declared" bash -c "
  grep -qx 'census_release=census-manager-v2026.11.05' '$box/work-routine/_ci_outputs/input_identity.txt' &&
  grep -qx 'census_release_source=declared' '$box/work-routine/_ci_outputs/input_identity.txt'"
check "routine defaults: the consumer check uses syphilis-manager-latest's promoted release" \
  grep -qx 'syphilis_consumer_release=syphilis-manager-v2027.01.02' <(identity routine)

run rebuild RAW_RELEASE=data-raw-v2026.11.05 CENSUS_RELEASE=census-manager-v2026.11.05 \
  SYPHILIS_CONSUMER_RELEASE=syphilis-manager-v2026.10.30
check "a rebuild: inputs.sh succeeds" test $? -eq 0
check "a rebuild: every input read from $OLD only" test "$(hosts)" == "$OLD"
check "a rebuild: recorded as the Dec 2 build recorded them" bash -c "
  grep -qx 'raw_data_exact=data-raw-v2026.11.05' <(cat '$box/work-rebuild/_ci_outputs/input_identity.txt') &&
  grep -qx 'census_exact=census-manager-v2026.11.05' '$box/work-rebuild/_ci_outputs/input_identity.txt' &&
  grep -qx 'syphilis_consumer_release=syphilis-manager-v2026.10.30' '$box/work-rebuild/_ci_outputs/input_identity.txt'"
check "a rebuild: the consumer's syphilis manager is the dated one" \
  cmp -s "$box/work-rebuild/_ci_inputs/consumer/syphilis.manager.rdata" "$box/hosts/$(slug "$OLD")/syphilis-manager-v2026.10.30/syphilis.manager.rdata"
check "a rebuild: the build info names the dated consumer" grep -qF '| **Consumer check syphilis** | `syphilis-manager-v2026.10.30` |' "$box/work-rebuild/_ci_outputs/build_info_rows.md"

# HIV until syphilis moves (config.sh: SHARED_INPUTS_REPO): its raw data and syphilis manager are
# read from the original host, aliases included; the census as declared; nothing from $NEW.
run shared RAW_RELEASE=data-raw-latest CENSUS_RELEASE= SHARED_INPUTS_REPO="$OLD"
check "shared inputs: inputs.sh succeeds" test $? -eq 0
check "  every input read from $OLD, none from $NEW" test "$(hosts)" == "$OLD"
check "  the raw data alias resolved there once, and its dated release read with GitHub's digest" bash -c "
  grep -qx 'raw_data_exact=data-raw-v2026.12.09' '$box/work-shared/_ci_outputs/input_identity.txt' &&
  awk -F'\t' -v o='$OLD' '\$1 == \"data-raw-v2026.12.09\" && \$2 == \"data-raw-movement.tar.gz\" && \$3 == o && \$4 == \"shared\" {f = 1} END {exit !f}' '$box/work-shared/_ci_outputs/input_sources.tsv'"
check "  the syphilis alias resolved there, its listed dated release read as historical" bash -c "
  grep -qx 'syphilis_consumer_release=syphilis-manager-v2026.10.30' '$box/work-shared/_ci_outputs/input_identity.txt' &&
  awk -F'\t' -v o='$OLD' '\$1 == \"syphilis-manager-v2026.10.30\" && \$2 == \"syphilis.manager.rdata\" && \$3 == o && \$4 == \"historical\" {f = 1} END {exit !f}' '$box/work-shared/_ci_outputs/input_sources.tsv'"
host_of() { (cd "$root" && env SHARED_INPUTS_REPO="$1" DATA_REPO="$NEW" HISTORICAL_INPUTS="$box/list.tsv" bash -c 'source scripts/ci/manager_build.sh; input_host "$0"' "$2"); }
check "  sections and baselines stay on $NEW" test "$(host_of "$OLD" hiv-sections-latest) $(host_of "$OLD" hiv-surveillance-manager-latest)" == "new $NEW new $NEW"
check "  an odd SHARED_INPUTS_REPO is refused" bash -c "$(declare -f host_of); root='$root' box='$box' NEW='$NEW'; ! host_of 'not a repo' data-raw-latest 2>/dev/null"

# A promotion while the build runs (review 12-22, #7): the syphilis alias moves on right after
# it is first looked up. What is recorded and what is downloaded must be the same release.
cp -R "$box/hosts/$(slug "$NEW")/syphilis-manager-v2027.01.03" "$box/hosts/$(slug "$NEW")/syphilis-manager-latest.promoted"
jq '.body = "**Promoted from:** `syphilis-manager-v2027.01.03`"' "$box/hosts/$(slug "$NEW")/syphilis-manager-latest/release.json" \
  > "$box/hosts/$(slug "$NEW")/syphilis-manager-latest.promoted/release.json"
run moving RAW_RELEASE=data-raw-latest CENSUS_RELEASE=
check "a promotion during the build: inputs.sh succeeds" test $? -eq 0
check "  the release recorded is the one downloaded" bash -c "
  grep -qx 'syphilis_consumer_release=syphilis-manager-v2027.01.02' '$box/work-moving/_ci_outputs/input_identity.txt' &&
  cmp -s '$box/work-moving/_ci_inputs/consumer/syphilis.manager.rdata' '$box/hosts/$(slug "$NEW")/syphilis-manager-v2027.01.02/syphilis.manager.rdata'"

rm -rf "$box/hosts/$(slug "$NEW")/syphilis-manager-latest"
run missing RAW_RELEASE=data-raw-latest CENSUS_RELEASE=
check "an alias missing from $NEW is an error" test $? -ne 0
check "  and it is never read from $OLD, which has it (only the declared census is read there)" bash -c \
  "! grep -v ' census-manager-v2026.11.05$' '$box/calls' | grep -q '^$OLD '"

run unlisted RAW_RELEASE=data-raw-v2026.11.05 CENSUS_RELEASE=census-manager-v2026.11.05 \
  SYPHILIS_CONSUMER_RELEASE=syphilis-manager-v2026.12.04
check "a dated consumer that is not listed is looked up on $NEW only, and fails" bash -c \
  "[[ \$(grep -c 'syphilis-manager-v2026.12.04' '$box/calls') -ge 1 ]] && ! grep -q '^$OLD syphilis-manager-v2026.12.04' '$box/calls' && ! grep -q 'syphilis_consumer' '$box/work-unlisted/_ci_outputs/input_identity.txt'"

run wrong RAW_RELEASE=data-raw-v2026.11.05 CENSUS_RELEASE=census-manager-v2026.11.05 \
  SYPHILIS_CONSUMER_RELEASE=census-manager-v2026.11.05
check "a consumer tag that is not a syphilis manager release is refused" test $? -ne 0

if [[ $failures -gt 0 ]]; then echo "$failures check(s) failed"; exit 1; fi
echo "HIV input checks passed"
