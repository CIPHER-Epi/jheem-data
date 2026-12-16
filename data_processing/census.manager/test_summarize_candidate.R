# The census review summary with and without consumer reports (a build without application
# source has none). Run from the repository root with Rscript.
script <- normalizePath("data_processing/census.manager/summarize_candidate.R", mustWork = TRUE)
active <- list(passed = TRUE, n_checks = 2L, n_failed = 0L, failures = list(), warnings = list(), notices = list(),
               value_delta = list(arrays_compared = 1L, arrays_with_differences = 0L, changed_overlap_cells = 0L,
                                  changes = list()),
               reproduction = list(data_identical = TRUE, metadata_matches = list(details = TRUE),
                                   candidate_sha256 = strrep("a", 64), baseline_sha256 = strrep("b", 64)))
consumer <- function(passed) list(consumer = "SHIELD", location = "C.12580", passed = passed,
                                  syphilis = list(tag = "syphilis-manager-v2026.10.09"),
                                  checks = list(list(name = "SHIELD engine builds", passed = passed)))
summarize <- function(active, baseline = NULL, candidate = NULL) {
    dir <- tempfile("summarize-candidate-"); dir.create(dir)
    write <- function(x, name) if (!is.null(x)) jsonlite::write_json(x, file.path(dir, name), auto_unbox = TRUE)
    write(active, "active_baseline_report.json")
    write(baseline, "consumer_baseline_report.json"); write(candidate, "consumer_candidate_report.json")
    status <- system2("Rscript", c(shQuote(script), shQuote(dir), "census-manager-v2026.11.04"), stdout = FALSE, stderr = FALSE)
    list(status = status, build = if (file.exists(file.path(dir, "build_status.json")))
        jsonlite::read_json(file.path(dir, "build_status.json")),
         text = if (file.exists(file.path(dir, "CANDIDATE.md"))) readLines(file.path(dir, "CANDIDATE.md")))
}
checked <- summarize(active, consumer(TRUE), consumer(TRUE))
stopifnot(checked$status == 0, identical(checked$build$consumer_check, "local"),
          isTRUE(checked$build$consumer_check_passed), identical(checked$build$needs_review, FALSE))
broken <- summarize(active, consumer(TRUE), consumer(FALSE))
stopifnot(isTRUE(broken$build$needs_review), identical(broken$build$consumer_check_passed, FALSE))
# No application source: pending. SHIELD is checked after the release, and Promote Census
# Manager requires that result, so it isn't a reason for review here; removals still are.
pending <- summarize(active)
stopifnot(pending$status == 0, identical(pending$build$consumer_check, "pending"),
          is.null(pending$build$consumer_check_passed), identical(pending$build$needs_review, FALSE),
          any(grepl("SHIELD consumer check: run after this build", pending$text, fixed = TRUE)))
removes <- summarize(utils::modifyList(active, list(passed = FALSE, n_failed = 1L,
                                                    failures = list(list(message = "a table is gone")))))
stopifnot(isTRUE(removes$build$needs_review), any(grepl("**Needs review:** 1 structural check", removes$text, fixed = TRUE)))
# A failed control still stops the summary; one report alone is an error.
stopifnot(summarize(active, consumer(FALSE), consumer(TRUE))$status != 0,
          summarize(active, consumer(TRUE))$status != 0)
cat("Census candidate summary tests passed\n")
