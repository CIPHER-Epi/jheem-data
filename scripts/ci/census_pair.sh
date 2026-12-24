#!/usr/bin/env bash
# The two census releases of one build: publishing the smaller one, checking that two
# releases are one pair, and recording the private SHIELD check's result on them.
#
# A build (manager-build.yml) publishes, with one date and suffix:
#   full-census-manager-v<version>   full.census.manager.rdata, the build's notes and records
#   census-manager-v<version>        census.manager.rdata (the smaller file made from it),
#                                    census.manager.lineage.json, release.json, SHA256SUMS.txt
# and, once the check has run (census-shield-check.yml), on the second: shield_check.json,
# the last conclusive answer (pass or fail) for these two files, which is what Promote reads;
# and shield_check_retry.json, the last check that gave no answer. A check with no answer
# never replaces a conclusive one: only a new pass or fail does.
#
# Usage (GH_TOKEN and REPO set):
#   census_pair.sh publish-smaller <version> <outputs dir> <run url>
#   census_pair.sh verify <tag> <dir>       downloads both releases to <dir>/full and
#                                           <dir>/smaller, checks them, writes <dir>/pair.json
#   census_pair.sh record <pair.json> <answer.json> <run url>
# <tag> is either release's tag. Every command stops on anything missing or unexpected.
set -euo pipefail
FULL_STEM=full-census-manager SMALLER_STEM=census-manager
FULL_FILE=full.census.manager.rdata SMALLER_FILE=census.manager.rdata
LINEAGE=census.manager.lineage.json
sha() { sha256sum "$1" | cut -d' ' -f1; }
stop() { echo "ERROR: $*"; exit 1; }

# The version both tags share: census-manager-v2027.01.05.2 -> 2027.01.05.2
version_of() {  # <tag>
  [[ "$1" =~ ^(full-)?census-manager-v([0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)?)$ ]] \
    || stop "'$1' is not a dated census release (census-manager-vYYYY.MM.DD)" >&2
  echo "${BASH_REMATCH[2]}"
}

# Download every asset of a release and check it against the digest GitHub publishes and
# against the release's own SHA256SUMS.txt.
fetch_release() {  # <tag> <dir>
  local listing
  listing=$(gh api "repos/$REPO/releases/tags/$1" 2>/dev/null) || stop "release $1 was not found on $REPO"
  mkdir -p "$2"
  gh release download "$1" --repo "$REPO" --dir "$2" --clobber
  jq -r '.assets[] | "\(.digest // "" | sub("^sha256:"; ""))  \(.name)"' <<< "$listing" > "$2/../published.txt"
  if [[ ! -s "$2/../published.txt" ]] || grep -qvE '^[0-9a-f]{64}  [A-Za-z0-9._-]+$' "$2/../published.txt"; then
    stop "$1 has an asset without a published SHA-256 digest"
  fi
  (cd "$2" && sha256sum -c --quiet ../published.txt) || stop "an asset of $1 does not match its published digest"
  [[ -f "$2/SHA256SUMS.txt" ]] || stop "$1 has no SHA256SUMS.txt"
  (cd "$2" && sha256sum -c --quiet SHA256SUMS.txt) || stop "an asset of $1 does not match its SHA256SUMS.txt"
}

publish_smaller() {  # <version> <outputs dir> <run url>
  local tag="$SMALLER_STEM-v$1" full_tag="$FULL_STEM-v$1" out=$2 dir full_sha smaller_sha
  full_sha=$(sha "$out/$FULL_FILE"); smaller_sha=$(sha "$out/$SMALLER_FILE")
  jq -e --arg f "$full_sha" --arg s "$smaller_sha" '.full.sha256 == $f and .smaller.sha256 == $s' "$out/$LINEAGE" > /dev/null \
    || stop "the lineage record does not link this build's two files"
  dir=$(mktemp -d)
  cp "$out/$SMALLER_FILE" "$out/$LINEAGE" "$dir/"
  jq -n --arg tag "$tag" --arg asset "$SMALLER_FILE" --arg sha "$smaller_sha" --arg run "$3" \
     --arg ftag "$full_tag" --arg fasset "$FULL_FILE" --arg fsha "$full_sha" '
    {schema_version: 1, tag: $tag, asset: $asset, sha256: $sha, run_url: $run,
     made_from: {tag: $ftag, asset: $fasset, sha256: $fsha}}' > "$dir/release.json"
  (cd "$dir" && sha256sum "$SMALLER_FILE" "$LINEAGE" release.json > SHA256SUMS.txt)
  {
    echo "The Census Manager: the population, births and deaths data the models use."
    echo
    echo "**SHIELD check:** pending"
    echo
    echo "Made from [\`$full_tag\`]($GITHUB_SERVER_URL/$REPO/releases/tag/$full_tag) in the same build: that release has everything"
    echo "the merge made, and its notes show what changed from the previous census."
    echo
    jq -r '"| | Full | This file |\n|---|---:|---:|\n| Tables | \(.full.arrays) | \(.smaller.arrays) |\n| Size (MB) | \(.full.bytes / 1e6 | round) | \(.smaller.bytes / 1e6 | round) |"' "$out/$LINEAGE"
    echo
    echo "SHA-256: \`$smaller_sha\`. Build: [run]($3)."
    echo
    echo "> To promote both files, run the **Promote Census Manager** workflow with tag \`$tag\`, once the SHIELD check above has passed."
  } > "$dir/notes.md"
  gh release create "$tag" --repo "$REPO" --target "$GITHUB_SHA" --title "Census Manager $tag" \
    --notes-file "$dir/notes.md" --latest=false --prerelease \
    "$dir/$SMALLER_FILE" "$dir/$LINEAGE" "$dir/release.json" "$dir/SHA256SUMS.txt"
  rm -rf "$dir"
  echo "Published release: $tag"
}

verify() {  # <tag> <dir>
  local version full_tag smaller_tag f="$2/full" s="$2/smaller" full_sha smaller_sha
  version=$(version_of "$1")
  full_tag="$FULL_STEM-v$version" smaller_tag="$SMALLER_STEM-v$version"
  fetch_release "$full_tag" "$f"; fetch_release "$smaller_tag" "$s"
  for file in "$f/$FULL_FILE" "$f/release.json" "$f/build_status.json" "$s/$SMALLER_FILE" "$s/$LINEAGE" "$s/release.json"; do
    [[ -f "$file" ]] || stop "$(basename "$file") is missing from $([[ "$file" == "$f"/* ]] && echo "$full_tag" || echo "$smaller_tag")"
  done
  full_sha=$(sha "$f/$FULL_FILE"); smaller_sha=$(sha "$s/$SMALLER_FILE")
  jq -e --arg f "$full_sha" --arg s "$smaller_sha" '.full.sha256 == $f and .smaller.sha256 == $s' "$s/$LINEAGE" > /dev/null \
    || stop "$smaller_tag was not made from the full file in $full_tag (the lineage record names other files)"
  jq -e --arg t "$full_tag" --arg h "$full_sha" '.tag == $t and .sha256 == $h' "$f/release.json" > /dev/null \
    || stop "release.json in $full_tag describes another release"
  jq -e --arg t "$smaller_tag" --arg h "$smaller_sha" --arg ft "$full_tag" --arg fh "$full_sha" \
     '.tag == $t and .sha256 == $h and .made_from.tag == $ft and .made_from.sha256 == $fh' "$s/release.json" > /dev/null \
    || stop "release.json in $smaller_tag describes another release"
  [[ "$(jq -r .run_url "$f/release.json")" == "$(jq -r .run_url "$s/release.json")" ]] \
    || stop "$full_tag and $smaller_tag come from different builds"
  jq -n --arg ft "$full_tag" --arg fh "$full_sha" --arg st "$smaller_tag" --arg sh "$smaller_sha" \
     '{full: {tag: $ft, sha256: $fh}, smaller: {tag: $st, sha256: $sh}}' > "$2/pair.json"
  echo "$full_tag and $smaller_tag are one build's pair; every asset matches its digest"
}

# Put a record on a release, trying four times. (--clobber deletes the old copy before it
# uploads the new one, so a failed try can leave either the old record or none.)
save() {  # <tag> <file>
  local wait
  for wait in 10 30 60 ""; do
    gh release upload "$1" "$2" --repo "$REPO" --clobber && return
    [[ -z "$wait" ]] || { echo "Saving $(basename "$2") on $1 failed; trying again in $wait seconds"; sleep "${RETRY_WAIT:-$wait}"; }
  done
  return 1
}

# Replace the SHIELD line in a release's notes, for people. (The record is what Promote reads.)
note() {  # <tag> <line> <work dir>
  gh release view "$1" --repo "$REPO" --json body --jq .body > "$3/body.md" && [[ -s "$3/body.md" ]] \
    && tr -d '\r' < "$3/body.md" \
      | LINE="$2" awk '/^\*\*SHIELD check:\*\*/ && !done {print ENVIRON["LINE"]; done = 1; next} {print}' > "$3/notes.md" \
    && gh release edit "$1" --repo "$REPO" --notes-file "$3/notes.md"
}

# A fail that could not be saved: take away an earlier pass, which Promote would still accept, and
# say so in the notes. Neither goes through the address uploads use, so they may work when an
# upload doesn't. An earlier fail stays: Promote refuses it already.
withdraw() {  # <tag> <work dir> <run url>
  mkdir -p "$2/old"
  gh release download "$1" --repo "$REPO" --pattern shield_check.json --dir "$2/old" --clobber 2> /dev/null || true
  if [[ "$(jq -r .result "$2/old/shield_check.json" 2> /dev/null)" != fail ]]; then
    gh release delete-asset "$1" shield_check.json --repo "$REPO" --yes \
      && echo "Removed the earlier answer from $1" || echo "No earlier answer was removed from $1"
  fi
  note "$1" "$UNSAVED, $(date -u +%Y-%m-%d), [run]($3), but that could not be saved as this release's record. Do not promote it, even with a written reason, until the check has been run again and passed" "$2" \
    && echo "The notes of $1 now say it failed" || echo "The notes of $1 could not be changed"
}
UNSAVED="**SHIELD check:** FAILED"

record() {  # <pair.json> <answer.json> <run url>
  local tag dir result detail line prev="" prev_line="" unsaved today
  result=$(jq -r .result "$2"); detail=$(jq -r '.detail // ""' "$2"); tag=$(jq -r .smaller.tag "$1")
  [[ "$result" =~ ^(pass|fail|inconclusive)$ ]] || stop "unexpected result '$result'"
  dir=$(mktemp -d); today=$(date -u +%Y-%m-%d)
  jq -n --slurpfile pair "$1" --slurpfile answer "$2" --arg run "$3" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '
    {schema_version: 1, result: $answer[0].result, detail: ($answer[0].detail // ""),
     full: $pair[0].full, smaller: $pair[0].smaller,
     private_run: ($answer[0].private_run // ""), run_url: $run, checked_at: $at}' > "$dir/answer.json"
  # A check with no answer: the conclusive answer already recorded for exactly these two files,
  # if any. (A pass or fail replaces whatever is there, so nothing is read first.)
  if [[ "$result" == inconclusive ]] && gh api "repos/$REPO/releases/tags/$tag" --jq '.assets[].name' | grep -qx shield_check.json; then
    mkdir -p "$dir/prev"
    gh release download "$tag" --repo "$REPO" --pattern shield_check.json --dir "$dir/prev" --clobber
    prev=$(jq -r --slurpfile pair "$1" '
      if (.full == $pair[0].full and .smaller == $pair[0].smaller and (.result == "pass" or .result == "fail"))
      then .result else "" end' "$dir/prev/shield_check.json" 2> /dev/null) || prev=""
    [[ -n "$prev" ]] && prev_line="**SHIELD check:** $prev, $(jq -r '.checked_at[0:10]' "$dir/prev/shield_check.json"), [run]($(jq -r .run_url "$dir/prev/shield_check.json"))"
  fi
  # The records are what Promote reads; the line in the notes is for people.
  if [[ "$result" == inconclusive ]]; then
    cp "$dir/answer.json" "$dir/shield_check_retry.json"
    save "$tag" "$dir/shield_check_retry.json" || stop "this check gave no answer, and that could not be saved on $tag"
    if [[ -n "$prev" ]]; then
      line="$prev_line; a check on $today gave no answer${detail:+ ($detail)}, so the $prev stands"
    else
      line="**SHIELD check:** no answer${detail:+ ($detail)}, $today, [run]($3)"
    fi
    # A fail that is only in the notes (see withdraw) came after whatever is recorded: keep it.
    unsaved=$(gh release view "$tag" --repo "$REPO" --json body --jq .body | tr -d '\r' | grep -m1 -F "$UNSAVED" || true)
    if [[ -n "$unsaved" ]]; then
      line="${unsaved%%; a check on *}; a check on $today gave no answer${detail:+ ($detail)}" prev=""
    fi
  else
    cp "$dir/answer.json" "$dir/shield_check.json"
    if ! save "$tag" "$dir/shield_check.json"; then
      [[ "$result" == fail ]] || stop "the $result could not be saved on $tag. Run the Census SHIELD Check workflow again with this tag."
      # Promote reads the record, so it can't know about this fail: say so where people look, and
      # try to take away an earlier pass.
      line="The SHIELD check of $tag FAILED, and that could not be saved on the release. Do not promote $tag: an earlier pass shown there must not be used, and neither must a written reason. Run the Census SHIELD Check workflow again with this tag."
      echo "::error::$line"
      echo "**$line**" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
      withdraw "$tag" "$dir" "$3"
      exit 1
    fi
    line="**SHIELD check:** $result${detail:+ ($detail)}, $today, [run]($3)"
  fi
  note "$tag" "$line" "$dir"
  rm -rf "$dir"
  if [[ "$result" == inconclusive && -n "$prev" ]]; then
    echo "Recorded on $tag: no answer this time; the earlier $prev stands"
  else
    echo "Recorded on $tag: $result"
  fi
}

command=${1:-}; shift || true
case "$command" in
  publish-smaller) [[ $# -eq 3 ]] || exit 64; publish_smaller "$@" ;;
  verify)          [[ $# -eq 2 ]] || exit 64; verify "$@" ;;
  record)          [[ $# -eq 3 ]] || exit 64; record "$@" ;;
  *) echo "Usage: census_pair.sh publish-smaller|verify|record ..." >&2; exit 64 ;;
esac
