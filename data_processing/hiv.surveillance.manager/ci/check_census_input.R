# Checks that the HIV build's census input is the Full Census Manager, with the tables and
# years the HIV merge's two census reads use (hiv.surveillance.processing.for.merging/
# updated.data.aggregation.jheem.R). Run by merge.sh, in its own R process before the merge,
# on the file inputs.sh verified. The smaller census manager lacks the 2020-2025 single-year
# age tables and is refused, whatever release or file name it came under.
# Each required table must also have exactly the dimensions its name lists (year__location:
# year and location, each once, none missing or extra), because the merge reads them by name
# (as.data.frame.table's year and location columns; pull() on year and age); the order is not
# required. Years are looked up by the exact name "year" ($ would match "year_old").
# The tables and checks are those the merge itself uses (data_processing/census.manager/
# full_census_reads.R); this reads only the given file and needs no other checkout.
# Prints only table names, dimension names, years and counts (no data values).
# Usage: Rscript data_processing/hiv.surveillance.manager/ci/check_census_input.R <census file>

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 1L || !file.exists(args[[1]])) stop("Usage: check_census_input.R <existing census file>")
suppressPackageStartupMessages(library(jheem2))
source("data_processing/census.manager/full_census_reads.R")

# The three tables required: the Full Census Manager's markers and the tables the merge reads.
REQUIRED.TABLES <- unique(rbind(FULL.CENSUS.MARKERS, HIV.MERGE.CENSUS.TABLES))

manager <- load.data.manager(file = args[[1]], set.as.default = FALSE)
label <- basename(args[[1]])
require.full.census.manager(manager, label)
require.census.tables(manager, REQUIRED.TABLES, label, purpose = "the tables the HIV merge reads as required")
cat(sprintf("Census input %s: the Full Census Manager, with the %d required tables, each with exactly its dimensions and years\n",
            label, nrow(REQUIRED.TABLES)))
