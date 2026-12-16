# Make the smaller Census Manager from a Full Census Manager file, in a process of its
# own, so the merge's memory is released first. Checks the pair and records both digests.
# Usage (from the repository root):
#   Rscript data_processing/census.manager/make_census_pair.R <full.rdata> <smaller.rdata>
# Writes <smaller.rdata> and, next to it, <smaller>.lineage.json.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L) stop("Usage: make_census_pair.R <full.rdata> <smaller.rdata>")
if (file.exists(args[[2]])) stop("Refusing to overwrite an existing output file")

library(jheem2)
source("data_processing/census.manager/census.manager.products.R")
full <- load.data.manager(name = "census.manager", file = args[[1]])
save.smaller.census.manager(full, full.file = args[[1]], smaller.file = args[[2]])
