#!/usr/bin/env bash
# Promote one build's two census files: full-census-manager-latest, then census-manager-latest.
# Run by the Promote Census Manager workflow after its publication hold step.
# Environment:
#   REPO, GH_TOKEN
#   REQUESTED_TAG     either dated tag of the pair; blank: the newest census-manager-v*. Needed
#                     with either of the next two, which are about the build someone read
#   REVIEWED_CHANGES  true: the build's structural removals have been reviewed
#   NO_CHECK_REASON   why to promote without a SHIELD result (only when there is none)
# Refuses, before changing anything, unless:
#   - both releases exist, match their digests and are one build's pair (census_pair.sh);
#   - the build's structural removals, if any, have been reviewed;
#   - shield_check.json on the smaller file's release says "pass" for exactly these two
#     files. It holds the last conclusive answer: a later check with no answer is kept
#     separately (shield_check_retry.json) and never replaces it. With no conclusive answer
#     (or an "inconclusive" record from before that change), a written reason is accepted
#     instead and kept in both aliases' notes. A "fail", a record for other files or one
#     that can't be read is never overridden: run the check again, or build again.
#   - it runs from main (GITHUB_REF), and main's publication hold, read again just before
#     the first write, still clears census-promotion. A run from an older commit, or a rerun,
#     can't promote after main has put the hold back.
# The full file goes first, so an interrupted promotion never leaves a new smaller census
# with an older full one. If making an alias fails, that is tried three more times; after that,
# running it again finishes the job.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
stop() { echo "ERROR: $*"; echo "Nothing was changed."; exit 1; }
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
[[ "${GITHUB_REF:-}" == refs/heads/main ]] \
  || stop "Promote runs from main only; this run is from ${GITHUB_REF:-an unknown ref}. Start it again with main selected."

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
tag="${REQUESTED_TAG//[[:space:]]/}"
if [[ -z "$tag" ]]; then
  [[ "${REVIEWED_CHANGES:-}" != true && -z "${NO_CHECK_REASON//[[:space:]]/}" ]] \
    || stop "ticking the review box or giving a reason needs the tag of the build you reviewed: blank means the newest build, which may be another one."
  # The newest by the date in its tag (not when it was published). The whole list first: part of
  # one could make an older build look like the newest.
  gh api --paginate "repos/$REPO/releases" --jq '.[] | select(.draft | not) | .tag_name' > "$work/tags.txt" \
    || stop "the list of releases could not be read to the end, so the newest build isn't known. Try again, or give a tag."
  tag=$(grep -E '^census-manager-v[0-9]{4}\.[0-9]{2}\.[0-9]{2}(\.[0-9]+)?$' "$work/tags.txt" | sort -V | tail -n 1 || true)
  echo "No tag given; the newest build is ${tag:-missing}"
  [[ -n "$tag" ]] || stop "there is no census-manager-v* release to promote"
fi

bash "$here/census_pair.sh" verify "$tag" "$work/pair" || stop "these releases can't be promoted"
pair="$work/pair/pair.json"
full_tag=$(jq -r .full.tag "$pair") smaller_tag=$(jq -r .smaller.tag "$pair")

needs_review=$(jq -r '.needs_review' "$work/pair/full/build_status.json")
case "$needs_review" in
  false) ;;
  true) [[ "${REVIEWED_CHANGES:-}" == true ]] \
          || stop "$full_tag removes structure the previous census has. Review its release notes, then run this again with that tag and the review box ticked." ;;
  *) stop "build_status.json in $full_tag doesn't say whether it needs review" ;;
esac

# One line, plain text: it goes into release notes that loaders and builds also read.
reason=$(printf '%s' "${NO_CHECK_REASON:-}" | tr '\r\n\t' '   ' | tr -d '`*<>[]|' | sed -E 's/ +/ /g; s/^ //; s/ $//' | cut -c1-400)
record="$work/pair/smaller/shield_check.json"
if [[ -f "$record" ]]; then
  result=$(jq -r --slurpfile pair "$pair" '
    if (.full.tag == $pair[0].full.tag and .full.sha256 == $pair[0].full.sha256 and
        .smaller.tag == $pair[0].smaller.tag and .smaller.sha256 == $pair[0].smaller.sha256)
    then .result else "other files" end' "$record" 2> /dev/null) || result="unreadable"
else
  result="none"
fi
case "$result" in
  pass)
    check="passed ([run]($(jq -r '.run_url' "$record")))" ;;
  none|inconclusive)
    if [[ "$result" == inconclusive || -f "$work/pair/smaller/shield_check_retry.json" ]]; then
      said="the SHIELD check of $smaller_tag gave no answer"
    else
      said="there is no SHIELD check result for $smaller_tag"
    fi
    [[ -n "$reason" ]] || stop "$said. Run the Census SHIELD Check workflow with this tag. If it can't be run, promote with this tag and a written reason."
    got=${result/none/no result}; [[ -f "$work/pair/smaller/shield_check_retry.json" ]] && got="no answer"
    check="not passed ($got). Promoted without it: $reason" ;;
  fail)
    stop "SHIELD's results differ with $smaller_tag: the check failed. A reason doesn't override that. Build again, or run the check again if it was at fault." ;;
  "other files")
    stop "the SHIELD check recorded on $smaller_tag was for different files. Run the Census SHIELD Check workflow again with this tag." ;;
  *)
    stop "the SHIELD check record on $smaller_tag can't be read. Run the Census SHIELD Check workflow again with this tag." ;;
esac
echo "SHIELD check: $check"

# The hold as it is on main now, not the copy this run checked out.
gh api -H "Accept: application/vnd.github.raw+json" "repos/$REPO/contents/.github/publication-hold?ref=main" \
  > "$work/main-hold" 2> /dev/null || stop "main's publication hold (.github/publication-hold) can't be read"
PUBLICATION_HOLD_FILE="$work/main-hold" bash "$here/publication_cleared.sh" census-promotion 2> /dev/null \
  || stop "census-promotion is held on main (.github/publication-hold)"

set -E
trap 'echo "ERROR: the promotion stopped part way. Run it again with tag $smaller_tag to finish it."' ERR
move_alias() {  # <dated tag> <alias> <directory> <file> <title>
  local url="https://github.com/$REPO/releases/download/$2/$4" notes wait made=no
  notes=$(gh release view "$1" --repo "$REPO" --json body --jq .body)
  # Builds and loaders read the "Promoted from" line as the version.
  {
    echo "## Latest $5"
    echo
    echo "**Promoted from:** \`$1\`"
    echo "**Promoted at:** $(date -u +%Y-%m-%d\ %H:%M\ UTC)"
    echo "**SHA-256:** \`$(sha256sum "$3/$4" | cut -d' ' -f1)\`"
    echo "**SHIELD check at promotion:** $check"
    echo
    echo "**Stable download URL:**"
    echo '```'
    echo "$url"
    echo '```'
    echo
    echo "---"
    echo
    echo "$notes"
  } > "$work/notes.md"
  for wait in 10 30 60 ""; do
    gh release delete "$2" --repo "$REPO" --cleanup-tag --yes 2> /dev/null || true
    if gh release create "$2" --repo "$REPO" --title "$5 (Latest)" --notes-file "$work/notes.md" --latest=false "$3"/*; then
      made=yes; break
    fi
    [[ -z "$wait" ]] || { echo "Making $2 failed; trying again in $wait seconds"; sleep "${RETRY_WAIT:-$wait}"; }
  done
  [[ $made == yes ]] || { echo "$2 could not be made, so there is none now"; return 1; }
  echo "Promoted $1 to $2"
  echo "Promoted \`$1\` to \`$2\`." >> "$summary"
}
move_alias "$full_tag" full-census-manager-latest "$work/pair/full" full.census.manager.rdata "Full Census Manager"
move_alias "$smaller_tag" census-manager-latest "$work/pair/smaller" census.manager.rdata "Census Manager"
echo "SHIELD check: $check" >> "$summary"
