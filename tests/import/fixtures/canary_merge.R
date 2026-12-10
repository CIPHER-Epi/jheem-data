# Fabricated merge output for the log-safety tests: made-up totals and reconciliation
# rows in the shapes the HIV merge prints (data_processing/hiv.surveillance.manager/
# add.oakland.tga.migration.values.R), on stdout, on stderr, as an R warning, and, with
# "failure", in the error that stops it. No real data. Every value is listed in
# canaries.txt: none of them may reach a job log, annotation, summary or artifact.
# Outcomes: success; failure (a check stops it, quoting made-up totals); missing-object and
# missing-file (R errors that quote made-up data labels, raised in a function whose name
# is a made-up label, so R's Calls line quotes it too).
# Usage: Rscript tests/import/fixtures/canary_merge.R <outcome> <output-dir>
args <- commandArgs(TRUE)
outcome <- args[[1]]; out <- args[[2]]
cat("Area counties: 99901, 99902 (CANARY-COUNTY)\n")
cat("Window 2005.2009 (sheets: Canary)\n")
cat("  immigration (incl. abroad): 7314159\n")
cat("  emigration  (domestic):     8675309\n")
cat("  internal moves (excluded):  27182818\n")
cat("  reconciliation (itemized vs marginal inbound, per county):\n")
cat(" county itemized marginal pct_diff\n")
cat("  99901  7314159  7314159        0\n")
cat("  99902  8675309  8675310   0.0001\n")
message("put data for CANARY-COUNTY: total 16180339")
message("Warning: CANARY-COUNTY total 27182818 exceeds its marginal")
message("Error in check.totals(x) : CANARY-COUNTY total 16180339 in a message, not the error")
warning("CANARY-COUNTY reconciliation off by 8675309")
cat("Canaryville County: source CANARY-SOURCE, 7314159 people\n")
merge_canaryville <- function(outcome) {
  if (identical(outcome, "failure"))
    stop("reconciliation failed: county 99902 itemized 8675309 vs marginal 8675310 (total 27182818)")
  if (identical(outcome, "missing-object")) print(get("canaryville_total"))
  if (identical(outcome, "missing-file")) readLines(file.path("data_raw", "Canaryville", "CANARY-SOURCE.csv"))
}
merge_canaryville(outcome)
dir.create(out, showWarnings = FALSE, recursive = TRUE)
writeLines("fixture manager", file.path(out, "fixture.manager.rdata"))
cat("merge finished\n")
