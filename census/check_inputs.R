# Record the downloaded inputs' digests and check them against the manifest.
# Usage (from the repository root):
#   Rscript census/check_inputs.R <manifest.tsv> <inputs-dir> <inputs.tsv>
# <inputs-dir> is what scripts/fetch-census-reference.sh wrote (sections/, baseline/,
# expected/). That script verifies each download; this records the digests for the
# summary and also fails on any missing or extra file. Exits 1 unless all match.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 3L) {
  stop("Usage: Rscript census/check_inputs.R <manifest.tsv> <inputs-dir> <inputs.tsv>")
}
source("census/assessment.R")

inputs <- check_inputs(read_manifest(args[[1]]), args[[2]])
write.table(inputs, args[[3]], sep = "\t", quote = FALSE, row.names = FALSE)
for (i in seq_len(nrow(inputs))) {
  cat(sprintf("%-4s %-28s %s/%s %s\n", if (inputs$ok[[i]]) "ok" else "FAIL",
              inputs$release[[i]], inputs$role[[i]], inputs$file[[i]],
              if (is.na(inputs$sha256[[i]])) "missing" else inputs$sha256[[i]]))
}
if (!all(inputs$ok)) {
  cat("The inputs are not those in the manifest\n")
  quit(save = "no", status = 1L)
}
cat(sprintf("All %d inputs match the manifest\n", nrow(inputs)))
