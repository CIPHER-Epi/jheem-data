# census/merge.R: which files it loads, under which names, in which import order, and
# what it writes. jheem2's loader and save() are replaced by recorders.

run_merge <- function(args) {
  calls <- new.env()
  calls$loads <- list()
  calls$imports <- character()
  calls$saves <- list()
  scope <- new.env(parent = globalenv())
  scope$commandArgs <- function(trailingOnly = FALSE) args
  scope$library <- function(...) invisible(NULL)
  scope$cat <- function(...) invisible(NULL)
  scope$load.data.manager <- function(name, file) {
    calls$loads[[length(calls$loads) + 1L]] <- c(name = name, file = file)
    manager <- new.env()
    manager$name <- name
    manager$import.data <- function(other) {
      calls$imports <- c(calls$imports, sprintf("%s <- %s", name, other$name))
      invisible(NULL)
    }
    manager
  }
  scope$save <- function(..., file) {
    calls$saves[[length(calls$saves) + 1L]] <- list(objects = as.character(substitute(list(...)))[-1],
                                                    file = file)
    invisible(NULL)
  }
  error <- tryCatch({ sys.source("census/merge.R", envir = scope); NULL },
                    error = function(e) conditionMessage(e))
  list(calls = calls, error = error, scope = scope)
}

sections <- tempfile("sections-")
dir.create(sections)
files <- file.path(sections, paste0("census.manager_section", 1:3, ".rdata"))
output <- file.path(tempfile("candidate-"), "census.manager.rdata")

# Missing sections are named, nothing is loaded.
invisible(file.create(files[1:2]))
result <- run_merge(c(sections, output))
stopifnot(grepl("census.manager_section3.rdata", result$error, fixed = TRUE),
          length(result$calls$loads) == 0L)

# The merge: section 1 loaded as census.manager, sections 2 then 3 imported into it,
# and only the merged manager saved, once, to the named output.
invisible(file.create(files[[3]]))
result <- run_merge(c(sections, output))
stopifnot(is.null(result$error))
loads <- do.call(rbind, result$calls$loads)
stopifnot(
  identical(unname(loads[, "name"]),
            c("census.manager", "census.manager_section2", "census.manager_section3")),
  identical(unname(loads[, "file"]), files),
  identical(result$calls$imports, c("census.manager <- census.manager_section2",
                                    "census.manager <- census.manager_section3")),
  length(result$calls$saves) == 1L,
  identical(result$calls$saves[[1]]$objects, "census.manager"),
  identical(result$calls$saves[[1]]$file, output),
  identical(result$scope$census.manager$name, "census.manager")
)

# An existing output is never overwritten.
invisible(file.create(existing <- tempfile(fileext = ".rdata")))
result <- run_merge(c(sections, existing))
stopifnot(grepl("overwrite", result$error, fixed = TRUE), length(result$calls$saves) == 0L)

# Wrong usage.
stopifnot(grepl("Usage", run_merge(sections)$error, fixed = TRUE))

cat("Census merge contract passed\n")
