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
#   - Every other input, including every *-latest alias, is read from DATA_REPO only, and
#     checked against the digest GitHub publishes for it.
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

# Download every asset of a release whose name matches a shell pattern, verifying each (see
# fetch_input). For a historical tag, every matching asset its original release publishes
# must be listed, so a build that reads "all raw archives" can't read only the ones a
# narrower list happens to name.
fetch_matching() {  # <tag> <dir> <pattern>
  local tag=$1 dir=$2 pattern=$3
  local kind host release name listed
  read -r kind host < <(input_host "$tag") || return 1
  release=$(gh api "repos/$host/releases/tags/$tag" 2>/dev/null) || { resolve_input "$tag"; return 1; }
  local matching=() missing=()
  while IFS= read -r name; do
    # shellcheck disable=SC2053  # the pattern is meant to glob
    [[ -n "$name" && "$name" == $pattern ]] && matching+=("$name")
  done < <(jq -r '.assets[].name' <<< "$release")
  (( ${#matching[@]} )) || { echo "$tag on $host publishes no asset matching $pattern"; return 1; }
  if [[ "$kind" == historical ]]; then
    listed=$(historical_rows "$tag" | cut -f1) || return 1
    for name in "${matching[@]}"; do
      grep -qxF -- "$name" <<< "$listed" || missing+=("$name")
    done
    if (( ${#missing[@]} )); then
      echo "$tag publishes ${#matching[@]} assets matching $pattern on $host; $HISTORICAL_INPUTS does not list ${#missing[@]} of them: ${missing[*]}"
      return 1
    fi
  fi
  fetch_input "$tag" "$dir" "${matching[@]}"
}

# Download one release asset and verify it (see fetch_input for where it comes from).
download_verified() {  # <tag> <asset> <dir>
  fetch_input "$1" "$3" "$2"
}

# The dated release a *-latest alias names on its "**<label>:**" line ("Promoted from"
# for managers, "Snapshot" for sections, "Points to" for raw data and dependencies).
# Any other tag is its own dated release. Prints nothing if the line is missing. Aliases
# are read only from DATA_REPO (a historical tag is never an alias).
dated_release() {  # <tag> <label>
  if [[ "$1" != *latest* ]]; then echo "$1"; return; fi
  gh release view "$1" --repo "$DATA_REPO" --json body -q .body \
    | sed -E -n "s/^\*\*$2:\*\* \`([^\`]*)\`.*/\1/p" | head -1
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
