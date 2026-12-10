# Fabricated comparison output for the log-safety tests: a JSON report of counts only (as
# validate_candidate.R writes), and made-up values printed on stdout and stderr.
# Usage: Rscript tests/import/fixtures/canary_compare.R <report.json>
cat("Structural comparison: 3 checks, 0 failures; CANARY-COUNTY worst row 7314159 vs 8675309\n")
message("Warning: replacing CANARY-COUNTY value 16180339")
writeLines('{"n_checks": 3, "n_failed": 0, "warnings": [], "notices": [], "value_delta": {"arrays_compared": 2, "arrays_with_differences": 1, "changed_overlap_cells": 5}}',
           commandArgs(TRUE)[[1]])
