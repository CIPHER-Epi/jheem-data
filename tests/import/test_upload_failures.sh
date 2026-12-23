#!/usr/bin/env bash
# When an upload fails, what everyone gets by default (the -latest release) must stay as it was,
# and the script must stop with an error. All five upload scripts, against a made-up Q: drive and
# a stand-in for gh that fails where a test asks it to.
# Run from the repository root: bash tests/import/test_upload_failures.sh (needs R with digest
# and jsonlite; no network, no data)
set -uo pipefail
[[ -f scripts/upload_raw_data.R ]] || { echo "Run from the repository root" >&2; exit 2; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
failures=0
check() { local d=$1; shift; if "$@" > /dev/null 2>&1; then echo "ok   $d"; else echo "FAIL $d"; failures=$((failures + 1)); fi; }
has() { grep -qF -- "$2" "$1"; }
lacks() { ! grep -qE -- "$2" "$1"; }

mkdir -p "$work/bin"
cat > "$work/bin/gh" <<'STUB'
#!/usr/bin/env bash
# FAIL: a pattern; the release writes whose words match it fail.
echo "$*" >> "$GH_LOG"
[[ "$1 $2" == "release view" ]] && exit 1  # no such release yet
[[ -n "${FAIL:-}" && "$1" == release ]] && grep -qE -- "$FAIL" <<< "$*" && { echo "HTTP 502" >&2; exit 1; }
exit 0
STUB
chmod +x "$work/bin/gh"
printf '# nothing held (test)\n' > "$work/hold"
export PATH="$work/bin:$PATH" PUBLICATION_HOLD_FILE="$work/hold"
nas="$work/nas" merge="$work/nas/data_managers/data.manager.merge"
mkdir -p "$merge" "$nas/data_raw/births" "$nas/data_raw/movement"
for i in 1 2 3 4 5; do
  for m in syphilis surveillance census; do echo "fixture $i" > "$merge/$m.manager_section$i.rdata"; done
done
echo fixture > "$nas/data_managers/surveillance.manager.rdata"
echo fixture > "$nas/data_managers/stratification_analysis_results_county_based.rdata"
echo fixture > "$nas/data_raw/births/a.txt"; echo fixture > "$nas/data_raw/movement/b.txt"

upload() {  # <name> <what fails> <script> [tag]   -> status, $work/<name>.out, $work/<name>.log
  export GH_LOG="$work/$1.log"; : > "$GH_LOG"
  FAIL=$2 Rscript "scripts/$3" "$nas" ${4:+"$4"} > "$work/$1.out" 2>&1; status=$?
}
touches_latest='^release (create|upload|delete|edit) [a-z-]+-latest'

# Raw data goes up one file at a time, so part of it can fail.
upload raw-part '^release upload .*movement' upload_raw_data.R v2027.01.05
check "raw data, one file fails: stops with an error" test "$status" -ne 0
check "  the default is not touched" lacks "$work/raw-part.log" "$touches_latest"
check "  the other files were still tried" has "$work/raw-part.log" "data-raw-births.tar.gz"
check "  it names the file that failed" has "$work/raw-part.out" "  data-raw-movement.tar.gz"
check "  how to finish: run it again under a new tag" has "$work/raw-part.out" "Rscript scripts/upload_raw_data.R $nas v2027.01.05.2"
check "  and delete the incomplete release" has "$work/raw-part.out" "gh release delete data-raw-v2027.01.05 --repo CIPHER-Epi/jheem-data"
upload raw-latest '^release create data-raw-latest' upload_raw_data.R v2027.01.05
check "raw data, the default can't be made: stops with an error and how to finish" \
  test "$status" -ne 0 -a "$(grep -c 'v2027.01.05.2$' "$work/raw-latest.out")" -eq 1
upload raw-ok '' upload_raw_data.R v2027.01.05
check "raw data, nothing fails: the default is moved, last" test "$status" -eq 0 -a \
  "$(grep -E '^release (create|upload|delete)' "$work/raw-ok.log" | tail -n 1 | cut -d' ' -f1-3)" = "release create data-raw-latest"
upload raw-again '' upload_raw_data.R v2027.01.05.2
check "  and the tag it suggests is accepted" test "$status" -eq 0

upload deps-latest '^release create data-managers-latest' upload_manager_deps.R v2027.01.05
check "dependencies, the default can't be made: stops with an error and how to finish" \
  test "$status" -ne 0 -a "$(grep -c 'v2027.01.05.2$' "$work/deps-latest.out")" -eq 1

# The others send all their files with the dated release, which exists only if all arrived.
for entry in "upload_manager_deps.R data-managers" "upload_sections.R syphilis-sections" \
             "upload_hiv_sections.R hiv-sections" "upload_census_sections.R census-sections"; do
  read -r script stem <<< "$entry"
  upload "$stem" "^release create $stem-v" "$script"
  check "$script, the dated release fails: stops with an error, the default is not touched" \
    bash -c "[[ $status -ne 0 ]] && grep -qE '^release create $stem-v' '$work/$stem.log' && ! grep -qE '$touches_latest' '$work/$stem.log'"
  upload "$stem-ok" '' "$script"
  check "  and with nothing failing, the default is moved" bash -c "[[ $status -eq 0 ]] && grep -qE '^release create $stem-latest' '$work/$stem-ok.log'"
done

if (( failures )); then echo "$failures upload failure check(s) failed"; exit 1; fi
echo "Upload failure checks passed"
