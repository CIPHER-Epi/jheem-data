# Fabricated merge output for the log-safety tests: made-up totals and reconciliation
# rows in the shapes the HIV merge prints (data_processing/hiv.surveillance.manager/
# add.oakland.tga.migration.values.R), on stdout, on stderr, as an R warning, and, with
# "failure", in the error that stops it. No real data. Every value is listed in
# canaries.txt: none of them may reach a job log, annotation, summary or artifact.
# Usage: Rscript tests/import/fixtures/canary_merge.R <success|failure> <output-dir>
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
if (identical(outcome, "failure")) {
  stop("reconciliation failed: county 99902 itemized 8675309 vs marginal 8675310 (total 27182818)")
}
dir.create(out, showWarnings = FALSE, recursive = TRUE)
writeLines("fixture manager", file.path(out, "fixture.manager.rdata"))
cat("merge finished\n")
