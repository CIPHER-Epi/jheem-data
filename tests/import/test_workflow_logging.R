# The shared manager build (.github/workflows/manager-build.yml) keeps data-bearing output
# in runner-local files, and the HIV build keeps its routine defaults:
#   - every command whose output can hold data (the merge, the baseline and reference
#     comparisons, the reproduction assessment, the consumer, quality and summary steps)
#     runs through scripts/ci/quiet_step.sh, and none is piped to tee or the console;
#   - the failure summary (scripts/summarize_build_failure.sh) goes to the step summary only;
#   - the package cache is restored only; it is saved only when manager-builds is not held;
#   - a rebuild of an existing release (reference_release_tag) never publishes;
#   - Build HIV Surveillance Manager keeps its defaults and passes the dated inputs on.
# Negative controls: copies with one of these undone must fail.
# Run from the repository root: Rscript tests/import/test_workflow_logging.R
library(yaml)
`%||%` <- function(x, y) if (is.null(x)) y else x

DATA_COMMANDS <- c(merge = "ci/merge.sh", baseline = "validate_candidate.R", reference = "census/compare.R",
                   assessment = "validation/assess_reproduction.R", consumers = "ci/consumers.sh",
                   quality = "quality_report.R", summary = "summarize_candidate.R")
DATA_LOGS <- "build_log.txt|_summary.txt|consumer_step_log.txt|reference_assessment.txt|summary_step_log.txt|quality_report.txt"

# A step's shell script as logical lines (backslash continuations joined).
logical_lines <- function(run) {
  text <- gsub("\\\\\n[[:space:]]*", " ", run %||% "")
  trimws(strsplit(text, "\n", fixed = TRUE)[[1]])
}

check_build <- function(file) {
  failures <- character()
  fail <- function(...) failures <<- c(failures, paste0(...))
  steps <- yaml::read_yaml(file)$jobs$build$steps
  names <- vapply(steps, function(s) s$name %||% "", "")
  seen <- setNames(logical(length(DATA_COMMANDS)), names(DATA_COMMANDS))
  for (i in seq_along(steps)) {
    for (line in logical_lines(steps[[i]]$run)) {
      for (k in names(DATA_COMMANDS)) {
        at <- regexpr(DATA_COMMANDS[[k]], line, fixed = TRUE)
        if (at < 0) next
        seen[[k]] <- TRUE
        wrapper <- regexpr("scripts/ci/quiet_step.sh", line, fixed = TRUE)
        if (wrapper < 0 || wrapper > at)
          fail(names[[i]], ": ", DATA_COMMANDS[[k]], " does not run through scripts/ci/quiet_step.sh")
        if (grepl("|", line, fixed = TRUE))
          fail(names[[i]], ": ", DATA_COMMANDS[[k]], " is piped")
      }
      if (grepl("\\btee\\b", line) && grepl(DATA_LOGS, line))
        fail(names[[i]], ": tees a data-bearing log: ", line)
      if (grepl("^(cat|tail|head|less|more)\\b", line) && grepl(DATA_LOGS, line))
        fail(names[[i]], ": prints a data-bearing log: ", line)
    }
    if (grepl("summarize_build_failure.sh", steps[[i]]$run %||% "", fixed = TRUE)) {
      call <- grep("summarize_build_failure.sh", logical_lines(steps[[i]]$run), value = TRUE, fixed = TRUE)
      if (!all(grepl('>> "$GITHUB_STEP_SUMMARY"', call, fixed = TRUE)))
        fail(names[[i]], ": the failure summary is not written only to the step summary")
    }
    uses <- steps[[i]]$uses %||% ""
    if (grepl("^actions/cache@", uses)) fail(names[[i]], ": actions/cache saves a cache after every build")
    if (grepl("^actions/cache/save@", uses) && !grepl("steps.hold.outputs.held == 'false'", steps[[i]][["if"]] %||% "", fixed = TRUE))
      fail(names[[i]], ": the package cache is saved while manager-builds may be held")
  }
  for (k in names(seen)[!seen]) fail("no step runs ", DATA_COMMANDS[[k]])
  release <- Filter(function(s) identical(s$name, "Create versioned release"), steps)
  if (length(release) != 1L || !grepl("inputs.reference_release_tag == ''", release[[1]][["if"]], fixed = TRUE))
    fail("Create versioned release: a rebuild of an existing release could publish")
  failures
}

check_hiv <- function(file) {
  failures <- character()
  w <- yaml::read_yaml(file)
  inputs <- (w[["on"]] %||% w[["TRUE"]])$workflow_dispatch$inputs
  with <- w$jobs$build$with
  defaults <- c(sections_release_tag = "hiv-sections-latest", raw_data_release_tag = "data-raw-latest",
                census_release_tag = "census-manager-latest", jheem2_ref = "dev",
                baseline_release_tag = "hiv-surveillance-manager-latest",
                syphilis_release_tag = "syphilis-manager-latest", reference_release_tag = "")
  for (k in names(defaults)) {
    if (!identical(inputs[[k]]$default %||% NA, defaults[[k]]))
      failures <- c(failures, sprintf("input %s: default is not '%s'", k, defaults[[k]]))
    passed <- with[[k]] %||% ""
    if (!grepl(paste0("inputs.", k), passed, fixed = TRUE) ||
        (nzchar(defaults[[k]]) && !grepl(defaults[[k]], passed, fixed = TRUE)))
      failures <- c(failures, sprintf("%s is not passed to manager-build.yml with its default", k))
  }
  failures
}

failures <- c(check_build(".github/workflows/manager-build.yml"),
              check_hiv(".github/workflows/build-hiv-surveillance-manager.yml"))

# Negative controls on copies.
mutate <- function(from, to, file = ".github/workflows/manager-build.yml") {
  text <- readLines(file); hit <- grep(from, text, fixed = TRUE)
  stopifnot(length(hit) >= 1L)
  text[hit[[1]]] <- sub(from, to, text[hit[[1]]], fixed = TRUE)
  copy <- tempfile(fileext = ".yml"); writeLines(text, copy); copy
}
controls <- list(
  "the merge's output teed to the console" =
    mutate("bash scripts/ci/quiet_step.sh _ci_outputs/build_log.txt \\", "tee _ci_outputs/build_log.txt < <(true); \\"),
  "the comparison run without quiet_step" =
    mutate("bash scripts/ci/quiet_step.sh _ci_outputs/active_baseline_summary.txt \\", "\\"),
  "a cache saved after every build" = mutate("uses: actions/cache/restore@v4", "uses: actions/cache@v4"),
  "a reproduction that may publish" = mutate("&& inputs.reference_release_tag == ''", ""))
for (name in names(controls))
  if (!length(check_build(controls[[name]]))) failures <- c(failures, paste("negative control not caught:", name))
hiv <- mutate("default: 'syphilis-manager-latest'", "default: 'syphilis-manager-v2026.10.30'",
              ".github/workflows/build-hiv-surveillance-manager.yml")
if (!length(check_hiv(hiv))) failures <- c(failures, "negative control not caught: a dated consumer default")

if (length(failures)) { cat(paste0("FAIL ", failures, "\n"), sep = ""); quit(save = "no", status = 1L) }
cat(sprintf("Workflow logging checks passed (%d data-bearing commands quiet; %d negative controls caught)\n",
            length(DATA_COMMANDS), length(controls) + 1L))
