#!/usr/bin/env bash
# Merge the census sections, then make the smaller census from the result. A step of the
# shared manager build (.github/workflows/manager-build.yml), which sets SECTION_DIR,
# CACHED_DIR and WRITE_SHARED_OUTPUT=false and measures it. Writes to CACHED_DIR:
#   full.census.manager.rdata      the Full Census Manager (everything merged)
#   census.manager.rdata           the smaller Census Manager, made from that file
#   census.manager.lineage.json    both files' SHA-256, linking them
# Two R processes, one after the other, so the merge's memory is released before the
# smaller file is made.
set -euo pipefail
Rscript -e '
  library(jheem2)
  source("data_processing/census.manager/census.processing.for.merging/census.manager.merge.R")
  writeLines(capture.output(sessionInfo()), "_ci_outputs/session_info.txt")
'
mv "$CACHED_DIR/census.manager.rdata" "$CACHED_DIR/full.census.manager.rdata"
exec Rscript data_processing/census.manager/make_census_pair.R \
  "$CACHED_DIR/full.census.manager.rdata" "$CACHED_DIR/census.manager.rdata"
