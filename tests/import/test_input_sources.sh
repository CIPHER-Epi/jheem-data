#!/usr/bin/env bash
# Where build inputs come from (scripts/ci/manager_build.sh) and when a build may keep its
# candidate privately (scripts/ci/private_retention.sh), with a stub gh that serves fixture
# releases from two hosts and logs every host it is asked about. No network.
# Run from the repository root: bash tests/import/test_input_sources.sh
set -uo pipefail
root=$(pwd)
box=$(mktemp -d); trap 'rm -rf "$box"' EXIT
failures=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; failures=$((failures + 1)); }

# Fixture releases: $box/hosts/<owner>__<repo>/<tag>/{release.json,<assets>}
slug() { printf '%s' "$1" | sed 's#/#__#'; }
OLD=tfojo1/jheem_analyses NEW=CIPHER-Epi/jheem-data
release() {  # <repo> <tag> <body> <asset=content> ...
  local tag=$2 body=$3 dir="$box/hosts/$(slug "$1")/$2"; shift 3
  mkdir -p "$dir"
  local assets="[]" pair name
  for pair in "$@"; do
    name=${pair%%=*}; printf '%s' "${pair#*=}" > "$dir/$name"
    assets=$(jq --arg n "$name" --arg d "sha256:$(sha256sum "$dir/$name" | cut -d' ' -f1)" '. + [{name: $n, digest: $d}]' <<< "$assets")
  done
  jq -n --arg t "$tag" --arg b "$body" --argjson a "$assets" '{tag_name: $t, body: $b, assets: $a}' > "$dir/release.json"
}
sha() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }
release "$OLD" census-sections-v2026.11.05 "" "s1.rdata=one" "SHA256SUMS.txt=sums"
release "$OLD" census-manager-v2026.11.04 "" "census.manager.rdata=baseline"
release "$OLD" census-manager-v2026.10.25 "" "census.manager.rdata=unlisted"
release "$OLD" census-sections-latest "**Snapshot:** \`census-sections-v2026.11.05\`" "s1.rdata=one"
# A listed release whose asset was replaced after it was listed (GitHub's digest follows it).
release "$OLD" census-manager-v2026.11.05 "" "census.manager.rdata=replaced"
release "$NEW" census-manager-v2027.01.01 "" "census.manager.rdata=new"
mkdir -p "$box/repos"
echo '{"private": true, "visibility": "private"}' > "$box/repos/CIPHER-Epi__private-check.json"
echo '{"private": false, "visibility": "public"}' > "$box/repos/CIPHER-Epi__jheem-data.json"
echo '{"private": true, "visibility": "internal"}' > "$box/repos/CIPHER-Epi__internal.json"

mkdir -p "$box/bin"
cat > "$box/bin/gh" <<'STUB'
#!/usr/bin/env bash
# Stub gh: reads fixtures; logs "<host> <tag>" for each release lookup or download.
box=$GH_STUB_BOX
case "$1 $2" in
  "api repos/"*)
    path=${2#repos/}; jqf=""; [[ "${3:-}" == --jq ]] && jqf=$4
    if [[ "$path" == */releases/tags/* ]]; then
      repo=${path%%/releases/*}; tag=${path##*/tags/}
      echo "$repo $tag" >> "$box/calls"
      f="$box/hosts/$(printf '%s' "$repo" | sed 's#/#__#')/$tag/release.json"
    else
      f="$box/repos/$(printf '%s' "$path" | sed 's#/#__#').json"
    fi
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
    f="$box/hosts/$(printf '%s' "$repo" | sed 's#/#__#')/$tag/release.json"
    [[ -f "$f" ]] || { echo "release not found" >&2; exit 1; }
    jq -r .body "$f" ;;
  *) echo "stub gh: unexpected $*" >&2; exit 2 ;;
esac
STUB
chmod +x "$box/bin/gh"

list="$box/historical-inputs.tsv"
printf '# test list\ncensus-sections-v2026.11.05\ts1.rdata\t%s\t%s\ncensus-sections-v2026.11.05\tSHA256SUMS.txt\t%s\t%s\ncensus-manager-v2026.11.04\tcensus.manager.rdata\t%s\t%s\ncensus-manager-v2026.11.05\tcensus.manager.rdata\t%s\t%s\n' \
  "$OLD" "$(sha one)" "$OLD" "$(sha sums)" "$OLD" "$(sha baseline)" "$OLD" "$(sha original)" > "$list"

run() {  # <name> <bash snippet> [historical list]; a fresh work dir, the helpers sourced, and
         # set -euo pipefail as the workflow steps run
  local work="$box/work-$1"; mkdir -p "$work/_ci_outputs"; : > "$box/calls"
  (cd "$work" && PATH="$box/bin:$PATH" GH_STUB_BOX="$box" REPO=CIPHER-Epi/private-check DATA_REPO="$NEW" \
     HISTORICAL_INPUTS="${3:-$list}" bash -c "set -euo pipefail; source '$root/scripts/ci/manager_build.sh'; $2") > "$box/out-$1" 2>&1
}
hosts() { cut -d' ' -f1 "$box/calls" | sort -u | paste -sd' ' -; }

run list 'check_historical_inputs' && pass "the historical list is well formed" || fail "the historical list was rejected: $(cat "$box/out-list")"

run historical 'fetch_input census-sections-v2026.11.05 in && cat _ci_outputs/input_sources.tsv'
if [[ $? -eq 0 && "$(hosts)" == "$OLD" ]] && grep -q "historical" "$box/out-historical" \
   && [[ -f "$box/work-historical/in/s1.rdata" && -f "$box/work-historical/in/SHA256SUMS.txt" ]]; then
  pass "a listed historical tag is read from $OLD only, every listed asset, recorded as historical"
else fail "historical read: $(cat "$box/out-historical"); hosts: $(hosts)"; fi

run baseline 'download_verified census-manager-v2026.11.04 census.manager.rdata base'
[[ $? -eq 0 && "$(hosts)" == "$OLD" ]] && pass "download_verified routes a listed baseline to $OLD" \
  || fail "baseline: $(cat "$box/out-baseline")"

run replaced 'fetch_input census-manager-v2026.11.05 ref census.manager.rdata'
[[ $? -ne 0 ]] && grep -q "not the expected" "$box/out-replaced" \
  && pass "a historical asset whose bytes changed since it was listed is refused (GitHub's digest is not enough)" \
  || fail "replaced asset was accepted: $(cat "$box/out-replaced")"

run newhost 'fetch_input census-manager-v2027.01.01 n census.manager.rdata && cat _ci_outputs/input_sources.tsv'
[[ $? -eq 0 && "$(hosts)" == "$NEW" ]] && grep -q $'\tnew\t' "$box/out-newhost" \
  && pass "an unlisted tag is read from the data repository and recorded as new" \
  || fail "new-host read: $(cat "$box/out-newhost"); hosts: $(hosts)"

run unlisted 'fetch_input census-manager-v2026.10.25 u census.manager.rdata'
[[ $? -ne 0 && "$(hosts)" == "$NEW" ]] && grep -q "not found on $NEW" "$box/out-unlisted" \
  && pass "an unlisted tag absent from the data repository fails, without trying $OLD" \
  || fail "unlisted tag: $(cat "$box/out-unlisted"); hosts: $(hosts)"

run alias 'resolve_input census-sections-latest'
[[ $? -ne 0 && "$(hosts)" == "$NEW" ]] && pass "an alias missing from the data repository fails, without trying $OLD" \
  || fail "alias resolve: $(cat "$box/out-alias"); hosts: $(hosts)"
run aliasdated 'd=$(dated_release census-sections-latest Snapshot) || d=""; [[ -z "$d" ]]'
[[ $? -eq 0 && "$(hosts)" == "$NEW" ]] && pass "an alias is resolved on the data repository only" \
  || fail "dated_release read $(hosts)"

# The census build compares full censuses: the older single-file releases, or a full one.
pairs='RELEASE_STEM=full-census-manager MANAGER_FILE=full.census.manager.rdata PAIRED_STEM=census-manager PAIRED_FILE=census.manager.rdata'
release "$NEW" full-census-manager-v2027.01.01 "" "full.census.manager.rdata=newfull"
run fullold "$pairs; require_full_census_input census-manager-v2026.11.04 && fetch_manager census-manager-v2026.11.04 b && grep -q baseline b/full.census.manager.rdata && [[ ! -e b/census.manager.rdata ]]"
[[ $? -eq 0 ]] && pass "census build: an older single-file census is read as the full one" || fail "fullold: $(cat "$box/out-fullold")"
run fullnew "$pairs; require_full_census_input full-census-manager-v2027.01.01 && fetch_manager full-census-manager-v2027.01.01 b && grep -q newfull b/full.census.manager.rdata"
[[ $? -eq 0 ]] && pass "census build: a full census release is read as it is" || fail "fullnew: $(cat "$box/out-fullnew")"
for smaller in census-manager-v2027.01.01 census-manager-latest; do
  run smaller "$pairs; require_full_census_input $smaller"
  [[ $? -ne 0 ]] && grep -q "is the smaller census" "$box/out-smaller" && pass "census build: $smaller, the smaller census, is refused as the one to compare with" \
    || fail "smaller census accepted: $smaller"
done
run otherm 'MANAGER_FILE=census.manager.rdata; require_full_census_input census-manager-v2027.01.01 && fetch_manager census-manager-v2027.01.01 b && [[ -f b/census.manager.rdata ]]'
[[ $? -eq 0 ]] && pass "a manager released as one file is read under its own name" || fail "otherm: $(cat "$box/out-otherm")"

run asset 'fetch_input census-sections-v2026.11.05 a provenance.json'
[[ $? -ne 0 ]] && grep -q "not listed" "$box/out-asset" && pass "an asset of a historical tag that is not listed is refused" \
  || fail "unlisted asset: $(cat "$box/out-asset")"

for bad in $'census-sections-latest\tx\ttfojo1/jheem_analyses\t'"$(sha x)" \
           $'census-manager-v2026.11.04\tcensus.manager.rdata\ttfojo1/jheem_analyses\tnot-a-digest' \
           $'census-manager-v2026.11.04\tcensus.manager.rdata\ttfojo1/jheem_analyses\t'"$(sha baseline)"; do
  cp "$list" "$box/bad.tsv"; printf '%s\n' "$bad" >> "$box/bad.tsv"
  (HISTORICAL_INPUTS="$box/bad.tsv" REPO=x bash -c "source '$root/scripts/ci/manager_build.sh'; check_historical_inputs") > /dev/null 2>&1 \
    && fail "malformed list accepted: ${bad:0:40}" || pass "malformed list refused: ${bad:0:40}…"
done

# The historical list fails closed: missing, empty, a directory or unreadable, no input
# of any kind is read, and its historical tags are never taken for new ones.
empty="$box/empty.tsv"; : > "$empty"
mkdir -p "$box/dir.tsv"
unreadable="$box/unreadable.tsv"; cp "$list" "$unreadable"; chmod 000 "$unreadable"
cases="missing:$box/no-such-list.tsv empty:$empty directory:$box/dir.tsv"
if [[ -r "$unreadable" ]]; then echo "skip unreadable list case (running as root)"; else cases="$cases unreadable:$unreadable"; fi
for c in $cases; do
  what=${c%%:*}; file=${c#*:}
  for snippet in 'resolve_input census-manager-v2026.11.04' 'fetch_input census-manager-v2026.11.04 x census.manager.rdata' \
                 'resolve_input census-manager-v2027.01.01' 'check_historical_inputs'; do
    run "closed-$what" "$snippet" "$file"
    if [[ $? -ne 0 && ! -s "$box/calls" ]] && grep -q "missing, empty or unreadable" "$box/out-closed-$what"; then :
    else fail "a $what list: '$snippet' went ahead (hosts: $(hosts)): $(cat "$box/out-closed-$what")"; continue 2; fi
  done
  pass "a $what historical list stops every input, contacting no host"
done
chmod 600 "$unreadable"
comments="$box/comments.tsv"; printf '# no historical inputs\n' > "$comments"
run comments 'check_historical_inputs && resolve_input census-manager-v2027.01.01' "$comments"
[[ $? -eq 0 && "$(hosts)" == "$NEW" ]] && pass "a list with no entries (only comments) reads every input from the data repository" \
  || fail "comments-only list: $(cat "$box/out-comments")"

# Private retention: only a private repository other than the source, on a clean answer.
retention() {  # <running> <source>
  local out="$box/gh_output"; : > "$out"
  PATH="$box/bin:$PATH" GH_STUB_BOX="$box" GITHUB_OUTPUT="$out" \
    bash "$root/scripts/ci/private_retention.sh" "$1" "$2" > /dev/null 2>&1
  echo "$? $(cat "$out")"
}
[[ "$(retention CIPHER-Epi/private-check "$NEW")" == "0 retain=true" ]] && pass "a private caller may keep its candidate" \
  || fail "private caller: $(retention CIPHER-Epi/private-check "$NEW")"
for case in "$NEW $NEW:the source repository itself" "CIPHER-Epi/jheem-data CIPHER-Epi/other:a public repository" \
            "CIPHER-Epi/internal $NEW:an internal repository" "CIPHER-Epi/missing $NEW:a repository GitHub does not describe" \
            "bad $NEW:a malformed name"; do
  args=${case%%:*}; what=${case#*:}
  [[ "$(retention $args)" == "1 retain=false" ]] && pass "no candidate is kept for $what" || fail "$what: $(retention $args)"
done
PATH="$box/bin-missing:/usr/bin:/bin" bash scripts/ci/private_retention.sh CIPHER-Epi/private-check "$NEW" > /dev/null 2>&1 \
  && fail "kept a candidate without gh" || pass "no candidate is kept when gh is unavailable"

if (( failures )); then echo "$failures input-source test(s) failed"; exit 1; fi
echo "Input source and private retention tests passed"
