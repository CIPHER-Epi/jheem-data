#!/usr/bin/env bash
# HIV build inputs beyond the sections and the baseline: county-to-county movement from
# the raw data, the Full Census Manager, and a syphilis manager release for the consumer
# check (SYPHILIS_CONSUMER_RELEASE: the promoted syphilis manager by default). A step of the
# shared manager build (.github/workflows/manager-build.yml), run from the repository root.
# The census: with a blank census input (the default), the release declared in the file
# config.sh names (CENSUS_DECLARATION, exported by the shared build); otherwise the input.
# Either is a dated release or full-census-manager-latest, the promoted full census, which is
# read as the dated release it was promoted from; the record names both.
# census-manager-latest, the smaller census, is refused before any release is looked up. A
# census-manager-* release gives census.manager.rdata (the full manager in releases made
# before there were two files); a full-census-manager-* release gives
# full.census.manager.rdata. Each is read from its host
# and verified like every input (scripts/ci/manager_build.sh). merge.sh reads that file, and
# only it (CENSUS_INPUT_FILE, CENSUS_INPUT_SHA256), once it is checked to be the Full Census
# Manager (check_census_input.R; run there, where the merge's memory cap and swap apply).
set -euo pipefail
source scripts/ci/manager_build.sh
[[ "$RAW_RELEASE" =~ ^data-raw-[a-zA-Z0-9._-]+$ ]]
# Before any lookup: which census, or stop
select_census_release "${CENSUS_RELEASE:-}" "${CENSUS_DECLARATION:?config.sh names no census declaration}" || exit 1
CENSUS_EXACT=$(exact_census_release "$CENSUS_RELEASE") || exit 1
CENSUS_ASSET=$(census_asset "$CENSUS_EXACT")
CENSUS_FILE=_ci_inputs/census/$CENSUS_ASSET
SYPHILIS_TAG="${SYPHILIS_CONSUMER_RELEASE:-syphilis-manager-latest}"
[[ "$SYPHILIS_TAG" =~ ^syphilis-manager-[a-zA-Z0-9._-]+$ ]]
# Each alias is resolved once, to the dated release it names, and that release is what is
# downloaded and recorded (review 12-22, #7): a promotion during the build can't give the
# recorded tag and the bytes different dates.
RAW_EXACT=$(dated_release "$RAW_RELEASE" "Points to")
[[ "$RAW_EXACT" =~ ^data-raw-v[0-9][0-9.]*$ ]] || { echo "$RAW_RELEASE names no dated raw data release"; exit 1; }
# The syphilis manager's source registry is used by the adult-population import.
SYPHILIS=$(dated_release "$SYPHILIS_TAG" "Promoted from")
[[ "$SYPHILIS" =~ ^syphilis-manager-v[0-9][0-9.]*$ ]] || { echo "$SYPHILIS_TAG names no dated syphilis manager release"; exit 1; }

download_verified "$RAW_EXACT" data-raw-movement.tar.gz _ci_inputs/raw
tar -xzf _ci_inputs/raw/data-raw-movement.tar.gz -C _ci_inputs/raw \
  --no-same-owner --no-same-permissions \
  data_raw/movement/county.to.county
download_verified "$CENSUS_EXACT" "$CENSUS_ASSET" _ci_inputs/census
CENSUS_SHA256=$(sha256sum "$CENSUS_FILE" | cut -d' ' -f1)
{ echo "CENSUS_INPUT_FILE=$CENSUS_FILE"; echo "CENSUS_INPUT_SHA256=$CENSUS_SHA256"; } >> "$GITHUB_ENV"
download_verified "$SYPHILIS" syphilis.manager.rdata _ci_inputs/consumer

record_input raw_data_release "$RAW_RELEASE"
record_input raw_data_exact "$RAW_EXACT"
record_input census_release "$CENSUS_RELEASE"
record_input census_release_source "$CENSUS_RELEASE_SOURCE"
record_input census_asset "$CENSUS_ASSET"
record_input census_exact "$CENSUS_EXACT"
record_input syphilis_consumer_release "$SYPHILIS"
record_digests _ci_inputs/raw/data-raw-movement.tar.gz "$CENSUS_FILE" \
  _ci_inputs/consumer/syphilis.manager.rdata

digest12() { sha256sum "$1" | cut -c1-12; }
build_info_row "Raw data" "\`$RAW_RELEASE\`" \
  "\`${RAW_EXACT:-unknown}\`, movement \`$(digest12 _ci_inputs/raw/data-raw-movement.tar.gz)\`"
build_info_row "Census" "\`$CENSUS_RELEASE\` ($CENSUS_RELEASE_SOURCE)" \
  "\`${CENSUS_EXACT:-unknown}\`, \`$CENSUS_ASSET\` \`$(digest12 "$CENSUS_FILE")\`"
build_info_row "Consumer check syphilis" "\`$SYPHILIS_TAG\`" "\`$SYPHILIS\`"
