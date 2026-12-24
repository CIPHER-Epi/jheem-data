#!/usr/bin/env bash
# Promote HIV Surveillance Manager and Promote Syphilis Manager (scripts/ci/promote_manager.sh),
# with made-up releases and a stand-in for GitHub (fixtures/stub_gh.py) that logs every write.
# Every refusal must change nothing.
# Run from the repository root: bash tests/import/test_promote_manager.sh (needs R with yaml,
# python3 and jq; no network, no data)
set -uo pipefail
[[ -f scripts/ci/promote_manager.sh ]] || { echo "Run from the repository root" >&2; exit 2; }
root=$PWD work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
failures=0
check() { local d=$1; shift; if "$@" > /dev/null 2>&1; then echo "ok   $d"; else echo "FAIL $d"; failures=$((failures + 1)); fi; }
has() { grep -qF -- "$2" "$1"; }

mkdir -p "$work/bin"
printf '#!/usr/bin/env bash\nexec python3 -I "%s" "$@"\n' "$root/tests/import/fixtures/stub_gh.py" > "$work/bin/gh"
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH" GH_LOG="$work/writes.log" GH_STORE="$work/store"
export REPO=CIPHER-Epi/jheem-data GH_TOKEN=repo-token RETRY_WAIT=0
releases="$GH_STORE/CIPHER-Epi__jheem-data"; mkdir -p "$releases"
H=hiv-surveillance-manager S=syphilis-manager
release() {  # <tag> <manager file> [needs review]   a made-up release, with its own checksums
  local d="$releases/$1/assets"; mkdir -p "$d"
  echo "contents of $1" > "$d/$2"; echo "Notes of $1" > "$releases/$1/body.md"
  [[ -z "${3:-}" ]] || echo "{\"needs_review\": $3}" > "$d/build_status.json"
  (cd "$d" && sha256sum * > "$work/sums" && mv "$work/sums" SHA256SUMS.txt)
}
release $H-v2027.01.05 surveillance.manager.rdata false
release $H-v2027.01.12 surveillance.manager.rdata true
release $H-latest surveillance.manager.rdata false
release hiv-surveillance-baseline-2026.09.01 surveillance.manager.rdata
release $S-v2027.01.05 syphilis.manager.rdata
release $S-v2027.01.05.2 syphilis.manager.rdata
release $S-latest syphilis.manager.rdata
rm "$releases/$S-v2027.01.05/assets/SHA256SUMS.txt"  # not every syphilis release has one

# Main's publication hold as the script reads it through the API.
printf '# main, for the tests\ncensus-promotion\n' > "$work/main-cleared"
printf 'hiv-promotion\n' > "$work/main-hiv-held"; printf 'syphilis-promotion\n' > "$work/main-syphilis-held"
: > "$work/main-empty"
export STUB_MAIN_HOLD="$work/main-cleared"
script=scripts/ci/promote_manager.sh
promote() {  # <manager> [tag] [reviewed]   (PROMOTE_REF: the run's ref, main by default)
  : > "$GH_LOG"
  REQUESTED_TAG=${2:-} REVIEWED_REMOVALS=${3:-} GITHUB_STEP_SUMMARY="$work/summary.md" \
    GITHUB_REF=${PROMOTE_REF-refs/heads/main} bash "$script" "$1" > "$work/promote.txt" 2>&1
}
state() { (cd "$releases" && find . -type f -exec sha256sum {} + | LC_ALL=C sort | sha256sum); }
refused() {  # <description> <what the message must say> <promote arguments ...>
  local d=$1 says=$2 before status; shift 2
  before=$(state); promote "$@"; status=$?
  check "refused, nothing changed: $d" test "$status" -ne 0 -a ! -s "$GH_LOG" -a "$before" = "$(state)"
  check "  and it says why" has "$work/promote.txt" "$says"
}
promoted() {  # <description> <alias> <dated tag> <promote arguments ...>
  local d=$1 alias=$2 tag=$3; shift 3
  promote "$@"; local status=$?
  check "promoted: $d" test "$status" -eq 0 -a "$(tr '\n' ' ' < "$GH_LOG")" = "delete $alias create $alias "
  check "  the alias holds exactly that release's files" diff -r "$releases/$tag/assets" "$releases/$alias/assets"
  check "  its notes name the release, for loaders and builds" grep -qxF "**Promoted from:** \`$tag\`" "$releases/$alias/body.md"
  check "  and keep the release's own" has "$releases/$alias/body.md" "Notes of $tag"
}

# Only from main, and only while main still clears the promotion.
for m in hiv syphilis; do
  [[ $m == hiv ]] && tag=$H-v2027.01.05 || tag=$S-v2027.01.05
  PROMOTE_REF=refs/heads/old-branch refused "$m, run from another branch" "runs from main only" $m $tag
  PROMOTE_REF=refs/tags/main refused "$m, run from a tag named main" "runs from main only" $m $tag
  PROMOTE_REF="" refused "$m, run from an unknown ref" "runs from main only" $m $tag
  STUB_MAIN_HOLD="$work/main-$m-held" refused "$m, cleared on the run's commit, held on main now" "$m-promotion is held on main" $m $tag
  STUB_MAIN_HOLD="$work/missing" refused "$m, main's hold can't be read" "can't be read" $m $tag
  STUB_MAIN_HOLD="$work/main-empty" refused "$m, main's hold is empty" "is held on main" $m $tag
done
# What each accepts.
refused "a syphilis tag given to HIV" "is not a dated HIV" hiv $S-v2027.01.05
refused "an HIV tag given to syphilis" "is not a dated Syphilis" syphilis $H-v2027.01.05
refused "the alias itself" "is not a dated Syphilis" syphilis $S-latest
refused "a release that isn't there" "was not found" syphilis $S-v2030.01.01
refused "an HIV build that needs review, not reviewed" "review box ticked" hiv $H-v2027.01.12 false
# With no tag, part of the list of releases must not pass for all of it.
GH_FAIL_LIST=$S-v2027.01.05.2 refused "syphilis, no tag, and the list fails before the newest build" "could not be read to the end" syphilis
mv "$releases/$H-v2027.01.12" "$work/later"; release $H-v2027.01.13 surveillance.manager.rdata false
GH_FAIL_LIST=$H-v2027.01.13 refused "HIV, the same" "could not be read to the end" hiv
rm -r "${releases:?}/${H:?}-v2027.01.13"; mv "$work/later" "$releases/$H-v2027.01.12"
# A review is about the build someone read, so it needs that build's tag.
refused "the review box ticked, no tag" "needs the tag of the build you reviewed" hiv "" true
refused "the review box ticked, a tag of spaces" "needs the tag of the build you reviewed" hiv "  " true
refused "the newest HIV build needs review: no tag, box not ticked" "review box ticked" hiv
release $H-v2027.01.02 surveillance.manager.rdata; refused "an HIV build that doesn't say" "doesn't say whether" hiv $H-v2027.01.02
release $H-v2027.01.03 surveillance.manager.rdata false; echo changed >> "$releases/$H-v2027.01.03/assets/surveillance.manager.rdata"
refused "an HIV file that doesn't match the build's checksums" "does not match its SHA256SUMS.txt" hiv $H-v2027.01.03
rm "$releases/$H-v2027.01.03/assets/SHA256SUMS.txt"; refused "an HIV release without checksums" "has no SHA256SUMS.txt" hiv $H-v2027.01.03
# The list must have the manager itself, once, and nothing that isn't a checksum. (GitHub's own
# digests match in all of these: they are of whatever was uploaded.)
listed() { release $H-v2027.01.03 surveillance.manager.rdata false; d="$releases/$H-v2027.01.03/assets"; }
listed; mv "$d/surveillance.manager.rdata" "$d/surveillance.manager.rdata.old"
(cd "$d" && sha256sum build_status.json surveillance.manager.rdata.old > SHA256SUMS.txt); echo changed > "$d/surveillance.manager.rdata"
refused "an HIV list with only a file whose name starts the same" "lists surveillance.manager.rdata exactly once" hiv $H-v2027.01.03
rm "${d:?}/surveillance.manager.rdata.old"
listed; sed 's/^[0-9a-f]*\(  surveillance\)/not-a-checksum\1/' "$d/SHA256SUMS.txt" > "$work/list"; cp "$work/list" "$d/SHA256SUMS.txt"
refused "an HIV list whose line for the manager isn't a checksum" "lists surveillance.manager.rdata exactly once" hiv $H-v2027.01.03
listed; echo "not a checksum line" >> "$d/SHA256SUMS.txt"
refused "an HIV list with another line that isn't a checksum" "does not match its SHA256SUMS.txt" hiv $H-v2027.01.03
listed; grep surveillance "$d/SHA256SUMS.txt" > "$work/line"; cat "$work/line" >> "$d/SHA256SUMS.txt"
refused "an HIV list with the manager twice" "lists surveillance.manager.rdata exactly once" hiv $H-v2027.01.03
release $S-v2027.01.03 syphilis.manager.rdata false; grep -v syphilis "$releases/$S-v2027.01.03/assets/SHA256SUMS.txt" > "$work/list"
cp "$work/list" "$releases/$S-v2027.01.03/assets/SHA256SUMS.txt"
refused "a syphilis list without the manager" "lists syphilis.manager.rdata exactly once" syphilis $S-v2027.01.03
rm -r "${releases:?}/${S:?}-v2027.01.03"
release $S-v2027.01.03 other.rdata; refused "a release without the manager" "does not hold syphilis.manager.rdata" syphilis $S-v2027.01.03
rm -r "$releases/$H-v2027.01.02" "$releases/$H-v2027.01.03" "$releases/$S-v2027.01.03"
# A download that differs from the digest GitHub publishes, and a file with no digest.
damaged() {  # <Python line run in the stand-in before anything else>
  mkdir -p "$work/bad"; { sed -n 1,/^import/p tests/import/fixtures/stub_gh.py; echo "$1"; sed 1,/^import/d tests/import/fixtures/stub_gh.py; } > "$work/bad/stub.py"
  printf '#!/usr/bin/env bash\nexec python3 -I "%s" "$@"\n' "$work/bad/stub.py" > "$work/bad/gh"; chmod +x "$work/bad/gh"
}
damaged 'if sys.argv[1:3] == ["release", "download"]: import atexit; atexit.register(lambda: open(os.path.join(sys.argv[sys.argv.index("--dir") + 1], "syphilis.manager.rdata"), "a").write("x"))'
PATH="$work/bad:$PATH" refused "a damaged download" "does not match its published digest" syphilis $S-v2027.01.05
damaged 'hashlib.sha256 = lambda data: type("Digest", (), {"hexdigest": lambda self: ""})()'
PATH="$work/bad:$PATH" refused "a file without a published digest" "without a published SHA-256" syphilis $S-v2027.01.05

promoted "a syphilis build by name" $S-latest $S-v2027.01.05 syphilis " $S-v2027.01.05 "
promoted "the newest syphilis build when none is named" $S-latest $S-v2027.01.05.2 syphilis
promoted "an HIV build by name" $H-latest $H-v2027.01.05 hiv $H-v2027.01.05
promoted "a reviewed HIV build, by name" $H-latest $H-v2027.01.12 hiv $H-v2027.01.12 true
promoted "an HIV baseline by name" $H-latest hiv-surveillance-baseline-2026.09.01 hiv hiv-surveillance-baseline-2026.09.01
GH_FAIL_CREATE=$S-latest GH_FAIL_TIMES=3 promote syphilis $S-v2027.01.05
check "making the alias fails three times, then works: promoted" test $? -eq 0 -a -d "$releases/$S-latest"
GH_FAIL_CREATE=$S-latest promote syphilis $S-v2027.01.05
check "it never works: fails after four tries" test $? -ne 0 -a "$(grep -c "create $S-latest" "$GH_LOG")" -eq 4
check "  and says there is no default, and to run it again" has "$work/promote.txt" "no default Syphilis Manager now. Run it again with tag $S-v2027.01.05"
promote syphilis $S-v2027.01.05
check "  and running it again finishes it" diff -r "$releases/$S-v2027.01.05/assets" "$releases/$S-latest/assets"

# The workflows run this script for their own manager, one promotion at a time.
check "both workflows run it for their own manager" Rscript -e '
  for (m in list(c("hiv-surveillance", "hiv"), c("syphilis", "syphilis"))) {
    job <- yaml::read_yaml(sprintf(".github/workflows/promote-%s-manager.yml", m[1]))$jobs$promote
    last <- job$steps[[length(job$steps)]]
    stopifnot(identical(last$run, paste("bash scripts/ci/promote_manager.sh", m[2])), is.null(last[["if"]]),
              identical(job$env$REPO, "${{ github.repository }}"), identical(job$env$REQUESTED_TAG, "${{ inputs.release_tag }}"),
              isFALSE(job$concurrency[["cancel-in-progress"]]),
              m[2] != "hiv" || identical(job$env$REVIEWED_REMOVALS, "${{ inputs.reviewed_removals }}"))
  }'

# Negative control: without the two protections, the same runs do write.
mkdir -p "$work/control"; cp scripts/ci/publication_cleared.sh "$work/control/"
grep -vF -e 'refs/heads/main ]]' -e 'stop "Promote runs from main only' -e 'PUBLICATION_HOLD_FILE=' -e 'is held on main' "$script" > "$work/control/promote_manager.sh"
check "control: the copy without them still parses" bash -n "$work/control/promote_manager.sh"
script="$work/control/promote_manager.sh"
PROMOTE_REF=refs/heads/old-branch promote syphilis $S-v2027.01.05
check "control: without the main-only check, another branch would have promoted" test -s "$GH_LOG"
STUB_MAIN_HOLD="$work/main-syphilis-held" promote syphilis $S-v2027.01.05
check "control: without main's hold, a held promotion would have gone through" test -s "$GH_LOG"

if [[ $failures -gt 0 ]]; then echo "$failures check(s) failed"; exit 1; fi
echo "Promote HIV and Promote Syphilis checks passed"
