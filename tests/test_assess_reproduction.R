# validation/assess_reproduction.R: when a candidate counts as reproducing a reference
# release (manager-build.yml's reference_release_tag). Synthetic managers; no jheem2.
source("tests/helpers.R")
source("validation/assess_reproduction.R")

REF <- strrep("a", 64); CAND <- strrep("c", 64)
# A report as census/compare.R writes it (with both file digests), read back from JSON.
report_for <- function(reference, candidate, edit = identity) {
  report <- compare_managers(reference, candidate)
  report$reproduction$reference_sha256 <- REF
  report$reproduction$candidate_sha256 <- CAND
  path <- tempfile(fileext = ".json")
  write_report(edit(report), path)
  read_json_file(path)
}
verdict <- function(report, status = 0L, ref = REF, cand = CAND) {
  requirements <- assess_reproduction(report, status, ref, cand)
  list(reproduced = all(requirements$ok) && nrow(requirements) == N_REQUIREMENTS,
       failed = requirements$requirement[!requirements$ok], requirements = requirements)
}
expect <- function(name, result, reproduced, failing = NULL) {
  ok <- identical(result$reproduced, reproduced) && all(failing %in% result$failed)
  cat(if (ok) "ok  " else "FAIL", name, if (!ok) paste0("(failed: ", paste(result$failed, collapse = "; "), ")"), "\n")
  if (!ok) quit(save = "no", status = 1L)
}

stopifnot(length(VERIFIED_METADATA_FIELDS) ==
            jsonlite::read_json("census/reference/2026-11-05-comparisons.json")$comparisons$expected$outcome$metadata_fields,
          setequal(VERIFIED_METADATA_FIELDS, names(compare.manager.reproduction(nov5, nov5)$metadata_matches)))

rebuild <- nov5
rebuild$creation.date <- "2026-12-09"   # not compared, as for a real rebuild
expect("a faithful rebuild reproduces", verdict(report_for(nov5, rebuild)), TRUE)

# Unchanged values, changed or missing metadata: the data compare identical, still not reproduced.
# The rule this replaces (n_failed == 0 and data_identical) accepted such a report.
relabelled_url <- nov5; relabelled_url$url <- list("changed")
old_rule <- function(r) r$n_failed == 0 && isTRUE(r$reproduction$data_identical)
stopifnot(old_rule(report_for(nov5, relabelled_url)))
for (field in c("url", "description", "details", "source.info", "outcome.info")) {
  relabelled <- nov5
  relabelled[[field]] <- if (field == "outcome.info") list(population = list(metadata = list(scale = "rate"))) else list("changed")
  r <- verdict(report_for(nov5, relabelled))
  stopifnot(isTRUE(report_for(nov5, relabelled)$reproduction$data_identical))
  expect(sprintf("identical data, changed %s: not reproduced", field), r, FALSE,
         c("Verified metadata equivalent", "Managers equivalent"))
}
dropped <- nov5; dropped$url <- NULL
expect("identical data, metadata field missing from the candidate: not reproduced",
       verdict(report_for(nov5, dropped)), FALSE, "Verified metadata equivalent")
expect("a report without one verified metadata field is incomplete",
       verdict(report_for(nov5, rebuild, function(r) { r$reproduction$metadata_matches$url <- NULL; r })),
       FALSE, "Report complete")
expect("a report with an extra, unverified metadata field is incomplete",
       verdict(report_for(nov5, rebuild, function(r) { r$reproduction$metadata_matches$other <- TRUE; r })),
       FALSE, "Report complete")
expect("equivalent false, everything else true: not reproduced",
       verdict(report_for(nov5, rebuild, function(r) { r$reproduction$equivalent <- FALSE; r })),
       FALSE, "Managers equivalent")

# Incomplete comparisons.
for (case in list(
  list("no value comparison", function(r) { r$value_delta <- NULL; r }),
  list("no array counts (as validate_candidate.R writes)", function(r) { r$arrays <- NULL; r }),
  list("no structural checks", function(r) { r$n_checks <- 0L; r }),
  list("no reproduction section", function(r) { r$reproduction <- NULL; r }),
  list("no cells compared", function(r) { r$value_delta$cells_compared <- 0; r }))) {
  expect(paste("incomplete comparison,", case[[1]]), verdict(report_for(nov5, rebuild, case[[2]])), FALSE, "Report complete")
}
missing_array <- nov5
missing_array$data$deaths <- NULL
expect("an array the candidate lacks: not every array compared", verdict(report_for(nov5, missing_array)), FALSE,
       "Every array compared")
expect("fewer arrays compared than either manager holds",
       verdict(report_for(nov5, rebuild, function(r) { r$value_delta$arrays_compared <- 1L; r })), FALSE,
       "Every array compared")

# The validator itself.
expect("a validator that exited non-zero, even with a passing report", verdict(report_for(nov5, rebuild), status = 1L),
       FALSE, "Comparison completed")
expect("no report", verdict(NULL, status = 1L), FALSE, "Comparison completed")
expect("no report, exit 0", verdict(NULL, status = 0L), FALSE, "Comparison completed")

# A report about other files.
expect("a report for another reference", verdict(report_for(nov5, rebuild), ref = strrep("b", 64)), FALSE,
       "Report is for these files")
expect("a report for another candidate", verdict(report_for(nov5, rebuild), cand = strrep("d", 64)), FALSE,
       "Report is for these files")

# Changed data and structure, for completeness.
changed <- make_manager(death_years = "2010", details = "details, Nov 5", url = "url, Nov 5", population_change = 1)
expect("one changed cell: not reproduced", verdict(report_for(nov5, changed)), FALSE,
       c("No changed cells", "Stored data identical"))
expect("the Nov 4 baseline is not a reproduction of Nov 5", verdict(report_for(nov5, nov4)), FALSE,
       "No structural difference")

# The command: exit status and result file.
run_cli <- function(report_path, status) {
  out <- tempfile(fileext = ".json")
  code <- system2(file.path(R.home("bin"), "Rscript"),
                  c("validation/assess_reproduction.R", report_path, status, "census-manager-v2026.11.05", REF, CAND, out),
                  stdout = FALSE, stderr = FALSE)
  list(code = code, result = if (file.exists(out)) jsonlite::read_json(out))
}
good <- tempfile(fileext = ".json")
jsonlite::write_json(report_for(nov5, rebuild), good, auto_unbox = TRUE, digits = NA, null = "null")
cli <- run_cli(good, 0L)
stopifnot(cli$code == 0L, isTRUE(cli$result$reproduced), length(cli$result$requirements) == N_REQUIREMENTS)
cli <- run_cli(good, 1L)
stopifnot(cli$code == 1L, isFALSE(cli$result$reproduced))
cli <- run_cli(tempfile(), 0L)
stopifnot(cli$code == 1L, isFALSE(cli$result$reproduced))
cat("Reproduction assessment tests passed\n")
