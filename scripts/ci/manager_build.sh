# Shell functions for the shared manager build (.github/workflows/manager-build.yml)
# and the per-manager steps in data_processing/<manager>/ci/. Source this file; the
# functions use the gh CLI with GH_TOKEN. REPO is the repository running the build (where
# a build would publish); DATA_REPO is where its input releases are read from (REPO unless
# the caller names another).
#
# Where each input comes from:
#   - A historical input is a dated release published in tfojo1/jheem_analyses before this
#     repository existed. It is read only if .github/historical-inputs.tsv lists it, from
#     the repository named there, and each asset must have the SHA-256 recorded there when
#     it was listed (GitHub's releases are mutable; the published digest is recorded too).
#   - A shared input: while a manager's config.sh names SHARED_INPUTS_REPO (HIV, while the
#     syphilis manager and the raw data it shares are still published in tfojo1/jheem_analyses),
#     its raw data and syphilis manager (data-raw-*, syphilis-manager-*), aliases included,
#     are read from that repository, unless listed as historical, and checked against the
#     digest GitHub publishes.
#   - Every other input, including every other *-latest alias, is read from DATA_REPO only,
#     and checked against the digest GitHub publishes for it.
# Neither host stands in for the other: an input missing from its host is an error.
# The list is tracked and must be readable: if it is missing, empty (no bytes) or
# unreadable, no input is read at all, rather than its tags being taken for new ones. A
# list with no entries (only its comments) says there are no historical inputs.
# Each asset read is recorded in _ci_outputs/input_sources.tsv when _ci_outputs exists.
DATA_REPO="${DATA_REPO:-${REPO:-}}"
HISTORICAL_INPUTS="${HISTORICAL_INPUTS:-.github/historical-inputs.tsv}"

# Succeeds only if the historical inputs list is a readable, non-empty file.
historical_list_readable() {
  if [[ ! -f "$HISTORICAL_INPUTS" || ! -r "$HISTORICAL_INPUTS" || ! -s "$HISTORICAL_INPUTS" ]]; then
    echo "The historical inputs list $HISTORICAL_INPUTS is missing, empty or unreadable: no input is read" >&2
    return 1
  fi
}

# The listed rows (asset, repository, sha256) for one historical tag; nothing if not
# listed. Fails if the list can't be read.
historical_rows() {  # <tag>
  historical_list_readable || return 1
  awk -F'\t' -v t="$1" '$0 !~ /^#/ && $1 == t {print $2 "\t" $3 "\t" $4}' "$HISTORICAL_INPUTS" \
    || { echo "Could not read $HISTORICAL_INPUTS: no input is read" >&2; return 1; }
}

# Check the historical inputs list: dated tags only (no alias), one row per tag and asset,
# a repository and a SHA-256 on each. Exits non-zero (with the bad lines) otherwise.
check_historical_inputs() {
  historical_list_readable || return 1
  local bad
  bad=$(awk -F'\t' '$0 !~ /^#/ && NF {
      if (NF < 4 || $1 !~ /^[A-Za-z0-9._-]+$/ || $1 ~ /latest/ || $2 !~ /^[A-Za-z0-9._-]+$/ ||
          $3 !~ /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/ || $4 !~ /^[0-9a-f]{64}$/ || seen[$1 "\t" $2]++)
        print NR ": " $0 }' "$HISTORICAL_INPUTS")
  [[ -z "$bad" ]] || { echo "Malformed $HISTORICAL_INPUTS (tag, asset, repository, sha256; dated tags only; no repeats):"; echo "$bad"; return 1; }
}

# Where a tag is read from: "historical <repository>" or "new <DATA_REPO>".
input_host() {  # <tag>
  local rows repos
  rows=$(historical_rows "$1") || return 1
  repos=$(printf '%s\n' "$rows" | awk -F'\t' 'NF >= 2 {print $2}' | sort -u)
  if [[ -n "$repos" ]]; then
    [[ $(wc -l <<< "$repos") -eq 1 ]] || { echo "Historical tag $1 is listed under more than one repository" >&2; return 1; }
    echo "historical $repos"
  elif [[ -n "${SHARED_INPUTS_REPO:-}" && "$1" =~ ^(data-raw|syphilis-manager)- ]]; then
    [[ "$SHARED_INPUTS_REPO" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || { echo "Odd SHARED_INPUTS_REPO: $SHARED_INPUTS_REPO" >&2; return 1; }
    echo "shared $SHARED_INPUTS_REPO"
  else
    [[ -n "$DATA_REPO" ]] || { echo "Neither DATA_REPO nor REPO is set" >&2; return 1; }
    echo "new $DATA_REPO"
  fi
}

# Check that an input release exists on its host before anything is built.
resolve_input() {  # <tag>
  local kind host
  read -r kind host < <(input_host "$1") || return 1
  if ! gh api "repos/$host/releases/tags/$1" --jq .tag_name > /dev/null 2>&1; then
    if [[ "$kind" == historical ]]; then
      echo "Historical input $1 was not found on $host, where .github/historical-inputs.tsv says it is"
    else
      echo "Input $1 was not found on $host. Inputs are read from there; a release published in another"
      echo "repository is read only if .github/historical-inputs.tsv lists it with its SHA-256."
    fi
    return 1
  fi
  echo "$1: $kind input on $host"
}

# Download release assets into <dir> and verify each, recording where it came from.
# Without asset names: every asset of the release (for a historical tag, every listed asset).
fetch_input() {  # <tag> <dir> [asset ...]
  local tag=$1 dir=$2; shift 2
  local kind host asset expected published actual
  local assets=()
  (( $# )) && assets=("$@")
  read -r kind host < <(input_host "$tag") || return 1
  local release
  release=$(gh api "repos/$host/releases/tags/$tag" 2>/dev/null) \
    || { resolve_input "$tag"; return 1; }
  if (( $# == 0 )); then
    local name
    while IFS= read -r name; do [[ -n "$name" ]] && assets+=("$name"); done < <(
      if [[ "$kind" == historical ]]; then historical_rows "$tag" | cut -f1
      else jq -r '.assets[].name' <<< "$release"; fi)
  fi
  (( ${#assets[@]} )) || { echo "No assets to read from $tag on $host"; return 1; }
  mkdir -p "$dir"
  for asset in "${assets[@]}"; do
    published=$(jq -r --arg a "$asset" '.assets[] | select(.name == $a) | .digest // ""' <<< "$release" | sed 's/^sha256://')
    if [[ "$kind" == historical ]]; then
      expected=$(historical_rows "$tag" | awk -F'\t' -v a="$asset" '$1 == a {print $3}')
      [[ -n "$expected" ]] || { echo "$asset of historical $tag is not listed in $HISTORICAL_INPUTS"; return 1; }
    else
      expected=$published
    fi
    jq -e --arg a "$asset" '[.assets[]?.name] | index($a) != null' <<< "$release" > /dev/null \
      || { echo "$asset is not published in $tag on $host"; return 1; }
    [[ "$expected" =~ ^[0-9a-f]{64}$ ]] || { echo "No digest for $asset in $tag on $host"; return 1; }
    gh release download "$tag" --repo "$host" --pattern "$asset" --dir "$dir" --clobber
    actual=$(sha256sum "$dir/$asset" | cut -d' ' -f1)
    if [[ "$actual" != "$expected" ]]; then
      echo "$asset from $host $tag has SHA-256 $actual, not the expected $expected"
      return 1
    fi
    echo "$expected  $dir/$asset: OK ($kind input, $host $tag)"
    if [[ -d _ci_outputs ]]; then
      [[ -s _ci_outputs/input_sources.tsv ]] || \
        printf 'tag\tasset\trepository\tkind\texpected_sha256\tactual_sha256\tpublished_sha256\n' > _ci_outputs/input_sources.tsv
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$tag" "$asset" "$host" "$kind" "$expected" "$actual" "${published:-none}" \
        >> _ci_outputs/input_sources.tsv
    fi
  done
}

# The names of a release's assets on its host, one per line. Fails, rather than printing
# nothing, if the release can't be looked up: a lookup error is never an absent asset.
release_asset_names() {  # <tag>
  local kind host json
  read -r kind host < <(input_host "$1") || return 1
  json=$(gh api "repos/$host/releases/tags/$1" 2>/dev/null) \
    || { echo "Could not look up $1 on $host (a lookup error, not an absent asset)" >&2; return 1; }
  jq -r '.assets | if type == "array" then .[].name else error("no asset list") end' <<< "$json" 2>/dev/null \
    || { echo "The release $1 on $host has no readable asset list" >&2; return 1; }
}

# Download every asset of a release whose name matches a shell pattern, verifying each (see
# fetch_input). For a historical release the pinned names (its rows in the list that match)
# and the published names (its assets on the host that match) must be the same, in both
# directions: a pinned file missing from the host, or a published one the list doesn't pin,
# stops the read. So a build that reads "all raw archives" reads exactly the pinned set.
fetch_matching() {  # <tag> <dir> <pattern>
  local tag=$1 dir=$2 pattern=$3
  local kind host name names listed
  read -r kind host < <(input_host "$tag") || return 1
  names=$(release_asset_names "$tag") || return 1
  local available=() pinned=() missing=() unpinned=()
  while IFS= read -r name; do
    # shellcheck disable=SC2053  # the pattern is meant to glob
    [[ -n "$name" && "$name" == $pattern ]] && available+=("$name")
  done <<< "$names"
  if [[ "$kind" == historical ]]; then
    listed=$(historical_rows "$tag" | cut -f1) || return 1
    while IFS= read -r name; do
      # shellcheck disable=SC2053
      [[ -n "$name" && "$name" == $pattern ]] && pinned+=("$name")
    done <<< "$listed"
    for name in ${pinned[@]+"${pinned[@]}"}; do
      grep -qxF -- "$name" <<< "$names" || missing+=("$name")
    done
    for name in ${available[@]+"${available[@]}"}; do
      grep -qxF -- "$name" <<< "$listed" || unpinned+=("$name")
    done
    if (( ${#missing[@]} || ${#unpinned[@]} )); then
      echo "$tag on $host does not publish exactly the assets $HISTORICAL_INPUTS pins for $pattern:"
      (( ${#missing[@]} )) && echo "  pinned but not published (${#missing[@]}): ${missing[*]}"
      (( ${#unpinned[@]} )) && echo "  published but not pinned (${#unpinned[@]}): ${unpinned[*]}"
      return 1
    fi
    (( ${#pinned[@]} )) || { echo "$HISTORICAL_INPUTS pins no asset of $tag matching $pattern"; return 1; }
    fetch_input "$tag" "$dir" "${pinned[@]}"
  else
    (( ${#available[@]} )) || { echo "$tag on $host publishes no asset matching $pattern"; return 1; }
    fetch_input "$tag" "$dir" "${available[@]}"
  fi
}

# Download one release asset and verify it (see fetch_input for where it comes from).
download_verified() {  # <tag> <asset> <dir>
  fetch_input "$1" "$3" "$2"
}

# The asset that holds this build's kind of manager in a release: MANAGER_FILE, except that a
# census release from before there were two files holds the full census as census.manager.rdata.
manager_asset() {  # <tag>
  if [[ -n "${PAIRED_STEM:-}" ]]; then census_asset "$1"; else echo "$MANAGER_FILE"; fi
}

# Download the manager in a release, verified, as <dir>/$MANAGER_FILE.
fetch_manager() {  # <tag> <dir>
  local asset
  asset=$(manager_asset "$1")
  fetch_input "$1" "$2" "$asset" || return 1
  [[ "$asset" == "$MANAGER_FILE" ]] || mv "$2/$asset" "$2/$MANAGER_FILE"
}

# A census build compares full censuses. Since there are two files, census-manager-v* and
# census-manager-latest are the smaller one, so only the older, listed releases will do.
require_full_census_input() {  # <tag>
  [[ -n "${PAIRED_STEM:-}" && "$1" == "$PAIRED_STEM"-* ]] || return 0
  local kind host
  read -r kind host < <(input_host "$1") || return 1
  [[ "$kind" == historical ]] || {
    echo "$1 is the smaller census. Compare with a full one: full-census-manager-latest or full-census-manager-vYYYY.MM.DD."
    return 1; }
}

# The census release a build reads (the HIV build; its config.sh names the declaration file
# in CENSUS_DECLARATION). A dated census release is census-manager-vYYYY.MM.DD (its asset
# census.manager.rdata, the full manager in releases made before the switch to the smaller
# census) or full-census-manager-vYYYY.MM.DD (full.census.manager.rdata), optionally with a
# same-day suffix (.2). Where a tag is read from is decided as for every input (input_host).
DATED_CENSUS_TAG='^(full-)?census-manager-v[0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)?$'
dated_census_tag() {  # <tag>: succeeds only for a dated census release
  [[ "$1" =~ $DATED_CENSUS_TAG ]]
}
# The promoted full census. It moves when a census is promoted, so a build records the dated
# release it stood for (exact_census_release). census-manager-latest is the smaller census
# and is never read by a step that needs the full one.
FULL_CENSUS_ALIAS=full-census-manager-latest

# The asset a census release is read as.
census_asset() {  # <dated census tag or full-census-manager-latest>
  if [[ "$1" == full-* ]]; then echo full.census.manager.rdata; else echo census.manager.rdata; fi
}

# The one census release a declaration file names: a dated one, or the promoted full census
# (lines starting with '#' and blank lines ignored). Fails otherwise.
declared_full_census_release() {  # <file>
  [[ -f "$1" ]] || { echo "The declared full census release is missing: $1" >&2; return 1; }
  local tags
  tags=$(grep -v '^[[:space:]]*#' "$1" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e '/^$/d')
  [[ "$tags" == "$FULL_CENSUS_ALIAS" ]] || dated_census_tag "$tags" || {
    echo "$1 must name exactly one full census release ($FULL_CENSUS_ALIAS, full-census-manager-vYYYY.MM.DD or census-manager-vYYYY.MM.DD), not: $(echo $tags)" >&2
    return 1; }
  echo "$tags"
}

# The census release a build reads, from its census input and the declaration file. Blank
# input: the declared release (CENSUS_RELEASE_SOURCE=declared). Otherwise the input itself,
# which must be a dated census release or full-census-manager-latest
# (CENSUS_RELEASE_SOURCE=input): census-manager-latest, the smaller census, and anything else
# are refused. Makes no release lookups. Sets CENSUS_RELEASE and CENSUS_RELEASE_SOURCE; returns 1 with guidance
# on stderr otherwise.
select_census_release() {  # <census input, may be empty> <declaration file>
  local guidance="Leave the census input blank to use the release in $2, or give $FULL_CENSUS_ALIAS or a dated tag (full-census-manager-vYYYY.MM.DD or census-manager-vYYYY.MM.DD)."
  if [[ -z "$1" ]]; then
    CENSUS_RELEASE=$(declared_full_census_release "$2") || return 1
    CENSUS_RELEASE_SOURCE=declared
  elif [[ "$1" == census-manager-latest ]]; then
    echo "The census input '$1' is the smaller census, which lacks tables this build reads. $guidance" >&2
    return 1
  elif [[ "$1" != "$FULL_CENSUS_ALIAS" ]] && ! dated_census_tag "$1"; then
    echo "The census input '$1' is not a full census release. $guidance" >&2
    return 1
  else
    CENSUS_RELEASE=$1
    CENSUS_RELEASE_SOURCE=input
  fi
}

# The dated release a *-latest alias names on its "**<label>:**" line ("Promoted from"
# for managers, "Snapshot" for sections, "Points to" for raw data and dependencies).
# Any other tag is its own dated release. Prints nothing if the line is missing. Aliases
# are read only from DATA_REPO (a historical tag is never an alias).
dated_release() {  # <tag> <label>
  if [[ "$1" != *latest* ]]; then echo "$1"; return; fi
  local kind host
  read -r kind host < <(input_host "$1") || return 1
  gh release view "$1" --repo "$host" --json body -q .body \
    | sed -E -n "s/^\*\*$2:\*\* \`([^\`]*)\`.*/\1/p" | head -1
}

# The dated release a census choice stands for: itself, or the release full-census-manager-latest
# was promoted from. Fails if that can't be told; no other census is used instead.
exact_census_release() {  # <dated census tag or full-census-manager-latest>
  local exact=$1
  if [[ "$1" == "$FULL_CENSUS_ALIAS" ]]; then
    resolve_input "$1" > /dev/null || { echo "$1 was not found on $DATA_REPO, so there is no promoted full census to read" >&2; return 1; }
    exact=$(dated_release "$1" "Promoted from") || exact=""
    [[ "$exact" == full-* ]] && dated_census_tag "$exact" || {
      echo "$1 on $DATA_REPO does not name the dated full census it was promoted from ('$exact')" >&2; return 1; }
  fi
  echo "$exact"
}

# Append to the build's record of its inputs (key=value lines, then file digests).
record_input() {  # <key> <value>
  echo "$1=$2" >> _ci_outputs/input_identity.txt
}
record_digests() {  # <file> ...
  sha256sum "$@" >> _ci_outputs/input_identity.txt
}

# Add a row to the release notes' Build Info table.
build_info_row() {  # <input> <release> <exact version>
  echo "| **$1** | $2 | $3 |" >> _ci_outputs/build_info_rows.md
}
