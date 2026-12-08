# Synthetic stand-ins for census managers and a matching reference record, for the
# assessment tests. A manager here is a plain list with the fields the comparison reads.
for (file in c("manager_spec_tools.R", "manager_value_delta.R", "manager_reproduction.R",
               "compare_managers.R")) {
  source(file.path("validation", file))
}
source("census/assessment.R")

# Values are a sentinel (987654.25 plus the year or location index), so a test can
# assert that no data value reaches a summary.
SENTINEL <- "987654"
make_manager <- function(death_years = c("2000", "2010", "2020"), details = "details",
                         url = "url", population_change = 0) {
  population <- array(987654.25 + 1:4, c(2, 2),
                      dimnames = list(year = c("2010", "2020"), location = c("A", "B")))
  population[1, 1] <- population[1, 1] + population_change
  deaths <- array(987654.25 + as.numeric(death_years), c(length(death_years), 1),
                  dimnames = list(year = death_years, location = "A"))
  list(
    name = "census.manager", description = "synthetic census",
    data = list(
      population = list(estimate = list(census = list(census = list(year__location = population)))),
      deaths = list(estimate = list(census.deaths = list(census = list(year__location = deaths))))
    ),
    outcome.info = list(population = list(metadata = list(scale = "non.negative.number")),
                        deaths = list(metadata = list(scale = "non.negative.number"))),
    ontologies = list(census = list(year = NULL)), outcomes = c("population", "deaths"),
    ontology.names = "census", source.info = list(census = "Census"),
    parent.source.info = list(), details = list(details), url = list(url),
    details.list = list(), url.list = list()
  )
}

nov4 <- make_manager()
nov5 <- make_manager(death_years = "2010", details = "details, Nov 5", url = "url, Nov 5")

# What census/reference.json would record for these managers.
expected_outcomes <- list(
  expected = list(
    data_identical = TRUE, metadata_fields = 12L, metadata_differences = list(),
    structural_checks = 8L, structural_failures = list(), structural_warnings = list(),
    structural_notices = list(), reference_arrays = 2L, candidate_arrays = 2L,
    arrays_compared = 2L, array_differences = list()),
  baseline = list(
    data_identical = FALSE, metadata_fields = 12L, metadata_differences = list("details", "url"),
    structural_checks = 8L, reference_arrays = 2L, candidate_arrays = 2L,
    structural_failures = list(
      "year 'year' lost values in deaths > census.deaths > census > year__location: 2000, 2020"),
    structural_warnings = list(), structural_notices = list(), arrays_compared = 2L,
    array_differences = list(list(
      path = "deaths > estimate > census.deaths > census > year__location", changed_cells = 0L,
      added = setNames(list(), character()), removed = list(year = list("2000", "2020")))))
)

# A report as census/compare.R writes it, read back as census/assess.R reads it.
report_via_json <- function(reference, candidate) {
  path <- tempfile(fileext = ".json")
  report <- compare_managers(reference, candidate)
  report$reproduction$candidate_sha256 <- strrep("c", 64)
  write_report(report, path)
  read_json_file(path)
}
observed_outcome <- function(reference, candidate) {
  report_outcome(report_via_json(reference, candidate))
}

# A manifest (<dir>/manifest.tsv) and comparisons record (<dir>/comparisons.json) for
# the synthetic build, with small input files under <dir>/inputs/<role>/.
write_reference <- function(dir) {
  paths <- c("sections/census.manager_section1.rdata", "sections/census.manager_section2.rdata",
             "sections/census.manager_section3.rdata", "baseline/census.manager.rdata",
             "expected/census.manager.rdata")
  digests <- vapply(paths, function(path) {
    file <- file.path(dir, "inputs", path)
    dir.create(dirname(file), recursive = TRUE, showWarnings = FALSE)
    writeLines(path, file)
    digest::digest(file = file, algo = "sha256")
  }, "")
  writeLines(sprintf("%s\tsynthetic-%s\t%s", digests, dirname(paths), paths),
             file.path(dir, "manifest.tsv"))
  comparisons <- list(
    source_repository = "example/releases",
    hosted_build = list(commit = strrep("e", 40), runner_image = "ubuntu24 test",
                        merge_seconds = 89, merge_max_rss_kib = 10057000),
    comparisons = list(
      expected = list(title = "Reproduction of synthetic Nov 5", meaning = "Same data.",
                      outcome = expected_outcomes$expected),
      baseline = list(title = "Known changes from synthetic Nov 4", meaning = "Known changes.",
                      outcome = expected_outcomes$baseline)),
    consumers = list(SHIELD = "Not run here.")
  )
  jsonlite::write_json(comparisons, file.path(dir, "comparisons.json"), auto_unbox = TRUE,
                       pretty = TRUE, null = "null")
  invisible(dir)
}
