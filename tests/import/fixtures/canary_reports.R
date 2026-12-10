# Fabricated review reports for the compact-summary tests: a comparison with a baseline,
# a consumer report and a reference check whose messages, array paths, dimension values
# and check names are made-up data labels (canaries.txt), as validate_candidate.R,
# check_consumers.R and assess_reproduction.R write them. No real data.
# Usage: Rscript tests/import/fixtures/canary_reports.R <output-dir> <yes|no: with a reference check>
args <- commandArgs(TRUE); out <- args[[1]]
dir.create(out, showWarnings = FALSE, recursive = TRUE)
write <- function(x, name) jsonlite::write_json(x, file.path(out, name), auto_unbox = TRUE, pretty = TRUE, null = "null")
change <- function(path) list(path = path, comparable = TRUE, changed_overlap_cells = 7L,
  changed_dimension_values = list(location = c("Canaryville", "CANARY-COUNTY"), year = "2024"),
  added_dimension_values = list(source = "CANARY-SOURCE"), removed_dimension_values = list(location = "Canaryville"))
write(list(
  passed = FALSE, has_additions = TRUE, n_checks = 12L, n_passed = 11L, n_failed = 1L,
  check_breakdown = list(outcomes = 3L, sources = 3L, ontologies = 3L, stratifications = 3L),
  failures = list(list(level = "lost_values", path = "diagnoses > CANARY-SOURCE > cdc > year__location",
                       expected = "location: 3", actual = "location: 2",
                       message = "location 'location' lost values in diagnoses > CANARY-SOURCE > cdc > year__location: Canaryville")),
  warnings = list(list(path = "diagnoses > CANARY-SOURCE", message = "New source 'CANARY-SOURCE' with Canaryville values")),
  notices = list(),
  value_delta = list(status = "diagnostic_only", arrays_compared = 4L, cells_compared = 120L,
                     arrays_with_differences = 1L, changed_overlap_cells = 7L,
                     changes = list(change("diagnoses > estimate > CANARY-SOURCE > cdc > year__location"))),
  reproduction = list(data_identical = FALSE, equivalent = FALSE,
                      metadata_matches = list(name = TRUE, description = TRUE, ontologies = TRUE, outcomes = TRUE,
                                              ontology.names = TRUE, source.info = FALSE, parent.source.info = TRUE,
                                              details = FALSE, url = TRUE, details.list = TRUE, url.list = TRUE,
                                              outcome.info = TRUE),
                      candidate_sha256 = strrep("c", 64), baseline_sha256 = strrep("b", 64))),
  "active_baseline_report.json")
write(list(passed = TRUE, checks = list(`canary/Canaryville/diagnoses` = list(passed = TRUE, years_with_values = c("2023", "2024")),
                                        `CANARY-SOURCE/prevalence` = list(passed = TRUE))),
      "consumer_report.json")
writeLines("Data quality: Canaryville worst row 7314159 vs 8675309", file.path(out, "quality_report.txt"))
writeLines(paste0(strrep("c", 64), "  _ci_outputs/fixture.manager.rdata"), file.path(out, "candidate_sha256.txt"))
if (identical(args[[2]], "yes")) {
  reqs <- c("Comparison completed", "Report complete", "Report is for these files", "No structural difference",
            "Every array compared", "No changed cells", "Stored data identical", "Verified metadata equivalent",
            "Managers equivalent")
  write(list(schema_version = 1L, reproduced = TRUE,
             reference = list(release = "fixture-manager-v2026.12.02", sha256 = strrep("a", 64)),
             candidate_sha256 = strrep("c", 64), comparison_exit_status = "0",
             requirements = lapply(reqs, function(r) list(requirement = r, ok = TRUE,
                                                          observed = "Canaryville CANARY-SOURCE 7314159"))),
        "reference_check.json")
}
