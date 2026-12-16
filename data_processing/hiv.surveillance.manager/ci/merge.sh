#!/usr/bin/env bash
# Merge the HIV surveillance sections. A step of the shared manager build
# (.github/workflows/manager-build.yml), which sets SECTION_DIR, CACHED_DIR and
# WRITE_SHARED_OUTPUT=false and measures this process.
set -euo pipefail
# Both census reads use the census inputs.sh verified (census.manager.rdata or
# full.census.manager.rdata, by its release), only while its bytes are the ones verified, and
# only once it is checked to be the Full Census Manager (in its own R process, before the merge).
CENSUS_FILE="$GITHUB_WORKSPACE/${CENSUS_INPUT_FILE:?inputs.sh names no verified census}"
[[ "$CENSUS_INPUT_FILE" =~ ^_ci_inputs/census/(full\.)?census\.manager\.rdata$ ]] \
  || { echo "Unexpected census input file: $CENSUS_INPUT_FILE"; exit 1; }
[[ "$(sha256sum "$CENSUS_FILE" | cut -d' ' -f1)" == "${CENSUS_INPUT_SHA256:?inputs.sh names no census digest}" ]] \
  || { echo "The census input $CENSUS_INPUT_FILE is not the file inputs.sh verified"; exit 1; }
Rscript data_processing/hiv.surveillance.manager/ci/check_census_input.R "$CENSUS_FILE"
export CENSUS_MANAGER_CACHE_FILE="$CENSUS_FILE"
export CENSUS_MANAGER_SHARED_FILE="$CENSUS_FILE"
export COUNTY_TO_COUNTY_DIR="$GITHUB_WORKSPACE/_ci_inputs/raw/data_raw/movement/county.to.county"
exec Rscript -e '
  library(jheem2)
  library(locations)
  library(dplyr)
  library(readxl)
  library(stringr)
  library(tidyr)
  source("data_processing/hiv.surveillance.manager/hiv.surveillance.processing.for.merging/hiv.surveillance.manager.merge.R")
  writeLines(capture.output(sessionInfo()), "_ci_outputs/session_info.txt")
'
