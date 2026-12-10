# Decide whether a candidate reproduces a reference release, from census/compare.R's
# report. Used by manager-build.yml when a build names reference_release_tag.
#
# Usage (from the repository root; needs jsonlite and digest, not jheem2):
#   Rscript validation/assess_reproduction.R <report.json> <comparison-exit-status> \
#     <reference-tag> <reference-sha256> <candidate-sha256> <result.json>
#
# The candidate reproduces the reference only if every requirement holds:
#   - the comparison (census/compare.R) exited 0 and wrote a report;
#   - the report is complete: structural checks run, every value-comparison and
#     reproduction field present, array counts for both managers, and exactly the verified
#     metadata fields below;
#   - the report is about these two files (its SHA-256 digests are the reference's, as
#     listed for its release, and the candidate's);
#   - no structural failure, warning or notice;
#   - census/assessment.R's reproduction requirements (reproduction_evidence, as the
#     November 5 reproduction applies them): every array in either manager compared, no
#     changed cell, identical stored data, every verified metadata field equal;
#   - the comparison found the managers equivalent.
# Differences from a build's baseline are a separate review, not judged here.
#
# Writes <result.json>: {reproduced, requirements: [{requirement, observed, ok}], ...}.
# Exit status: 0 reproduced; 1 not reproduced (including an incomplete or failed
# comparison); 2 usage error.

source("census/assessment.R")

# The fields validation/manager_reproduction.R compares (11 by identity, outcome.info by
# value): census/reference/2026-11-05-comparisons.json records 12.
VERIFIED_METADATA_FIELDS <- c("name", "description", "ontologies", "outcomes", "ontology.names",
                              "source.info", "parent.source.info", "details", "url",
                              "details.list", "url.list", "outcome.info")

# Requirements a complete assessment reports (an incomplete report stops after three).
N_REQUIREMENTS <- 9L

is_count <- function(x) is.numeric(x) && length(x) == 1L && !is.na(x) && x >= 0
is_flag <- function(x) is.logical(x) && length(x) == 1L && !is.na(x)
is_digest <- function(x) is.character(x) && length(x) == 1L && grepl("^[0-9a-f]{64}$", x)
short <- function(x) if (is_digest(x)) substr(x, 1, 12) else "none"

# Missing or malformed parts of a report (character(0) when complete).
report_gaps <- function(report) {
  gaps <- character()
  need <- function(ok, what) if (!isTRUE(ok)) gaps <<- c(gaps, what)
  need(is_count(report$n_checks) && report$n_checks > 0, "structural checks (n_checks > 0)")
  need(is_count(report$n_failed), "n_failed")
  for (part in c("failures", "warnings", "notices")) need(is.list(report[[part]]), part)
  vd <- report$value_delta
  need(is.list(vd), "value_delta")
  need(is_count(vd$arrays_compared), "value_delta.arrays_compared")
  need(is_count(vd$cells_compared) && vd$cells_compared > 0, "value_delta.cells_compared (> 0)")
  need(is_count(vd$arrays_with_differences), "value_delta.arrays_with_differences")
  need(is_count(vd$changed_overlap_cells), "value_delta.changed_overlap_cells")
  need(is.list(vd$changes), "value_delta.changes")
  need(is_count(report$arrays$reference) && report$arrays$reference > 0, "arrays.reference (> 0)")
  need(is_count(report$arrays$candidate), "arrays.candidate")
  rep <- report$reproduction
  need(is.list(rep), "reproduction")
  need(is_flag(rep$data_identical), "reproduction.data_identical")
  need(is_flag(rep$equivalent), "reproduction.equivalent")
  fields <- names(rep$metadata_matches)
  need(identical(sort(as_chr(fields)), sort(VERIFIED_METADATA_FIELDS)) &&
         all(vapply(rep$metadata_matches, is_flag, logical(1))),
       sprintf("reproduction.metadata_matches (exactly the %d verified fields)", length(VERIFIED_METADATA_FIELDS)))
  need(is_digest(rep$reference_sha256), "reproduction.reference_sha256")
  need(is_digest(rep$candidate_sha256), "reproduction.candidate_sha256")
  gaps
}

assess_reproduction <- function(report, status, reference_sha256, candidate_sha256) {
  row <- function(requirement, observed, ok) data.frame(requirement = requirement, observed = observed,
                                                        ok = isTRUE(ok), stringsAsFactors = FALSE)
  ran <- row("Comparison completed",
             sprintf("exit status %s; report %s", status, if (is.null(report)) "missing or unreadable" else "written"),
             identical(as.integer(status), 0L) && !is.null(report))
  if (is.null(report)) return(ran)
  gaps <- report_gaps(report)
  complete <- row("Report complete",
                  if (length(gaps)) paste("missing or malformed:", paste(gaps, collapse = "; ")) else "every field present",
                  !length(gaps))
  rep <- report$reproduction
  same_files <- row("Report is for these files",
                    sprintf("reference %s (expected %s); candidate %s (expected %s)",
                            short(rep$reference_sha256), short(reference_sha256),
                            short(rep$candidate_sha256), short(candidate_sha256)),
                    is_digest(reference_sha256) && is_digest(candidate_sha256) &&
                      identical(rep$reference_sha256, reference_sha256) &&
                      identical(rep$candidate_sha256, candidate_sha256))
  if (length(gaps)) return(rbind(ran, complete, same_files))
  structural <- row("No structural difference",
                    sprintf("%d checks; %d failed (%d listed); %d warnings; %d notices", as.integer(report$n_checks),
                            as.integer(report$n_failed), length(report$failures), length(report$warnings),
                            length(report$notices)),
                    report$n_failed == 0 && !length(report$failures) && !length(report$warnings) &&
                      !length(report$notices))
  # census/assessment.R's requirements, with the reference's own array count and the full
  # set of verified metadata fields as what is required.
  observed <- report_outcome(report)
  evidence <- reproduction_evidence(observed, list(arrays_compared = observed$reference_arrays,
                                                   metadata_fields = length(VERIFIED_METADATA_FIELDS)))
  equivalent <- row("Managers equivalent", sprintf("equivalent: %s", rep$equivalent), isTRUE(rep$equivalent))
  rbind(ran, complete, same_files, structural, evidence, equivalent)
}

if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  if (length(args) != 6L) {
    message("Usage: Rscript validation/assess_reproduction.R <report.json> <comparison-exit-status> ",
            "<reference-tag> <reference-sha256> <candidate-sha256> <result.json>")
    quit(save = "no", status = 2L)
  }
  report <- tryCatch(if (file.exists(args[[1]])) read_json_file(args[[1]]), error = function(e) NULL)
  status <- suppressWarnings(as.integer(args[[2]]))
  requirements <- assess_reproduction(report, if (is.na(status)) args[[2]] else status, args[[4]], args[[5]])
  reproduced <- all(requirements$ok) && nrow(requirements) == N_REQUIREMENTS
  jsonlite::write_json(list(schema_version = 1L, reproduced = reproduced,
                            reference = list(release = args[[3]], sha256 = args[[4]]),
                            candidate_sha256 = args[[5]], comparison_exit_status = args[[2]],
                            requirements = requirements),
                       args[[6]], auto_unbox = TRUE, pretty = TRUE, dataframe = "rows")
  for (i in seq_len(nrow(requirements)))
    cat(sprintf("%-4s %s: %s\n", if (requirements$ok[[i]]) "ok" else "FAIL", requirements$requirement[[i]],
                requirements$observed[[i]]))
  cat(if (reproduced) sprintf("Reproduces %s.\n", args[[3]]) else sprintf("Does NOT reproduce %s.\n", args[[3]]))
  quit(save = "no", status = if (reproduced) 0L else 1L)
}
