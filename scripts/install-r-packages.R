# Install the census build's R packages: the CRAN packages that locations,
# distributions and jheem2 declare (and jsonlite and digest for validation/ and
# census/), from one dated CRAN snapshot; then those three packages from their pinned
# checkouts, in dependency order.
# Usage: Rscript scripts/install-r-packages.R <checkouts-dir> <cran-snapshot-url>

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 2L) {
  stop("Usage: Rscript scripts/install-r-packages.R <checkouts-dir> <cran-snapshot-url>")
}
checkouts <- args[[1]]
repo <- args[[2]]
if (!grepl("/[0-9]{4}-[0-9]{2}-[0-9]{2}$", repo)) stop("The CRAN repository must be a dated snapshot")

local <- c("locations", "distributions", "jheem2")
declared <- unlist(lapply(local, function(package) {
  description <- read.dcf(file.path(checkouts, package, "DESCRIPTION"),
                          fields = c("Depends", "Imports", "LinkingTo"))
  trimws(sub("\\(.*$", "", unlist(strsplit(na.omit(description[1, ]), ","))))
}))
base <- rownames(installed.packages(priority = "base"))
cran <- setdiff(unique(c(declared, "jsonlite", "digest")), c(local, base, "R", ""))
cat("CRAN packages (with their dependencies) from ", repo, ": ", paste(sort(cran), collapse = ", "), "\n", sep = "")

options(Ncpus = max(1L, parallel::detectCores()))
install.packages(cran, repos = c(CRAN = repo))
for (package in local) {
  status <- system2(file.path(R.home("bin"), "R"),
                    c("CMD", "INSTALL", shQuote(file.path(checkouts, package))))
  if (status != 0L) stop("Installing ", package, " failed")
}

needed <- c(local, cran)
missing <- needed[!vapply(needed, requireNamespace, logical(1), quietly = TRUE)]
if (length(missing)) stop("Missing packages: ", paste(missing, collapse = ", "))
for (package in local) library(package, character.only = TRUE)
print(sessionInfo())
