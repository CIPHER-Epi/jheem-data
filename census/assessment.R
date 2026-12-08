# Assess a census build against census/reference/: the inputs against the manifest
# (2026-11-05.tsv), and the two comparison reports written by census/compare.R against
# the expected outcomes (2026-11-05-comparisons.json). Needs jsonlite and digest, not
# jheem2. Everything this writes is aggregate: digests, counts, array paths and
# dimension names and values, never data values.

as_chr <- function(x) {
  if (is.null(x) || !length(x)) character() else as.character(unlist(x, use.names = FALSE))
}

read_json_file <- function(path) jsonlite::read_json(path, simplifyVector = FALSE)

`%||%` <- function(x, y) if (is.null(x)) y else x

# -- Inputs -------------------------------------------------------------------

# The input manifest: one row per file, <sha256> <release tag> <role>/<file>.
read_manifest <- function(path) {
  manifest <- read.delim(path, header = FALSE, colClasses = "character",
                         col.names = c("sha256", "release", "path"))
  manifest$role <- dirname(manifest$path)
  manifest$file <- basename(manifest$path)
  manifest
}

release_of <- function(manifest, role) {
  release <- unique(manifest$release[manifest$role == role])
  if (length(release) != 1L) stop("The manifest names no single release for ", role)
  release
}

# Check the downloaded inputs (<dir>/<role>/<file>) against the manifest. Returns one
# row per manifest file, plus a row (expected_sha256 NA) for any other .rdata file.
check_inputs <- function(manifest, inputs_dir) {
  file_digest <- function(path) {
    if (file.exists(path)) digest::digest(file = path, algo = "sha256") else NA_character_
  }
  result <- data.frame(role = manifest$role, release = manifest$release, file = manifest$file,
                       expected_sha256 = manifest$sha256,
                       sha256 = vapply(file.path(inputs_dir, manifest$path), file_digest, ""),
                       stringsAsFactors = FALSE, row.names = NULL)
  extra <- setdiff(list.files(inputs_dir, pattern = "\\.rdata$", recursive = TRUE), manifest$path)
  if (length(extra)) {
    result <- rbind(result, data.frame(
      role = dirname(extra), release = NA_character_, file = basename(extra),
      expected_sha256 = NA_character_, sha256 = vapply(file.path(inputs_dir, extra), file_digest, ""),
      stringsAsFactors = FALSE, row.names = NULL))
  }
  result$ok <- !is.na(result$sha256) & !is.na(result$expected_sha256) &
    result$sha256 == result$expected_sha256
  result
}

# -- Comparison outcomes --------------------------------------------------------

# Reduce a census/compare.R report to the outcome form of the comparisons record.
report_outcome <- function(report) {
  reproduction <- report$reproduction
  matches <- vapply(reproduction$metadata_matches, isTRUE, logical(1))
  list(
    data_identical = isTRUE(reproduction$data_identical),
    metadata_differences = sort(names(matches)[!matches]),
    metadata_fields = length(matches),
    structural_checks = as.integer(report$n_checks),
    structural_failures = as_chr(lapply(report$failures, `[[`, "message")),
    structural_warnings = as_chr(lapply(report$warnings, `[[`, "message")),
    structural_notices = as_chr(lapply(report$notices, `[[`, "message")),
    arrays_compared = as.integer(report$value_delta$arrays_compared),
    reference_arrays = as.integer(report$arrays$reference %||% NA),
    candidate_arrays = as.integer(report$arrays$candidate %||% NA),
    cells_compared = as.numeric(report$value_delta$cells_compared %||% NA),
    changed_cells = as.numeric(report$value_delta$changed_overlap_cells),
    array_differences = lapply(report$value_delta$changes, function(change) {
      if (!isTRUE(change$comparable)) return(list(path = change$path, comparable = FALSE))
      list(path = change$path,
           changed_cells = as.integer(change$changed_overlap_cells),
           added = change$added_dimension_values,
           removed = change$removed_dimension_values)
    })
  )
}

format_dimension_values <- function(values) {
  values <- values[lengths(values) > 0L]
  if (!length(values)) return("none")
  paste(vapply(sort(names(values)), function(dimension) {
    sprintf("%s %s", dimension, paste(sort(as_chr(values[[dimension]])), collapse = ", "))
  }, character(1)), collapse = "; ")
}

# The facts an outcome states, one line each, so that the expected and observed
# outcomes compare as sets of lines.
outcome_facts <- function(outcome) {
  c(
    sprintf("data identical: %s", if (isTRUE(outcome$data_identical)) "yes" else "no"),
    sprintf("verified metadata fields compared: %d", as.integer(outcome$metadata_fields)),
    sprintf("metadata field differs: %s", as_chr(outcome$metadata_differences)),
    sprintf("structural checks: %d", as.integer(outcome$structural_checks)),
    sprintf("structural failure: %s", as_chr(outcome$structural_failures)),
    sprintf("structural warning: %s", as_chr(outcome$structural_warnings)),
    sprintf("structural notice: %s", as_chr(outcome$structural_notices)),
    sprintf("arrays in the reference: %d", as.integer(outcome$reference_arrays)),
    sprintf("arrays in the candidate: %d", as.integer(outcome$candidate_arrays)),
    sprintf("arrays compared: %d", as.integer(outcome$arrays_compared)),
    vapply(outcome$array_differences, function(difference) {
      if (isFALSE(difference$comparable)) {
        return(sprintf("array differs: %s (dimensions not comparable)", difference$path))
      }
      sprintf("array differs: %s (changed cells: %d; added: %s; removed: %s)",
              difference$path, as.integer(difference$changed_cells),
              format_dimension_values(difference$added),
              format_dimension_values(difference$removed))
    }, character(1))
  )
}

compare_outcome <- function(observed, expected) {
  observed_facts <- outcome_facts(observed)
  expected_facts <- outcome_facts(expected)
  unexpected <- setdiff(observed_facts, expected_facts)
  missing <- setdiff(expected_facts, observed_facts)
  list(matches = !length(unexpected) && !length(missing) &&
         length(observed_facts) == length(expected_facts),
       facts = observed_facts, unexpected = unexpected, missing = missing)
}

# -- Reproduction evidence ----------------------------------------------------------

# What a same-release reproduction must show, each required explicitly (not read from
# the structural comparison's `passed` field): every array in either manager compared,
# no changed cell, identical stored data, and every verified metadata field equal.
# `expected` is the recorded outcome, which fixes the array and field counts.
reproduction_evidence <- function(observed, expected) {
  requirements <- c("Every array compared", "No changed cells", "Stored data identical",
                    "Verified metadata equivalent")
  if (is.null(observed)) {
    return(data.frame(requirement = requirements, observed = "comparison did not complete",
                      ok = FALSE, stringsAsFactors = FALSE))
  }
  n_arrays <- as.integer(expected$arrays_compared)
  n_fields <- as.integer(expected$metadata_fields)
  counts <- c(observed$arrays_compared, observed$reference_arrays, observed$candidate_arrays)
  data.frame(
    requirement = requirements,
    observed = c(
      sprintf("%d compared; %d in the reference, %d in the candidate (recorded: %d)",
              observed$arrays_compared, observed$reference_arrays, observed$candidate_arrays,
              n_arrays),
      sprintf("%.0f changed cells of %s compared; %d arrays differ", observed$changed_cells,
              format(observed$cells_compared, big.mark = ",", scientific = FALSE),
              length(observed$array_differences)),
      if (isTRUE(observed$data_identical)) "identical" else "different",
      sprintf("%d of %d fields match (recorded: %d)",
              observed$metadata_fields - length(observed$metadata_differences),
              observed$metadata_fields, n_fields)),
    ok = c(
      !anyNA(counts) && all(counts == n_arrays),
      isTRUE(observed$changed_cells == 0) && !length(observed$array_differences),
      isTRUE(observed$data_identical),
      !length(observed$metadata_differences) && isTRUE(observed$metadata_fields == n_fields)),
    stringsAsFactors = FALSE)
}

# -- Verdict --------------------------------------------------------------------

# reproduced: the candidate matches the Nov 5 manager (its recorded outcome and every
# reproduction requirement), and its differences from the Nov 4 manager are exactly
# the known ones. Anything else fails the build.
verdict <- function(inputs_ok, expected_match, baseline_match) {
  if (!inputs_ok) {
    return(list(status = "inputs_differ", passed = FALSE,
                text = "The inputs are not those of the Nov 5 build, so the comparisons say nothing about reproducing it."))
  }
  if (expected_match && baseline_match) {
    return(list(status = "reproduced", passed = TRUE,
                text = "The build reproduces census-manager-v2026.11.05, and its differences from census-manager-v2026.11.04 are exactly the known Nov 4 \u2192 Nov 5 changes."))
  }
  if (expected_match) {
    return(list(status = "baseline_record_mismatch", passed = FALSE,
                text = "The build reproduces census-manager-v2026.11.05, but its differences from census-manager-v2026.11.04 are not those recorded for the hosted Nov 5 build: the baseline input or the record of known changes is wrong."))
  }
  if (baseline_match) {
    return(list(status = "not_reproduced", passed = FALSE,
                text = "Failure of reproduction: the build differs from census-manager-v2026.11.05, although its differences from census-manager-v2026.11.04 are the known ones."))
  }
  list(status = "not_reproduced", passed = FALSE,
       text = "Failure of reproduction: the build differs from census-manager-v2026.11.05, and its differences from census-manager-v2026.11.04 are not (only) the known Nov 4 \u2192 Nov 5 changes.")
}

# -- Resources ------------------------------------------------------------------

# Wall time (seconds) and maximum resident set size (KiB) from `/usr/bin/time -v`.
parse_time_v <- function(path) {
  if (!file.exists(path)) return(list(seconds = NA_real_, max_rss_kib = NA_real_))
  lines <- readLines(path, warn = FALSE)
  field <- function(label) {
    line <- grep(label, lines, fixed = TRUE, value = TRUE)
    if (!length(line)) NA_character_ else trimws(sub(".*: ", "", line[[1]]))
  }
  elapsed <- field("Elapsed (wall clock) time")  # h:mm:ss or m:ss.ss
  seconds <- NA_real_
  if (!is.na(elapsed)) {
    parts <- as.numeric(strsplit(elapsed, ":", fixed = TRUE)[[1]])
    seconds <- sum(parts * 60^(rev(seq_along(parts)) - 1))
  }
  list(seconds = seconds, max_rss_kib = as.numeric(field("Maximum resident set size (kbytes)")))
}

format_resources <- function(resources) {
  if (is.na(resources$seconds)) return("not measured")
  sprintf("%.0f s, %.2f GiB maximum resident", resources$seconds, resources$max_rss_kib / 1024^2)
}
