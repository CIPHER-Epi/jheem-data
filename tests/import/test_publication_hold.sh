#!/usr/bin/env bash
# The upload entry points under the publication hold (.github/publication-hold), run
# against a fixture NAS root with a stub `gh` that records every call and refuses any
# release write. No real gh, NAS or release is touched.
#
# For each entry point:
#   - the section uploads' --dry-run still checks the files and prints the plan;
#   - a normal invocation stops at the hold (exit 3) before any release write;
#   - a missing, empty or unreadable hold file also stops it (exit 3): only a readable
#     policy that does not list the kind clears it, and the section dry-runs still work;
#   - with the hold lifted (a readable policy listing nothing), the same invocation's
#     first write is a release create on CIPHER-Epi/jheem-data, which the stub refuses.
#     So the hold is the only thing stopping the write, and nothing targets
#     tfojo1/jheem_analyses.
# Run from the repository root: bash tests/import/test_publication_hold.sh
set -euo pipefail

root=$(pwd)
[[ -f .github/publication-hold && -f scripts/publication_hold.R ]] || { echo "Run from the repository root" >&2; exit 2; }
# A policy that holds every kind, whatever the live one has cleared so far.
all_held=$PWD/tests/import/fixtures/publication-hold-all
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A stub gh first on the PATH, and an empty gh config so a real gh would be signed out.
mkdir -p "$work/bin" "$work/gh-config"
cat > "$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$GH_STUB_LOG"
case "${1:-} ${2:-}" in
  "--version "*) echo "gh stub"; exit 0 ;;
  "release view") exit 1 ;;
  "release create"|"release upload"|"release delete"|"release edit")
    echo "stub gh: refused release write: $*" >&2; exit 97 ;;
  *) exit 0 ;;
esac
EOF
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH" GH_CONFIG_DIR="$work/gh-config" GH_TOKEN=invalid-stub-token
[[ "$(command -v gh)" == "$work/bin/gh" ]]

# Fixture NAS root: placeholder files with the expected names.
nas="$work/nas"
merge="$nas/data_managers/data.manager.merge"
mkdir -p "$merge" "$nas/data_raw/example" "$nas/data_raw/syphilis.manager/births.for.congenital.syphilis.proportion"
for i in 1 2 3 4; do echo "fixture $i" > "$merge/syphilis.manager_section$i.rdata"; done
for i in 1 2 3 4 5; do echo "fixture $i" > "$merge/surveillance.manager_section$i.rdata"; done
for i in 1 2 3; do echo "fixture $i" > "$merge/census.manager_section$i.rdata"; done
echo fixture > "$nas/data_managers/surveillance.manager.rdata"
echo fixture > "$nas/data_managers/stratification_analysis_results_county_based.rdata"
echo fixture > "$nas/data_raw/example/file.txt"
echo fixture > "$nas/data_raw/syphilis.manager/births.for.congenital.syphilis.proportion/births.xlsx"
# Hold policies: lifted (readable, lists nothing) and four that must hold everything.
printf '# Every hold lifted (test fixture)\n' > "$work/lifted-hold"
: > "$work/empty-hold"
mkdir -p "$work/dir-hold"
echo sections > "$work/unreadable-hold"; chmod 000 "$work/unreadable-hold"
invalid=("$work/missing-hold" "$work/empty-hold" "$work/dir-hold")
# Unreadable only when not running as root (root reads it anyway).
[[ -r "$work/unreadable-hold" ]] || invalid+=("$work/unreadable-hold")
trap 'chmod 600 "$work/unreadable-hold" 2>/dev/null; rm -rf "$work"' EXIT

failures=0
check() {  # <description> <condition...>
  local description=$1; shift
  if "$@"; then echo "ok   $description"; else echo "FAIL $description"; failures=$((failures + 1)); fi
}
writes() { grep -cE '^release (create|upload|delete|edit)' "$GH_STUB_LOG" || true; }

run() {  # <name> <hold file> <stdin> <command...>: sets status, out, log
  local name=$1 hold=$2 input=$3; shift 3
  export GH_STUB_LOG="$work/$name.gh.log"; : > "$GH_STUB_LOG"
  set +e
  out=$(printf '%s' "$input" | PUBLICATION_HOLD_FILE="$hold" "$@" 2>&1)
  status=$?
  set -e
  printf '%s\n' "$out" > "$work/$name.out"
}

invalid_message="is missing, empty or unreadable, so every kind is held"

for entry in "upload_sections.R syphilis" "upload_hiv_sections.R HIV" "upload_census_sections.R census"; do
  set -- $entry; script=$1; label=$2
  run "$script-dry" "$all_held" "" Rscript "scripts/$script" "$nas" --dry-run
  check "$script --dry-run checks the files and uploads nothing" \
    test "$status" -eq 0 -a "$(writes)" -eq 0
  check "$script --dry-run prints the plan" grep -q "Dry run: nothing uploaded" "$work/$script-dry.out"
  run "$script-dry-missing" "$work/missing-hold" "" Rscript "scripts/$script" "$nas" --dry-run
  check "$script --dry-run still works without a hold file, uploading nothing" \
    test "$status" -eq 0 -a "$(writes)" -eq 0

  run "$script-held" "$all_held" "" Rscript "scripts/$script" "$nas"
  check "$script stops at the hold (exit 3) with no release write" \
    test "$status" -eq 3 -a "$(writes)" -eq 0
  check "$script says why it stopped" grep -q "Publication hold: not publishing $label sections to CIPHER-Epi/jheem-data" "$work/$script-held.out"

  for policy in "${invalid[@]}"; do
    case_name="$script-$(basename "$policy")"
    run "$case_name" "$policy" "" Rscript "scripts/$script" "$nas"
    check "$script with a $(basename "$policy") file stops (exit 3) with no release write" \
      test "$status" -eq 3 -a "$(writes)" -eq 0
    check "$script with a $(basename "$policy") file says the file is the problem" \
      grep -q "$invalid_message" "$work/$case_name.out"
  done

  run "$script-lifted" "$work/lifted-hold" "" Rscript "scripts/$script" "$nas"
  check "$script with the hold lifted: first write is to CIPHER-Epi/jheem-data, refused by the stub" \
    grep -qE '^release create .*--repo CIPHER-Epi/jheem-data' "$GH_STUB_LOG"
  check "$script never addresses tfojo1/jheem_analyses" bash -c "! grep -q tfojo1 '$GH_STUB_LOG'"
done

# The two section holds are separate: census-sections holds only the census upload, and
# sections only the HIV and syphilis uploads.
printf 'census-sections\n' > "$work/census-sections-only"
printf 'sections\n' > "$work/sections-only"
for entry in "upload_sections.R sections" "upload_hiv_sections.R sections" "upload_census_sections.R census-sections"; do
  set -- $entry; script=$1; kind=$2
  for policy in census-sections-only sections-only; do
    run "$script-$policy" "$work/$policy" "" Rscript "scripts/$script" "$nas"
    if [[ "$policy" == "$kind-only" ]]; then
      check "$script is held by a policy listing only $kind (exit 3, no release write)" \
        test "$status" -eq 3 -a "$(writes)" -eq 0
    else
      check "$script is not held by a policy listing only ${policy%-only}: its first write reaches the stub" \
        grep -qE '^release create .*--repo CIPHER-Epi/jheem-data' "$GH_STUB_LOG"
    fi
  done
done

for entry in "upload_raw_data.R|raw data release|data-raw-v0000.00.00" \
             "upload_manager_deps.R|dependency release|data-managers-v0000.00.00"; do
  IFS='|' read -r script what tag <<<"$entry"; what="$what $tag"
  run "$script-held" "$all_held" "" Rscript "scripts/$script" "$nas" v0000.00.00
  check "$script stops at the hold (exit 3) with no release write" \
    test "$status" -eq 3 -a "$(writes)" -eq 0
  check "$script says why it stopped" grep -q "Publication hold: not publishing $what to CIPHER-Epi/jheem-data" "$work/$script-held.out"
  for policy in "${invalid[@]}"; do
    case_name="$script-$(basename "$policy")"
    run "$case_name" "$policy" "" Rscript "scripts/$script" "$nas" v0000.00.00
    check "$script with a $(basename "$policy") file stops (exit 3) with no release write" \
      test "$status" -eq 3 -a "$(writes)" -eq 0 -a -n "$(grep -l "$invalid_message" "$work/$case_name.out")"
  done
  run "$script-lifted" "$work/lifted-hold" "" Rscript "scripts/$script" "$nas" v0000.00.00
  check "$script with the hold lifted: first write is to CIPHER-Epi/jheem-data, refused by the stub" \
    grep -qE "^release create $tag .*--repo CIPHER-Epi/jheem-data" "$GH_STUB_LOG"
done
run raw-held-calls "$all_held" "" Rscript scripts/upload_raw_data.R "$nas" v0000.00.00
check "upload_raw_data.R stops before any gh call or archive" test "$status" -eq 3 -a ! -s "$GH_STUB_LOG"

run inputs-dry "$all_held" "" bash .github/create-releases.sh --dry-run --q-drive "$nas"
check "create-releases.sh --dry-run creates nothing" test "$status" -eq 0 -a "$(writes)" -eq 0
run inputs-held "$all_held" $'y\n' bash .github/create-releases.sh --q-drive "$nas"
check "create-releases.sh stops at the hold (exit 3) with no release write" \
  test "$status" -eq 3 -a "$(writes)" -eq 0
for policy in "${invalid[@]}"; do
  run "inputs-$(basename "$policy")" "$policy" $'y\n' bash .github/create-releases.sh --q-drive "$nas"
  check "create-releases.sh with a $(basename "$policy") file stops (exit 3) with no release write" \
    test "$status" -eq 3 -a "$(writes)" -eq 0
done
# A copy without the hold helper beside it cannot read the policy, so it stays held.
mkdir -p "$work/no-helper/.github"; cp .github/create-releases.sh "$work/no-helper/.github/"
run inputs-no-helper "$work/lifted-hold" $'y\n' bash "$work/no-helper/.github/create-releases.sh" --q-drive "$nas"
check "create-releases.sh without the hold helper stops (exit 3) with no release write" \
  test "$status" -eq 3 -a "$(writes)" -eq 0
run inputs-lifted "$work/lifted-hold" $'y\n' bash .github/create-releases.sh --q-drive "$nas"
check "create-releases.sh with the hold lifted: its write reaches the stub, which refuses it" \
  test "$(writes)" -ge 1

# The workflow helper: exit 0 only for an explicitly cleared kind.
helper() { bash scripts/ci/publication_cleared.sh "$@" 2>/dev/null; }
# The live policy names only kinds that exist: a misspelt line would hold nothing.
check "the live policy is readable and lists only known kinds" bash -c "
  [[ -s .github/publication-hold ]] && ! grep -vE '^(#|[[:space:]]*$)' .github/publication-hold | grep -vxFf <(grep -v '^#' '$all_held') | grep -q ."
check "publication_cleared.sh: every listed kind is held (exit 1)" env PUBLICATION_HOLD_FILE="$all_held" bash -c '
  for kind in sections census-sections raw-data manager-deps manager-builds census-builds manager-promotion census-promotion; do
    bash scripts/ci/publication_cleared.sh "$kind" 2>/dev/null; [[ $? -eq 1 ]] || exit 1
  done'
check "publication_cleared.sh: a readable policy that lists nothing clears (exit 0)" \
  env PUBLICATION_HOLD_FILE="$work/lifted-hold" bash scripts/ci/publication_cleared.sh manager-builds
# The census can be cleared alone, and clearing the others leaves the census held.
grep -v '^census-' "$all_held" > "$work/census-cleared"
grep -v '^manager-[bp]' "$all_held" > "$work/others-cleared"
check "publication_cleared.sh: clearing the census clears only the census" bash -c "
  export PUBLICATION_HOLD_FILE='$work/census-cleared'; h() { bash scripts/ci/publication_cleared.sh \$1 2>/dev/null; }
  h census-sections && h census-builds && h census-promotion && ! h manager-builds && ! h manager-promotion && ! h sections"
check "publication_cleared.sh: clearing HIV and syphilis leaves the census held" bash -c "
  export PUBLICATION_HOLD_FILE='$work/others-cleared'; h() { bash scripts/ci/publication_cleared.sh \$1 2>/dev/null; }
  h manager-builds && h manager-promotion && ! h census-sections && ! h census-builds && ! h census-promotion"
for policy in "${invalid[@]}"; do
  check "publication_cleared.sh: a $(basename "$policy") file holds every kind (exit 2)" bash -c "
    PUBLICATION_HOLD_FILE='$policy' bash scripts/ci/publication_cleared.sh sections 2>/dev/null; [[ \$? -eq 2 ]]"
done
check "publication_cleared.sh: a bad argument is not a clearance" bash -c '! bash scripts/ci/publication_cleared.sh 2>/dev/null'

if [[ $failures -gt 0 ]]; then
  echo "$failures check(s) failed; outputs were in $work"
  trap - EXIT
  exit 1
fi
echo "Publication hold checks passed (no release was written)"
