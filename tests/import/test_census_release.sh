#!/usr/bin/env bash
# The census release from the build's release step to promotion, with made-up files and a
# stand-in for GitHub (fixtures/stub_gh.py) that logs every write:
#   1. manager-build.yml's own release step publishes two dated pre-releases from one build;
#   2. scripts/ci/shield_check.sh turns whatever the private run does into one answer;
#   3. scripts/ci/census_pair.sh records the answer on the release;
#   4. scripts/ci/promote_census.sh promotes only with a pass for exactly the two files, or
#      with a written reason when there is no answer. Every refusal must change nothing.
# Run from the repository root: bash tests/import/test_census_release.sh (needs R with yaml,
# python3 and jq; no network, no data)
set -uo pipefail
[[ -f scripts/ci/promote_census.sh ]] || { echo "Run from the repository root" >&2; exit 2; }
root=$PWD work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
failures=0
check() { local d=$1; shift; if "$@" > /dev/null 2>&1; then echo "ok   $d"; else echo "FAIL $d"; failures=$((failures + 1)); fi; }
has() { grep -qF -- "$2" "$1"; }
lacks() { ! grep -qF -- "$2" "$1"; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

mkdir -p "$work/bin"
printf '#!/usr/bin/env bash\nexec python3 -I "%s" "$@"\n' "$root/tests/import/fixtures/stub_gh.py" > "$work/bin/gh"
if ! find --version > /dev/null 2>&1; then  # the step uses GNU find's -printf; macOS has none
  printf '#!/usr/bin/env bash\nfor f in *.txt *.json *.md; do [[ -f "$f" ]] && echo "$f"; done\n' > "$work/bin/find"
fi
chmod +x "$work/bin/"*
export PATH="$work/bin:$PATH" GH_LOG="$work/writes.log" GH_STORE="$work/store"
export REPO=CIPHER-Epi/jheem-data GH_TOKEN=repo-token RETRY_WAIT=0
export GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=$REPO GITHUB_SHA=0123456789abcdef0123456789abcdef01234567
releases="$GH_STORE/CIPHER-Epi__jheem-data"; mkdir -p "$releases"; : > "$GH_LOG"
FULL=full.census.manager.rdata SMALLER=census.manager.rdata

# --- 1. The build's release step ------------------------------------------------------------
Rscript -e 'steps <- yaml::read_yaml(".github/workflows/manager-build.yml")$jobs$release$steps
  s <- Filter(function(x) identical(x$name, "Create versioned release"), steps)[[1]]
  writeLines(s$run, commandArgs(TRUE)[1])' "$work/release-step.sh"
build() {  # <run id> <content> [needs review]   a made-up build's outputs, then the real step
  local ws="$work/build-$1" out
  mkdir -p "$ws/_ci_outputs" "$ws/tmp"; ln -s "$root/scripts" "$ws/scripts"; out="$ws/_ci_outputs"
  echo "full census $2" > "$out/$FULL"; echo "smaller census $2" > "$out/$SMALLER"
  jq -n --arg f "$(sha "$out/$FULL")" --arg s "$(sha "$out/$SMALLER")" \
    '{full: {sha256: $f, bytes: 183000000, arrays: 31}, smaller: {sha256: $s, bytes: 81000000, arrays: 12}}' > "$out/census.manager.lineage.json"
  sha256sum "$out/${MANAGER_FILE:-$FULL}" > "$out/candidate_sha256.txt"
  echo "{\"needs_review\": ${3:-false}}" > "$out/build_status.json"
  printf 'sections_release=census-sections-v2027.01.01\nbaseline_release=x\n' > "$out/input_identity.txt"
  : > "$out/build_info_rows.md"; echo "# Census-manager candidate" > "$out/CANDIDATE.md"
  : > "$ws/output"
  (cd "$ws" && env MANAGER_NAME="${MANAGER_NAME:-Full Census Manager}" MANAGER_FILE="${MANAGER_FILE:-$FULL}" \
      RELEASE_STEM="${RELEASE_STEM:-full-census-manager}" PAIRED_STEM="${PAIRED_STEM-census-manager}" PAIRED_FILE="$SMALLER" \
      NEEDS_REVIEW_TEXT="this build removes structure." PROMOTE_WORKFLOW="Promote Census Manager" BASELINE_TAG=x \
      BUILD_DATE=2027.01.05 GITHUB_RUN_ID="$1" RUNNER_TEMP="$ws/tmp" GITHUB_OUTPUT="$ws/output" \
      GITHUB_STEP_SUMMARY="$ws/summary.md" bash -e "$work/release-step.sh") > "$ws/log.txt" 2>&1
}
check "the release step publishes a build" build 101 one
A=census-manager-v2027.01.05 FA=full-census-manager-v2027.01.05
check "two dated releases with one date, the full one first" test "$(tr '\n' ' ' < "$GH_LOG")" = "create $FA create $A "
check "both are pre-releases" test -f "$releases/$A/prerelease" -a -f "$releases/$FA/prerelease"
check "the smaller release holds its file, the lineage, its record and their digests" \
  test "$(LC_ALL=C ls "$releases/$A/assets" | tr '\n' ' ')" = "SHA256SUMS.txt census.manager.lineage.json census.manager.rdata release.json "
check "its notes say the SHIELD check is pending and name the full release" \
  test "$(grep -cF -e '**SHIELD check:** pending' -e "[\`$FA\`]" "$releases/$A/body.md")" -eq 2
check "the step hands the smaller release's tag to the check" has "$work/build-101/output" "paired_tag=$A"
mkdir -p "$releases/census-manager-v2027.01.05.2/assets"; : > "$releases/census-manager-v2027.01.05.2/body.md"
# The release job's own steps before it writes (it holds the write token,
# the build job doesn't): its settings from config.sh, and the digests of the files handed over.
Rscript -e 'w <- yaml::read_yaml(".github/workflows/manager-build.yml"); steps <- w$jobs$release$steps
  for (n in c("Read the manager\x27s release settings", "Check they are the files the build made"))
    writeLines(Filter(function(x) identical(x$name, n), steps)[[1]]$run, file.path(commandArgs(TRUE)[1], paste0(substr(n, 1, 4), ".sh")))
  up <- Filter(function(x) identical(x$name, "Upload candidate and evidence for review"), w$jobs$build$steps)[[1]]
  down <- Filter(function(x) identical(x$name, "Download the build\x27s files"), steps)[[1]]
  stopifnot(identical(up$with$name, down$with$name), identical(up$with$path, "_ci_outputs/"), identical(down$with$path, "_ci_outputs"))' "$work" \
  && echo "ok   the release job downloads the artifact the build uploads" || { echo "FAIL the release job downloads the artifact the build uploads"; failures=$((failures + 1)); }
# The build job's hand-over step itself, as the shell runs it (bash -e): with a second file (the
# census) and without (HIV, whose first build here stopped on this step on 12-22).
Rscript -e 'steps <- yaml::read_yaml(".github/workflows/manager-build.yml")$jobs$build$steps
  writeLines(Filter(function(x) identical(x$name, "Hand the release to the release job"), steps)[[1]]$run, commandArgs(TRUE)[1])' "$work/handover.sh"
handover() { (cd "$work/build-101" && : > "$work/handover-out" && env BUILD_DATE=2027.01.05 PAIRED_FILE="$1" GITHUB_OUTPUT="$work/handover-out" bash -e "$work/handover.sh") > /dev/null 2>&1; }
check "the hand-over step runs for a manager with a second file" bash -c "$(declare -f handover); work='$work'; handover $SMALLER && grep -qx publish=true '$work/handover-out' && grep -q '^paired_sha256=[0-9a-f]\{64\}$' '$work/handover-out'"
check "  and for one without (HIV)" bash -c "$(declare -f handover); work='$work'; handover '' && grep -qx publish=true '$work/handover-out' && grep -qx build_date=2027.01.05 '$work/handover-out' && ! grep -q paired '$work/handover-out'"
settings() { : > "$work/release-env"; env MANAGER_DIR=$1 BUILD_DATE=$2 GITHUB_ENV="$work/release-env" bash -e "$work/Read.sh" > /dev/null 2>&1; }
check "the release job reads the census's settings, with its second file" bash -c "$(declare -f settings); work='$work'; settings census.manager 2027.01.05 && grep -qx RELEASE_STEM=full-census-manager '$work/release-env' && grep -qx PAIRED_STEM=census-manager '$work/release-env'"
check "  and HIV's, without one" bash -c "$(declare -f settings); work='$work'; settings hiv.surveillance.manager 2027.01.05 && ! grep -q PAIRED '$work/release-env'"
check "  and stops without the build's date" bash -c "$(declare -f settings); work='$work'; ! settings census.manager ''"
handed() { (cd "$work/build-101" && env MANAGER_FILE=$FULL PAIRED_FILE=$SMALLER CANDIDATE_SHA256=$1 PAIRED_SHA256=$2 bash -e "$work/Chec.sh") > /dev/null 2>&1; }
F101=$(sha "$work/build-101/_ci_outputs/$FULL") S101=$(sha "$work/build-101/_ci_outputs/$SMALLER")
check "the release job takes the files the build recorded" handed "$F101" "$S101"
check "  and stops if the full file isn't the one recorded" bash -c "$(declare -f handed); work='$work' FULL=$FULL SMALLER=$SMALLER; ! handed $S101 $S101"
check "  or the second file isn't" bash -c "$(declare -f handed); work='$work' FULL=$FULL SMALLER=$SMALLER; ! handed $F101 $F101"
check "a second build that day publishes" build 102 two
check "it takes the first version free for both files" test -d "$releases/$A.3" -a -d "$releases/$FA.3"
rm -r "$releases/census-manager-v2027.01.05.2"
MANAGER_NAME="HIV Surveillance Manager" MANAGER_FILE=$SMALLER RELEASE_STEM=hiv-surveillance-manager PAIRED_STEM="" build 103 hiv
check "a manager without a second file: one release, not a pre-release, no tag for the check" bash -c \
  "test -d '$releases/hiv-surveillance-manager-v2027.01.05' -a ! -e '$releases/hiv-surveillance-manager-v2027.01.05/prerelease' && ! grep -q paired_tag '$work/build-103/output'"

check "the check's record and Promote share one lock, and neither cancels the other" Rscript -e '
  y <- function(f) yaml::read_yaml(file.path(".github/workflows", f))
  a <- y("census-shield-check.yml")$jobs$check$concurrency; b <- y("promote-census-manager.yml")$jobs$promote$concurrency
  stopifnot(identical(a$group, "census-release-decision"), identical(b$group, a$group),
            isFALSE(a[["cancel-in-progress"]]), isFALSE(b[["cancel-in-progress"]]))'

# --- 2. One answer from whatever the private run does ----------------------------------------
export CHECK_REPO=CIPHER-Epi/jheem_analyses CHECK_WORKFLOW=shield-census-check.yml CHECK_REF=census-check POLL_SECONDS=0
check "the two releases are one pair" bash scripts/ci/census_pair.sh verify "$A" "$work/pair"
check "the full release's tag names the same pair" bash -c \
  "bash scripts/ci/census_pair.sh verify $FA '$work/pair2' && cmp '$work/pair/pair.json' '$work/pair2/pair.json'"
ask() {  # <how the private run behaves> -> $work/answer.json
  rm -f "$work/answer.json"; : > "$GH_LOG"
  PRIVATE_RUN=$1 APP_TOKEN=${2-app-token} WAIT_MINUTES=${WAIT_MINUTES:-1} \
    bash scripts/ci/shield_check.sh "${3:-$work/pair/pair.json}" "$work/answer.json" > "$work/ask.txt" 2>&1
}
answer() { [[ "$(jq -r .result "$work/answer.json")" == "$1" ]]; }
for said in pass fail inconclusive; do ask $said; check "the private check says $said: $said" answer $said; done
ask pass
check "the request names both tags and digests, and nothing else" test \
  "$(sed 's/^dispatch //' "$GH_LOG" | jq -c '.inputs | keys')" = '["full_sha256","full_tag","smaller_sha256","smaller_tag"]'
check "the digests are the released files'" test "$(sed 's/^dispatch //' "$GH_LOG" | jq -r .inputs.smaller_sha256)" = "$(sha "$releases/$A/assets/$SMALLER")"
for odd in cancelled two-answers contradicts refused no-id; do
  ask $odd; check "private run $odd: inconclusive" answer inconclusive
done
WAIT_MINUTES=0 ask never-ends; check "no answer in time: inconclusive" answer inconclusive
ask pass ""; check "no GitHub App token: inconclusive, and nothing is asked" bash -c "[[ \$(jq -r .result '$work/answer.json') == inconclusive && ! -s '$GH_LOG' ]]"
ask pass wrong-token; check "a refused token: inconclusive" answer inconclusive
ask inconclusive app-token --connection-test
check "connection test: the check's own refusal comes back, with no detail added" \
  test "$(jq -r '.result + "/" + .detail' "$work/answer.json")" = "inconclusive/"

# --- 3 and 4. Recording the answer, and what Promote accepts ---------------------------------
record() {  # <result> [detail]
  jq -n --arg r "$1" --arg d "${2:-}" '{result: $r, detail: $d, private_run: "https://example.org/private"}' > "$work/answer.json"
  : > "$GH_LOG"; : > "$work/record-summary.md"
  GITHUB_STEP_SUMMARY="$work/record-summary.md" \
    bash scripts/ci/census_pair.sh record "$work/pair/pair.json" "$work/answer.json" https://example.org/run > "$work/record.txt" 2>&1
}
edit_record() { jq "$1" "$releases/$A/assets/shield_check.json" > "$work/edited" && cp "$work/edited" "$releases/$A/assets/shield_check.json"; }
# Main's publication hold as Promote reads it through the API (fixtures/stub_gh.py): census-promotion
# cleared, unless a test says otherwise.
printf '# main, for the tests\nhiv-sections\nhiv-builds\n' > "$work/main-cleared"
printf '# main, for the tests\nsections\ncensus-promotion\n' > "$work/main-held"
export STUB_MAIN_HOLD="$work/main-cleared"
promote() {  # [tag] [reviewed] [reason]   (PROMOTE_REF: the run's ref, main by default)
  : > "$GH_LOG"
  REQUESTED_TAG=${1-$A} REVIEWED_CHANGES=${2:-false} NO_CHECK_REASON=${3:-} GITHUB_STEP_SUMMARY="$work/promote-summary.md" \
    GITHUB_REF=${PROMOTE_REF:-refs/heads/main} bash scripts/ci/promote_census.sh > "$work/promote.txt" 2>&1
}
refused() {  # <description> <what the message must say> <promote arguments ...>
  local d=$1 says=$2 before after; shift 2
  before=$(cd "$releases" && tar -cf - . | sha256sum); promote "$@"; local status=$?
  after=$(cd "$releases" && tar -cf - . | sha256sum)
  check "refused, nothing changed: $d" test "$status" -ne 0 -a ! -s "$GH_LOG" -a "$before" = "$after"
  check "  and it says why" has "$work/promote.txt" "$says"
}
reset() { rm -rf "$releases/full-census-manager-latest" "$releases/census-manager-latest" "$releases/$A/assets/shield_check.json" "$releases/$A/assets/shield_check_retry.json"; }
recorded() { [[ "$(jq -r .result "$releases/$A/assets/${2:-shield_check.json}")" == "$1" ]]; }
WHY="Private minutes used up until January"

refused "no result" "there is no SHIELD check result"
record fail
refused "a fail" "the check failed"
refused "a fail, with a written reason" "A reason doesn't override that" "$A" false "$WHY"
# A check with no answer never replaces a conclusive one.
record inconclusive "no GitHub App token"
check "a check with no answer after a fail leaves the fail recorded" recorded fail
check "  and keeps the answerless check separately" recorded inconclusive shield_check_retry.json
check "  and the notes say the fail stands" has "$releases/$A/body.md" "so the fail stands"
refused "a fail, then a check with no answer, with a written reason" "A reason doesn't override that" "$A" false "$WHY"
record pass
check "a later pass replaces the fail" recorded pass
record inconclusive "no answer within 50 minutes"
check "a check with no answer after a pass leaves the pass" recorded pass
record fail
check "a later fail replaces the pass" recorded fail
refused "a pass, then a fail" "the check failed"
# A fail that can't be saved: tried again; if it never works, the run itself must say that an
# earlier pass doesn't count, because Promote reads only what is on the release.
unsaved() { ! record "$1"; }
export GH_FAIL_UPLOAD=shield_check.json
record pass
GH_FAIL_TIMES=3 check "saving a fail fails three times, then works: the fail is recorded" record fail
check "  over the earlier pass" recorded fail
check "  and the run doesn't say otherwise" test ! -s "$work/record-summary.md"
for late in "" yes; do
  export GH_FAIL_UPLOAD_LATE=$late; GH_FAIL_UPLOAD="" record pass
  check "a fail that can't be saved (the old pass $([[ -n "$late" ]] && echo "already deleted" || echo "still there")): the run fails, after four tries" \
    bash -c "$(declare -f record unsaved); work='$work'; unsaved fail && [[ \$(grep -c '^upload' '$GH_LOG') -eq 4 ]]"
  check "  the run shows an error: this one failed, and the earlier pass must not be used" \
    grep -qE "^::error::The SHIELD check of $A FAILED.*an earlier pass shown there must not be used" "$work/record.txt"
  check "  and so does its summary" has "$work/record-summary.md" "Do not promote $A"
done
unset GH_FAIL_UPLOAD_LATE
# What Promote would still accept is taken away, if GitHub lets it.
says() { [[ "$(grep -F '**SHIELD check:**' "$releases/$A/body.md")" == '**SHIELD check:** '$1 ]]; }  # the one line, as a pattern
reset; GH_FAIL_UPLOAD="" record pass; unsaved fail
check "a fail that can't be saved: the earlier pass is removed" test ! -e "$releases/$A/assets/shield_check.json"
check "  the notes say it failed, and not to promote it" says "FAILED, *Do not promote it, even with a written reason*"
refused "  so Promote no longer accepts the earlier pass" "there is no SHIELD check result"
GH_FAIL_UPLOAD="" record inconclusive "no answer within 50 minutes"
check "  a later check with no answer leaves that line in the notes" says "FAILED, *gave no answer (no answer within 50 minutes)"
GH_FAIL_UPLOAD="" record pass
check "  a later pass replaces it" says "pass, *"
export GH_FAIL_CHANGE=yes; unsaved fail
check "nor can the pass be removed or the notes changed: both were tried" test "$(grep -cE '^(delete-asset|edit)' "$GH_LOG")" -eq 2
check "  the notes are as they were" says "pass, *"
check "  and the run still says the earlier pass must not be used" has "$work/record-summary.md" "an earlier pass shown there must not be used"
unset GH_FAIL_CHANGE
GH_FAIL_UPLOAD="" record fail; unsaved fail
check "a second fail that can't be saved leaves the first one recorded" recorded fail
check "a pass that can't be saved: the run fails and says to check again" unsaved pass
check "  without calling it a fail" lacks "$work/record.txt" "FAILED"
unset GH_FAIL_UPLOAD
reset
record inconclusive "no answer within 50 minutes"
check "a check with no answer and nothing before it records no decision" test ! -e "$releases/$A/assets/shield_check.json"
refused "no answer" "gave no answer"
refused "no answer, with a blank reason" "gave no answer" "$A" false "   "
record pass
for side in full smaller; do
  record pass; edit_record ".$side.sha256 = \"$(printf 'f%.0s' {1..64})\""
  refused "a pass for a different $side file" "was for different files"
  refused "a pass for a different $side file, with a written reason" "was for different files" "$A" false "$WHY"
done
record pass; edit_record '.smaller.tag = "census-manager-v2027.01.05.3"'
refused "a pass copied from another release" "was for different files"
record pass; edit_record 'del(.result)'
refused "a record without a result" "can't be read" "$A" false "$WHY"
record pass; echo "not json" > "$releases/$A/assets/shield_check.json"
refused "a record that can't be read" "can't be read" "$A" false "$WHY"

record pass
cp "$releases/$A/assets/$SMALLER" "$work/keep"; echo tampered >> "$releases/$A/assets/$SMALLER"
refused "the smaller file replaced after the pass" "can't be promoted"
(cd "$releases/$A/assets" && sha256sum "$SMALLER" census.manager.lineage.json release.json > SHA256SUMS.txt)
refused "the smaller file and its digests replaced after the pass" "was not made from the full file"
cp "$work/keep" "$releases/$A/assets/$SMALLER"
(cd "$releases/$A/assets" && sha256sum "$SMALLER" census.manager.lineage.json release.json > SHA256SUMS.txt)
mv "$releases/$FA" "$work/full-away"
refused "the full release missing" "was not found"
mv "$work/full-away" "$releases/$FA"
refused "a tag that isn't a dated census" "is not a dated census release" census-manager-latest
echo '{"needs_review": true}' > "$releases/$FA/assets/build_status.json"
(cd "$releases/$FA/assets" && sha256sum $(ls | grep -v SHA256SUMS) > SHA256SUMS.txt)
refused "structural removals not reviewed, though the check passed" "Review its release notes"

# Only from main, and only while main still clears census-promotion
PROMOTE_REF=refs/heads/clearance-branch refused "a run from another branch" "Promote runs from main only" "$A" true
STUB_MAIN_HOLD="$work/main-held" refused "cleared on the run's commit, held on main now" "census-promotion is held on main" "$A" true
STUB_MAIN_HOLD="$work/missing" refused "main's hold can't be read" "can't be read" "$A" true

# What does get promoted
check "promoted: a pass, with the removals reviewed" promote "$A" true
check "the full alias moves first, then the smaller" test "$(tr '\n' ' ' < "$GH_LOG")" = "create full-census-manager-latest create census-manager-latest "
check "each alias holds its own dated file" bash -c \
  "cmp '$releases/census-manager-latest/assets/$SMALLER' '$releases/$A/assets/$SMALLER' && cmp '$releases/full-census-manager-latest/assets/$FULL' '$releases/$FA/assets/$FULL'"
tag_of() { sed -E -n 's/^\*\*Promoted from:\*\* `([^`]*)`.*/\1/p' "$releases/$1/body.md" | head -1; }
check "builds and loaders read the dated tag each alias came from" test "$(tag_of full-census-manager-latest) $(tag_of census-manager-latest)" = "$FA $A"
check "both aliases' notes say the check passed" test "$(cat "$releases"/*-latest/body.md | grep -c '^\*\*SHIELD check at promotion:\*\* passed')" -eq 2
echo '{"needs_review": false}' > "$releases/$FA/assets/build_status.json"
(cd "$releases/$FA/assets" && sha256sum $(ls | grep -v SHA256SUMS) > SHA256SUMS.txt)
check "promoted again, and a reason that wasn't needed isn't recorded" bash -c "$(declare -f promote); A=$A work='$work' releases='$releases'; promote $A false '$WHY' && ! grep -qF '$WHY' '$releases/census-manager-latest/body.md'"

for state in none inconclusive; do
  reset; [[ $state == none ]] || record inconclusive
  check "promoted with a written reason: $state" promote "$A" false "$WHY"
  check "  and both aliases' notes keep the reason" test "$(cat "$releases"/*-latest/body.md | grep -cF "Promoted without it: $WHY")" -eq 2
done
reset
check "a reason can't pass for the line loaders read" bash -c "$(declare -f promote); A=$A work='$work'; promote $A false \$'x\n**Promoted from:** \`census-manager-v1999.01.01\`'"
check "  the dated tag is still the real one" test "$(tag_of census-manager-latest)" = "$A"
check "  and the reason stays on one line" test "$(grep -c '1999' "$releases/census-manager-latest/body.md")" -eq 1

# A review, or a reason, is about the build someone read: it needs that build's tag
reset; record pass
refused "the review box ticked, no tag" "needs the tag of the build you reviewed" "" true
refused "a written reason, no tag" "needs the tag of the build you reviewed" "" false "$WHY"
refused "the review box ticked, a tag of spaces" "needs the tag of the build you reviewed" "  " true
refused "a blank reason and no tag: treated as neither" "no SHIELD check result for $A.3" "" false "   "

# Newest by default; an interrupted promotion; going back
reset; record pass
GH_FAIL_LIST="$A.3" refused "blank tag, and the list of releases fails part way" "could not be read to the end" ""
refused "blank tag: the newest build, which has no result" "no SHIELD check result for $A.3" ""
check "the blank tag's pair was the newest" has "$work/promote.txt" "the newest build is $A.3"
GH_FAIL_CREATE=census-manager-latest GH_FAIL_TIMES=3 check "making an alias fails three times, then works: promoted" promote "$A"
check "  the full alias was made once" test "$(grep -c 'create full-census-manager-latest' "$GH_LOG")" -eq 1
export GH_FAIL_CREATE=census-manager-latest
check "an interrupted promotion fails" bash -c "$(declare -f promote); A=$A work='$work'; ! promote $A"
check "  after four tries" test "$(grep -c 'create census-manager-latest' "$GH_LOG")" -eq 4
check "  and says to run it again, once" test "$(grep -c "Run it again with tag $A" "$work/promote.txt")" -eq 1
unset GH_FAIL_CREATE
check "  running it again finishes the job" promote "$A"
bash scripts/ci/census_pair.sh verify "$A.3" "$work/pair3" > /dev/null
mv "$work/pair" "$work/pair1"; mv "$work/pair3" "$work/pair"; record pass
check "a later build with its own pass is promoted" promote ""
check "going back to the earlier build works, on its own pass" bash -c "$(declare -f promote); A=$A work='$work'; promote $A && grep -qF '\`$A\`' '$releases/census-manager-latest/body.md'"

if (( failures )); then echo "$failures census release check(s) failed"; exit 1; fi
echo "Census release checks passed"
