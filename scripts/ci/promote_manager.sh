#!/usr/bin/env bash
# Promote an HIV surveillance or syphilis manager build: point <manager>-latest at it.
# Run by the Promote HIV Surveillance Manager and Promote Syphilis Manager workflows after
# their publication hold step. (The census is two files with a SHIELD check: promote_census.sh.)
# Usage: promote_manager.sh hiv|syphilis
# Environment:
#   REPO, GH_TOKEN
#   REQUESTED_TAG      the dated release to promote; blank: the newest build. Needed with
#                      REVIEWED_REMOVALS, which is about the build someone read
#   REVIEWED_REMOVALS  true: the build's structural removals have been reviewed (HIV)
# Refuses, before changing anything, unless:
#   - it runs from main (GITHUB_REF), and main's publication hold, read again just before the
#     first write, still clears this manager's promotion. A run from an older commit, or a
#     rerun, can't promote after main has put the hold back;
#   - the release exists and holds the manager, and every file matches the SHA-256 GitHub
#     publishes for it and the release's own SHA256SUMS.txt (every HIV release has one);
#   - an HIV build says whether it needs review, and if it does, it has been reviewed.
# The alias is deleted and made again. If making it fails, that is tried three more times; if it
# still fails there is no default until this has been run again.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
stop() { echo "ERROR: $*"; echo "Nothing was changed."; exit 1; }
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
case "${1:-}" in
  hiv)      name="HIV Surveillance Manager" stem=hiv-surveillance-manager file=surveillance.manager.rdata
            # A recorded baseline snapshot can be promoted too, but only by name.
            allowed='^hiv-surveillance-(manager-v|baseline-)[0-9][0-9.]*$' ;;
  syphilis) name="Syphilis Manager" stem=syphilis-manager file=syphilis.manager.rdata
            allowed='^syphilis-manager-v[0-9][0-9.]*$' ;;
  *) echo "Usage: promote_manager.sh hiv|syphilis" >&2; exit 64 ;;
esac
kind="$1-promotion" latest="$stem-latest"
[[ "${GITHUB_REF:-}" == refs/heads/main ]] \
  || stop "Promote runs from main only; this run is from ${GITHUB_REF:-an unknown ref}. Start it again with main selected."

work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
tag="${REQUESTED_TAG:-}"; tag="${tag//[[:space:]]/}"
if [[ -z "$tag" ]]; then
  [[ "${REVIEWED_REMOVALS:-}" != true ]] \
    || stop "ticking the review box needs the tag of the build you reviewed: blank means the newest build, which may be another one."
  # The newest by the date in its tag (not when it was published). The whole list first: part of
  # one could make an older build look like the newest.
  gh api --paginate "repos/$REPO/releases" --jq '.[] | select(.draft | not) | .tag_name' > "$work/tags.txt" \
    || stop "the list of releases could not be read to the end, so the newest build isn't known. Try again, or give a tag."
  tag=$(grep -E "^$stem-v[0-9][0-9.]*\$" "$work/tags.txt" | sort -V | tail -n 1 || true)
  echo "No tag given; the newest build is ${tag:-missing}"
  [[ -n "$tag" ]] || stop "there is no $stem-v* release to promote"
fi
[[ "$tag" =~ $allowed ]] || stop "'$tag' is not a dated $name release ($stem-vYYYY.MM.DD)"

gh api "repos/$REPO/releases/tags/$tag" > "$work/release.json" 2> /dev/null || stop "release $tag was not found on $REPO"
mkdir "$work/assets"
gh release download "$tag" --repo "$REPO" --dir "$work/assets" --clobber || stop "the files of $tag could not be downloaded"
jq -r '.assets[] | "\(.digest // "" | sub("^sha256:"; ""))  \(.name)"' "$work/release.json" > "$work/published.txt"
if [[ ! -s "$work/published.txt" ]] || grep -qvE '^[0-9a-f]{64}  [A-Za-z0-9._-]+$' "$work/published.txt"; then
  stop "$tag has a file without a published SHA-256 digest"
fi
(cd "$work/assets" && sha256sum -c --quiet ../published.txt) || stop "a file of $tag does not match its published digest"
[[ -f "$work/assets/$file" ]] || stop "$tag does not hold $file"
sums="$work/assets/SHA256SUMS.txt"
if [[ "$1" == hiv || -f "$sums" ]]; then
  listed=$(grep -cE "^[0-9a-f]{64}  ${file//./\\.}\$" "$sums" 2> /dev/null || true)
  [[ "$listed" == 1 ]] || stop "$tag has no SHA256SUMS.txt that lists $file exactly once"
  # --strict: a line that isn't a checksum is an error, not a warning.
  (cd "$work/assets" && sha256sum -c --strict --quiet SHA256SUMS.txt) || stop "a file of $tag does not match its SHA256SUMS.txt"
fi

if [[ "$1" == hiv && "$tag" == "$stem"-v* ]]; then
  needs_review=$(jq -r '.needs_review' "$work/assets/build_status.json" 2> /dev/null) || needs_review=unknown
  case "$needs_review" in
    false) ;;
    true) [[ "${REVIEWED_REMOVALS:-}" == true ]] \
            || stop "$tag removes structure the promoted manager has. Review its release notes, then run this again with that tag and the review box ticked." ;;
    *) stop "$tag doesn't say whether it needs review (build_status.json)" ;;
  esac
fi

# The hold as it is on main now, not the copy this run checked out.
gh api -H "Accept: application/vnd.github.raw+json" "repos/$REPO/contents/.github/publication-hold?ref=main" \
  > "$work/main-hold" 2> /dev/null || stop "main's publication hold (.github/publication-hold) can't be read"
PUBLICATION_HOLD_FILE="$work/main-hold" bash "$here/publication_cleared.sh" "$kind" 2> /dev/null \
  || stop "$kind is held on main (.github/publication-hold)"

# Builds and loaders read the "Promoted from" line as the version.
{
  echo "## Latest $name"
  echo
  echo "**Promoted from:** \`$tag\`"
  echo "**Promoted at:** $(date -u +%Y-%m-%d\ %H:%M\ UTC)"
  echo "**SHA-256:** \`$(sha256sum "$work/assets/$file" | cut -d' ' -f1)\`"
  echo
  echo "**Stable download URL:**"
  echo '```'
  echo "https://github.com/$REPO/releases/download/$latest/$file"
  echo '```'
  echo
  echo "---"
  echo
  jq -r '.body // ""' "$work/release.json"
} > "$work/notes.md"
made=no
for wait in 10 30 60 ""; do
  gh release delete "$latest" --repo "$REPO" --cleanup-tag --yes 2> /dev/null || true
  # Not the repository's "Latest" release: that badge would point at one manager.
  if gh release create "$latest" --repo "$REPO" --title "$name (Latest)" --notes-file "$work/notes.md" --latest=false "$work/assets"/*; then
    made=yes; break
  fi
  [[ -z "$wait" ]] || { echo "Making $latest failed; trying again in $wait seconds"; sleep "${RETRY_WAIT:-$wait}"; }
done
if [[ $made == no ]]; then
  echo "ERROR: $latest could not be made, so there is no default $name now. Run it again with tag $tag to finish it."
  exit 1
fi
echo "Promoted $tag to $latest"
echo "Promoted \`$tag\` to \`$latest\`." >> "$summary"
