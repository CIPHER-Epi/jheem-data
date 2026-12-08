# census/assessment.R: comparison reports reduced to facts and checked against the
# expected outcomes, the verdict, the input check, and resource parsing.
source("tests/helpers.R")

expect_match <- function(observed, expected) {
  result <- compare_outcome(observed, expected)
  if (!result$matches) {
    stop("Expected a match; unexpected: ", paste(result$unexpected, collapse = " | "),
         "; missing: ", paste(result$missing, collapse = " | "))
  }
  result
}

# A faithful rebuild of Nov 5 reproduces it, and shows exactly the known Nov 4 changes.
candidate <- nov5
candidate$creation.date <- "2026-12-08"  # excluded, like the build time a real build records
invisible(expect_match(observed_outcome(nov5, candidate), expected_outcomes$expected))
result <- expect_match(observed_outcome(nov4, candidate), expected_outcomes$baseline)
stopifnot(
  "array differs: deaths > estimate > census.deaths > census > year__location (changed cells: 0; added: none; removed: year 2000, 2020)" %in% result$facts,
  "metadata field differs: details" %in% result$facts)
outcome <- observed_outcome(nov5, candidate)
stopifnot(outcome$metadata_fields == 12L, outcome$cells_compared == 5, outcome$changed_cells == 0)

# One changed cell is a failure of reproduction, and is not a known Nov 4 change.
changed <- make_manager(death_years = "2010", details = "details, Nov 5", url = "url, Nov 5",
                        population_change = 1)
result <- compare_outcome(observed_outcome(nov5, changed), expected_outcomes$expected)
stopifnot(!result$matches,
          "data identical: no" %in% result$unexpected,
          "array differs: population > estimate > census > census > year__location (changed cells: 1; added: none; removed: none)" %in% result$unexpected,
          "data identical: yes" %in% result$missing)
stopifnot(!compare_outcome(observed_outcome(nov4, changed), expected_outcomes$baseline)$matches)

# A rebuild of Nov 4 (the known change missing) fails both comparisons.
result <- compare_outcome(observed_outcome(nov4, nov4), expected_outcomes$baseline)
stopifnot(!result$matches,
          "structural failure: year 'year' lost values in deaths > census.deaths > census > year__location: 2000, 2020" %in% result$missing,
          "metadata field differs: url" %in% result$missing)
stopifnot(!compare_outcome(observed_outcome(nov5, nov4), expected_outcomes$expected)$matches)

# Changed metadata alone is a failure of reproduction.
relabelled <- nov5
relabelled$url <- list("another url")
result <- compare_outcome(observed_outcome(nov5, relabelled), expected_outcomes$expected)
stopifnot(!result$matches, identical(result$unexpected, "metadata field differs: url"))

# Added structure is reported, not ignored.
extended <- nov5
extended$data$deaths$estimate$census.deaths$census$year__location <-
  array(987654.25 + c(2010, 2011), c(2, 1), dimnames = list(year = c("2010", "2011"), location = "A"))
result <- compare_outcome(observed_outcome(nov5, extended), expected_outcomes$expected)
stopifnot(!result$matches, any(grepl("^structural warning: .*2011", result$unexpected)),
          any(grepl("added: year 2011", result$unexpected, fixed = TRUE)))

# A single removed value is written as a JSON scalar; it reads back the same.
one_year <- make_manager(death_years = c("2000", "2010"))
outcome <- observed_outcome(one_year, nov5)
stopifnot(any(grepl("removed: year 2000)", outcome_facts(outcome), fixed = TRUE)))

# Reproduction evidence is required on its own: all four requirements hold for a
# faithful rebuild, and each fails for the change that breaks it.
evidence_ok <- function(candidate) {
  evidence <- reproduction_evidence(observed_outcome(nov5, candidate), expected_outcomes$expected)
  setNames(evidence$ok, evidence$requirement)
}
stopifnot(all(evidence_ok(candidate)))
stopifnot(identical(unname(evidence_ok(changed)), c(TRUE, FALSE, FALSE, TRUE)))
stopifnot(identical(unname(evidence_ok(relabelled)), c(TRUE, TRUE, TRUE, FALSE)))
missing_array <- nov5
missing_array$data$population <- NULL
stopifnot(!evidence_ok(missing_array)[["Every array compared"]])
extra_array <- nov5
extra_array$data$births <- nov5$data$deaths
stopifnot(!evidence_ok(extra_array)[["Every array compared"]])
stopifnot(!any(reproduction_evidence(NULL, expected_outcomes$expected)$ok))

# Verdicts.
stopifnot(
  verdict(TRUE, TRUE, TRUE)$passed, verdict(TRUE, TRUE, TRUE)$status == "reproduced",
  verdict(TRUE, FALSE, TRUE)$status == "not_reproduced",
  verdict(TRUE, FALSE, FALSE)$status == "not_reproduced",
  verdict(TRUE, TRUE, FALSE)$status == "baseline_record_mismatch",
  verdict(FALSE, TRUE, TRUE)$status == "inputs_differ",
  !any(vapply(list(verdict(TRUE, FALSE, TRUE), verdict(TRUE, FALSE, FALSE),
                   verdict(TRUE, TRUE, FALSE), verdict(FALSE, TRUE, TRUE)),
              function(v) v$passed, logical(1))))

# Inputs: all match; then a changed, a missing and an extra file.
dir <- tempfile("reference-")
write_reference(dir)
manifest <- read_manifest(file.path(dir, "manifest.tsv"))
stopifnot(nrow(manifest) == 5L, release_of(manifest, "expected") == "synthetic-expected")
inputs <- check_inputs(manifest, file.path(dir, "inputs"))
stopifnot(nrow(inputs) == 5L, all(inputs$ok))
writeLines("changed", file.path(dir, "inputs", "baseline", "census.manager.rdata"))
invisible(file.remove(file.path(dir, "inputs", "sections", "census.manager_section3.rdata")))
writeLines("extra", file.path(dir, "inputs", "expected", "other.rdata"))
inputs <- check_inputs(manifest, file.path(dir, "inputs"))
stopifnot(nrow(inputs) == 6L, sum(!inputs$ok) == 3L,
          !inputs$ok[inputs$role == "baseline"],
          is.na(inputs$sha256[inputs$file == "census.manager_section3.rdata"]),
          is.na(inputs$expected_sha256[inputs$file == "other.rdata"]))

# /usr/bin/time -v records.
time_file <- tempfile()
writeLines(c("\tElapsed (wall clock) time (h:mm:ss or m:ss): 1:28.96",
             "\tMaximum resident set size (kbytes): 10057000"), time_file)
resources <- parse_time_v(time_file)
stopifnot(abs(resources$seconds - 88.96) < 1e-9, resources$max_rss_kib == 10057000,
          format_resources(resources) == "89 s, 9.59 GiB maximum resident")
writeLines("\tElapsed (wall clock) time (h:mm:ss or m:ss): 1:02:03", time_file)
stopifnot(parse_time_v(time_file)$seconds == 3723,
          is.na(parse_time_v(tempfile())$seconds),
          format_resources(parse_time_v(tempfile())) == "not measured")

# The census record itself: its outcomes are well formed and each matches itself.
census <- read_json_file("census/reference/2026-11-05-comparisons.json")
stopifnot(setequal(names(census$comparisons), c("expected", "baseline")))
for (role in names(census$comparisons)) {
  invisible(expect_match(census$comparisons[[role]]$outcome, census$comparisons[[role]]$outcome))
}
census_manifest <- read_manifest("census/reference/2026-11-05.tsv")
stopifnot(release_of(census_manifest, "expected") == census$hosted_build$release,
          release_of(census_manifest, "baseline") == "census-manager-v2026.11.04")

cat("Census assessment checks passed\n")
