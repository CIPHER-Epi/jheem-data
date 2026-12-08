# Merge the three census sections into the census manager.
# Usage (from the repository root): Rscript census/merge.R <sections-dir> <output.rdata>
#
# The same loads, imports and save as census.manager.merge.R in tfojo1/jheem_analyses
# (data_processing/census.manager/census.processing.for.merging/, at e843a223, the
# commit that built census-manager-v2026.11.05), without its shared-drive paths:
# inputs and output are named on the command line, and nothing else is written.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L) {
  stop("Usage: Rscript census/merge.R <sections-dir> <output.rdata>")
}
section.files <- file.path(args[[1]], paste0("census.manager_section", 1:3, ".rdata"))
output <- args[[2]]
missing <- section.files[!file.exists(section.files)]
if (length(missing)) {
  stop("Missing census section file(s): ", paste(basename(missing), collapse = ", "))
}
if (file.exists(output)) stop("Refusing to overwrite an existing output file")

library(jheem2)

# The merged manager is section 1, so it carries section 1's name.
section1 <- load.data.manager(name = "census.manager", file = section.files[[1]])
section2 <- load.data.manager(name = "census.manager_section2", file = section.files[[2]])
section3 <- load.data.manager(name = "census.manager_section3", file = section.files[[3]])

section1$import.data(section2)
section1$import.data(section3)

census.manager <- section1
save(census.manager, file = output)
cat("Merged 3 census sections\n")
