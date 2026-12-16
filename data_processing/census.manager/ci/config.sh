# What the shared manager build (.github/workflows/manager-build.yml) needs to know
# about the census manager. The steps that differ by manager are inputs.sh, merge.sh
# and consumers.sh, next to this file.

# The build makes the Full Census Manager, and from it the smaller Census Manager. The full
# one is the build's product: it is compared with the previous full census, and reviewed.
MANAGER_NAME="Full Census Manager"
MANAGER_FILE="full.census.manager.rdata"
# Releases: full-census-manager-vYYYY.MM.DD and, with the same date, census-manager-vYYYY.MM.DD
# (the smaller file). Promoted together to full-census-manager-latest and census-manager-latest.
RELEASE_STEM="full-census-manager"
PAIRED_STEM="census-manager"
PAIRED_FILE="census.manager.rdata"
# A baseline must be a full census: a full-census-manager-v* release, or a census-manager-v*
# release from before there were two files (only those .github/historical-inputs.tsv lists).
BASELINE_PATTERN='^(full-)?census-manager-v[0-9][0-9.]*$'
SECTIONS_STEM="census-sections"
SECTION_FILES="census.manager_section1.rdata census.manager_section2.rdata census.manager_section3.rdata"
R_PACKAGES="jsonlite digest httr2 openssl filelock ggplot2 reshape2 rlang logitnorm deSolve Rcpp RcppArmadillo mvtnorm tmvtnorm plotly dplyr"
CHECKS="data_processing/census.manager/test_merge_paths.R data_processing/census.manager/test_summarize_candidate.R data_processing/census.manager/test_census_products.R data_processing/validation/test_manager_value_delta.R data_processing/validation/test_manager_reproduction.R"
PROMOTE_WORKFLOW="Promote Census Manager"
NEEDS_REVIEW_TEXT="this build removes structure present in the baseline census."
