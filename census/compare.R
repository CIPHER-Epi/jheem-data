# Compare a candidate census manager with a published reference manager.
# Usage (from the repository root):
#   Rscript census/compare.R <reference.rdata> <candidate.rdata> <report.json>
#
# The report records the structural comparison (the reference's outcomes, sources,
# ontologies, stratifications and dimension values), the value comparison of every
# shared array, and the comparison of the stored data and verified metadata fields
# (validation/). It is assessed against the expected outcome by census/assess.R.
# Only counts are printed; the report itself stays with the build.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 3L) {
  stop("Usage: Rscript census/compare.R <reference.rdata> <candidate.rdata> <report.json>")
}
if (!all(file.exists(args[1:2]))) stop("Reference and candidate files must exist")

library(jheem2)
for (file in c("manager_spec_tools.R", "manager_value_delta.R", "manager_reproduction.R",
               "compare_managers.R")) {
  source(file.path("validation", file))
}

reference <- load.data.manager(file = args[[1]])
candidate <- load.data.manager(file = args[[2]])
report <- compare_managers(reference, candidate)
report$reproduction$reference_sha256 <- digest::digest(file = args[[1]], algo = "sha256")
report$reproduction$candidate_sha256 <- digest::digest(file = args[[2]], algo = "sha256")
write_report(report, args[[3]])

cat(sprintf("Structural checks: %d, failures: %d, warnings: %d, notices: %d\n",
            report$n_checks, report$n_failed, length(report$warnings),
            length(report$notices)))
cat(sprintf("Arrays compared: %d (%.0f cells at shared coordinates); arrays that differ: %d; changed cells: %d\n",
            report$value_delta$arrays_compared, report$value_delta$cells_compared,
            report$value_delta$arrays_with_differences,
            report$value_delta$changed_overlap_cells))
cat(sprintf("Data identical: %s; verified metadata fields that match: %d of %d\n",
            report$reproduction$data_identical,
            sum(unlist(report$reproduction$metadata_matches)),
            length(report$reproduction$metadata_matches)))
