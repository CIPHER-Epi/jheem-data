# What the shared manager build (.github/workflows/manager-build.yml) needs to know
# about the HIV surveillance manager. The steps that differ by manager are inputs.sh,
# merge.sh and consumers.sh, next to this file.

MANAGER_NAME="HIV Surveillance Manager"
MANAGER_FILE="surveillance.manager.rdata"
# Releases: hiv-surveillance-manager-vYYYY.MM.DD, promoted to hiv-surveillance-manager-latest
RELEASE_STEM="hiv-surveillance-manager"
# A baseline is a built manager or a recorded baseline snapshot
BASELINE_PATTERN='^hiv-surveillance-(manager-v|baseline-)[0-9][0-9.]*$'
SECTIONS_STEM="hiv-sections"
SECTION_FILES="surveillance.manager_section1.rdata surveillance.manager_section2.rdata surveillance.manager_section3.rdata surveillance.manager_section4.rdata surveillance.manager_section5.rdata"
R_PACKAGES="jsonlite digest httr2 readxl dplyr stringr tidyr purrr haven tidyverse"
# The census release the build reads when its census input is blank (see ci/inputs.sh)
CENSUS_DECLARATION="data_processing/census.manager/FULL_CENSUS_RELEASE"
# The raw data and the syphilis manager this build reads are still published in
# tfojo1/jheem_analyses, where syphilis is built until it moves: read them there (their latest
# aliases too), with the digests GitHub publishes. Delete this line when syphilis moves here.
SHARED_INPUTS_REPO="tfojo1/jheem_analyses"
CHECKS="data_processing/hiv.surveillance.manager/test_merge_paths.R data_processing/hiv.surveillance.manager/ci/test_check_census_input.R data_processing/census.manager/test_full_census_reads.R data_processing/validation/test_manager_value_delta.R data_processing/validation/test_manager_reproduction.R data_processing/hiv.surveillance.manager/test_summarize_candidate.R data_processing/validation/test_marginal_consistency.R"
PROMOTE_WORKFLOW="Promote HIV Surveillance Manager"
NEEDS_REVIEW_TEXT="this build removes structure present in the promoted manager."
