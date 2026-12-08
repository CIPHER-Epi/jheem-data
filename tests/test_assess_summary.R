# census/check_inputs.R and census/assess.R end to end on a synthetic build: exit
# status, verdict and summary, and that no data value reaches the summary or the log.
source("tests/helpers.R")

rscript <- file.path(R.home("bin"), "Rscript")
run <- function(...) {
  output <- suppressWarnings(system2(rscript, c(...), stdout = TRUE, stderr = TRUE))
  list(status = attr(output, "status") %||% 0L, output = output)
}

setup_build <- function(candidate) {
  dir <- tempfile("census-build-")
  write_reference(dir)
  work <- file.path(dir, "work")
  dir.create(work)
  for (role in c("expected", "baseline")) {
    reference <- if (role == "expected") nov5 else nov4
    report <- compare_managers(reference, candidate)
    report$reproduction$candidate_sha256 <- strrep("c", 64)
    write_report(report, file.path(work, sprintf("report-%s.json", role)))
  }
  writeLines(c("\tElapsed (wall clock) time (h:mm:ss or m:ss): 1:35.00",
               "\tMaximum resident set size (kbytes): 9900000"), file.path(work, "merge-time.txt"))
  writeLines(c("runner_image=ubuntu24 test", "r_version=4.4.2", "cran_snapshot=2026-10-27",
               "jheem2_repository=CIPHER-Epi/jheem2", sprintf("jheem2_commit=%s", strrep("2", 40)),
               "jheem2_version=1.12.3.9000"), file.path(work, "environment.txt"))
  dir
}
assess <- function(dir) {
  run("census/assess.R", file.path(dir, "comparisons.json"), file.path(dir, "manifest.tsv"),
      file.path(dir, "work"), file.path(dir, "summary.md"))
}

# Reproduced.
dir <- setup_build(nov5)
checked <- run("census/check_inputs.R", file.path(dir, "manifest.tsv"), file.path(dir, "inputs"),
               file.path(dir, "work", "inputs.tsv"))
stopifnot(checked$status == 0L, any(grepl("All 5 inputs match", checked$output)))
result <- assess(dir)
summary <- readLines(file.path(dir, "summary.md"))
stopifnot(
  result$status == 0L,
  any(grepl("Verdict: reproduced", result$output, fixed = TRUE)),
  summary[[1]] == "## Census build: Reproduced",
  any(grepl("5 of 5 files match", summary, fixed = TRUE)),
  any(grepl("SHIELD consumer check | ⏳ **pending**", summary, fixed = TRUE)),
  any(grepl("All observed, and nothing else:", summary, fixed = TRUE)),
  sum(grepl("^\\| (Every array compared|No changed cells|Stored data identical|Verified metadata equivalent) \\|.*\u2705 \\|$", summary)) == 4L,
  any(grepl("Review item: structural difference from synthetic-baseline | \U0001f50e known", summary, fixed = TRUE)),
  any(grepl("95 s, 9.44 GiB maximum resident", summary, fixed = TRUE)),
  !any(grepl(SENTINEL, c(summary, result$output), fixed = TRUE))
)

# A changed cell: not reproduced, exit 1, and the change is described by count only.
changed <- make_manager(death_years = "2010", details = "details, Nov 5", url = "url, Nov 5",
                        population_change = 1)
dir <- setup_build(changed)
invisible(run("census/check_inputs.R", file.path(dir, "manifest.tsv"), file.path(dir, "inputs"),
              file.path(dir, "work", "inputs.tsv")))
result <- assess(dir)
summary <- readLines(file.path(dir, "summary.md"))
stopifnot(
  result$status == 1L,
  summary[[1]] == "## Census build: Not reproduced",
  any(grepl("Failure of reproduction", summary, fixed = TRUE)),
  any(grepl("**Observed but not expected:**", summary, fixed = TRUE)),
  any(grepl("population > estimate > census > census > year__location (changed cells: 1", summary, fixed = TRUE)),
  any(grepl("| No changed cells | 1 changed cells of 5 compared; 1 arrays differ | \u274c |", summary, fixed = TRUE)),
  !any(grepl(SENTINEL, c(summary, result$output), fixed = TRUE))
)

# Inputs that differ, and a comparison that never ran: still a summary, and exit 1.
dir <- setup_build(nov5)
writeLines("changed", file.path(dir, "inputs", "expected", "census.manager.rdata"))
checked <- run("census/check_inputs.R", file.path(dir, "manifest.tsv"), file.path(dir, "inputs"),
               file.path(dir, "work", "inputs.tsv"))
stopifnot(checked$status == 1L)
invisible(file.remove(file.path(dir, "work", "report-baseline.json")))
result <- assess(dir)
summary <- readLines(file.path(dir, "summary.md"))
stopifnot(result$status == 1L, summary[[1]] == "## Census build: Inputs differ",
          any(grepl("4 of 5 files match", summary, fixed = TRUE)),
          any(grepl("comparison did not complete", summary, fixed = TRUE)))

cat("Census assessment summary checks passed\n")
