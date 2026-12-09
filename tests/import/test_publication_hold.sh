#!/usr/bin/env bash
# The upload entry points under the publication hold (.github/publication-hold), run
# against a fixture NAS root with a stub `gh` that records every call and refuses any
# release write. No real gh, NAS or release is touched.
#
# For each entry point:
#   - the section uploads' --dry-run still checks the files and prints the plan;
#   - a normal invocation stops at the hold (exit 3) before any release write;
#   - with the hold lifted (an empty hold file), the same invocation's first write is a
#     release create on CIPHER-Epi/jheem-data, which the stub refuses. So the hold is
#     the only thing stopping the write, and nothing targets tfojo1/jheem_analyses.
# Run from the repository root: bash tests/import/test_publication_hold.sh
set -euo pipefail

root=$(pwd)
[[ -f .github/publication-hold && -f scripts/publication_hold.R ]] || { echo "Run from the repository root" >&2; exit 2; }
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
: > "$work/no-hold"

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

for entry in "upload_sections.R syphilis" "upload_hiv_sections.R HIV" "upload_census_sections.R census"; do
  set -- $entry; script=$1; label=$2
  run "$script-dry" "$root/.github/publication-hold" "" Rscript "scripts/$script" "$nas" --dry-run
  check "$script --dry-run checks the files and uploads nothing" \
    test "$status" -eq 0 -a "$(writes)" -eq 0
  check "$script --dry-run prints the plan" grep -q "Dry run: nothing uploaded" "$work/$script-dry.out"

  run "$script-held" "$root/.github/publication-hold" "" Rscript "scripts/$script" "$nas"
  check "$script stops at the hold (exit 3) with no release write" \
    test "$status" -eq 3 -a "$(writes)" -eq 0
  check "$script says why it stopped" grep -q "Publication hold: not publishing $label sections to CIPHER-Epi/jheem-data" "$work/$script-held.out"

  run "$script-lifted" "$work/no-hold" "" Rscript "scripts/$script" "$nas"
  check "$script without the hold: first write is to CIPHER-Epi/jheem-data, refused by the stub" \
    grep -qE '^release create .*--repo CIPHER-Epi/jheem-data' "$GH_STUB_LOG"
  check "$script never addresses tfojo1/jheem_analyses" bash -c "! grep -q tfojo1 '$GH_STUB_LOG'"
done

run raw-held "$root/.github/publication-hold" "" Rscript scripts/upload_raw_data.R "$nas" v0000.00.00
check "upload_raw_data.R stops at the hold before any gh call or archive" \
  test "$status" -eq 3 -a ! -s "$GH_STUB_LOG"
check "upload_raw_data.R says why it stopped" grep -q "Publication hold: not publishing raw data release data-raw-v0000.00.00 to CIPHER-Epi/jheem-data" "$work/raw-held.out"
run raw-lifted "$work/no-hold" "" Rscript scripts/upload_raw_data.R "$nas" v0000.00.00
check "upload_raw_data.R without the hold: first write is to CIPHER-Epi/jheem-data, refused by the stub" \
  grep -qE '^release create data-raw-v0000.00.00 .*--repo CIPHER-Epi/jheem-data' "$GH_STUB_LOG"

run deps-held "$root/.github/publication-hold" "" Rscript scripts/upload_manager_deps.R "$nas" v0000.00.00
check "upload_manager_deps.R stops at the hold (exit 3) with no release write" \
  test "$status" -eq 3 -a "$(writes)" -eq 0
check "upload_manager_deps.R says why it stopped" grep -q "Publication hold: not publishing dependency release data-managers-v0000.00.00 to CIPHER-Epi/jheem-data" "$work/deps-held.out"
run deps-lifted "$work/no-hold" "" Rscript scripts/upload_manager_deps.R "$nas" v0000.00.00
check "upload_manager_deps.R without the hold: first write is to CIPHER-Epi/jheem-data, refused by the stub" \
  grep -qE '^release create data-managers-v0000.00.00 .*--repo CIPHER-Epi/jheem-data' "$GH_STUB_LOG"

run inputs-dry "$root/.github/publication-hold" "" bash .github/create-releases.sh --dry-run --q-drive "$nas"
check "create-releases.sh --dry-run creates nothing" test "$status" -eq 0 -a "$(writes)" -eq 0
run inputs-held "$root/.github/publication-hold" $'y\n' bash .github/create-releases.sh --q-drive "$nas"
check "create-releases.sh stops at the hold (exit 3) with no release write" \
  test "$status" -eq 3 -a "$(writes)" -eq 0
run inputs-lifted "$work/no-hold" $'y\n' bash .github/create-releases.sh --q-drive "$nas"
check "create-releases.sh without the hold: its write reaches the stub, which refuses it" \
  test "$(writes)" -ge 1

# The workflow helper reads the same file.
check "publication_hold.sh: every listed kind is held" bash -c '
  for kind in sections raw-data manager-deps manager-builds manager-promotion; do
    bash scripts/ci/publication_hold.sh "$kind" || exit 1
  done'
check "publication_hold.sh: an unlisted kind is not held" bash -c '! bash scripts/ci/publication_hold.sh not-a-kind'
check "publication_hold.sh: nothing is held without a hold file" \
  bash -c "! PUBLICATION_HOLD_FILE='$work/missing' bash scripts/ci/publication_hold.sh sections"

if [[ $failures -gt 0 ]]; then
  echo "$failures check(s) failed; outputs were in $work"
  trap - EXIT
  exit 1
fi
echo "Publication hold checks passed (no release was written)"
