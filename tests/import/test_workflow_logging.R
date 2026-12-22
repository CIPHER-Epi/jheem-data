# The shared manager build (.github/workflows/manager-build.yml) keeps data-bearing output
# in runner-local files, and the HIV build keeps its routine defaults:
#   - every command whose output can hold data (the merge, the baseline and reference
#     comparisons, the reproduction assessment, the consumer, quality and summary steps)
#     runs through scripts/ci/quiet_step.sh, and none is piped to tee or the console;
#   - the failure summary (scripts/summarize_build_failure.sh) goes to the step summary only;
#   - the package cache is restored only; it is saved only when the build's kind (hiv-builds, census-builds) is not held;
#   - a rebuild of an existing release (reference_release_tag) never publishes;
#   - the run summary and failure summary show detail only when the publication plan says
#     "full" (a routine build once cleared), and are compact otherwise;
#   - the workflow's own conditions, evaluated for each scenario with the plan
#     (scripts/ci/publication_plan.sh): with the hold cleared, a routine build on main
#     uploads its evidence, saves its package cache and releases; a reference rebuild does
#     none of these (a private caller keeps its candidate through its own step, and may
#     cache packages); held, nothing is uploaded, cached or released;
#   - Build HIV Surveillance Manager keeps its defaults and passes the dated inputs on; its
#     census input is blank by default (the declared census) and, like every input blank by
#     default, passed on exactly as given (no alias put in its place).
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

# Review 12-22, #11: the build job (installs, merge, comparisons) holds a read-only token and
# keeps no checkout credentials; only the release job can write, and it publishes only what
# the build handed over, after checking the hold again and the files' digests.
check_tokens <- function(w) {
  failures <- character()
  fail <- function(...) failures <<- c(failures, paste0(...))
  build <- w$jobs$build; release <- w$jobs$release
  if (!identical(build$permissions, list(contents = "read")))
    fail("build job: its token can do more than read contents")
  for (s in build$steps) if (grepl("^actions/checkout@", s$uses %||% "") && !isFALSE(s$with[["persist-credentials"]]))
    fail("build job: '", s$name, "' keeps its credentials in the checkout")
  if (is.null(release) || !identical(release$needs, "build") ||
      !identical(release[["if"]], "needs.build.outputs.publish == 'true'") ||
      !identical(release$permissions, list(contents = "write")))
    fail("release job: missing, or not limited to what the build hands over")
  rs <- release$steps %||% list()
  names <- vapply(rs, function(s) s$name %||% "", "")
  for (s in rs) if (grepl("^actions/checkout@", s$uses %||% "") && !isFALSE(s$with[["persist-credentials"]]))
    fail("release job: '", s$name, "' keeps its credentials in the checkout")
  at <- function(n) match(n, names)
  if (anyNA(at(c("Check the publication hold", "Check they are the files the build made", "Create versioned release"))) ||
      !(at("Check the publication hold") < at("Check they are the files the build made") &&
        at("Check they are the files the build made") < at("Create versioned release")))
    fail("release job: the hold and the files' digests are not checked before the release is written")
  if (any(grepl("install|Rscript", vapply(rs, function(s) s$run %||% "", ""))))
    fail("release job: runs R or installs packages while it can write")
  failures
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
      fail(names[[i]], ": the package cache is saved while the build may be held")
  }
  for (k in names(seen)[!seen]) fail("no step runs ", DATA_COMMANDS[[k]])
  release <- Filter(function(s) identical(s$name, HANDOVER), steps)
  if (length(release) != 1L || !grepl("inputs.reference_release_tag == ''", release[[1]][["if"]], fixed = TRUE))
    fail(HANDOVER, ": a rebuild of an existing release could publish")
  failures <- c(failures, check_tokens(yaml::read_yaml(file)))
  step <- function(name) Filter(function(s) identical(s$name, name), steps)
  summary <- step("Summarize candidate for review")
  if (length(summary) != 1L || !identical(summary[[1]]$env$DETAIL, "${{ steps.plan.outputs.detail }}") ||
      !grepl('if [[ "$DETAIL" == full ]]', summary[[1]]$run, fixed = TRUE) ||
      !grepl("scripts/ci/compact_summary.sh", summary[[1]]$run, fixed = TRUE) ||
      grepl("sed ", summary[[1]]$run, fixed = TRUE))
    fail("Summarize candidate for review: CANDIDATE.md is not limited to the full plan, or the compact summary is missing")
  failure <- step("Summarize the failure")
  if (length(failure) != 1L || !identical(failure[[1]]$env$DETAIL, "${{ steps.plan.outputs.detail }}") ||
      !grepl('[[ "$DETAIL" == full ]] && detail=(--detail)', failure[[1]]$run, fixed = TRUE))
    fail("Summarize the failure: the detailed summary is not limited to the full plan")
  failures <- c(failures, check_scenarios(steps))
  failures
}

# The workflow's conditions, evaluated. Each is a conjunction of terms: always(),
# success(), a bare input (true unless false or empty), or <name> ==/!= '<value>'.
evaluate <- function(condition, context) {
  if (is.null(condition)) return(TRUE)
  terms <- trimws(strsplit(condition, "&&", fixed = TRUE)[[1]])
  all(vapply(terms, function(term) {
    if (term %in% c("always()", "success()")) return(TRUE)
    m <- regmatches(term, regexec("^([A-Za-z0-9_.-]+) (==|!=) '([^']*)'$", term))[[1]]
    if (length(m) == 4L) {
      value <- context[[m[[2]]]] %||% ""
      return(if (m[[3]] == "==") identical(value, m[[4]]) else !identical(value, m[[4]]))
    }
    if (grepl("^[A-Za-z0-9_.-]+$", term)) return(!(context[[term]] %||% "") %in% c("", "false"))
    stop("Cannot evaluate: ", term)
  }, logical(1)))
}
# The release itself is written by the release job, only when this step hands it over.
HANDOVER <- "Hand the release to the release job"
PUBLISHING <- c("Save R packages", "Upload candidate and evidence for review", HANDOVER,
                "Keep the candidate for the private check")
scenario <- function(held, reference, retain, ref = "refs/heads/main", publish = "true") {
  out <- tempfile()
  env <- c(paste0("HELD=", held), paste0("REFERENCE=", reference), paste0("RETAIN=", retain),
           paste0("PUBLISH=", publish), paste0("GIT_REF=", ref), paste0("GITHUB_OUTPUT=", out))
  stopifnot(system2("bash", "scripts/ci/publication_plan.sh", env = env, stdout = FALSE) == 0L)
  plan <- readLines(out); unlink(out)
  plan <- setNames(sub("^[^=]*=", "", plan), paste0("steps.plan.outputs.", sub("=.*$", "", plan)))
  c(as.list(plan), list("steps.hold.outputs.held" = held, "inputs.reference_release_tag" = reference,
                        "steps.private.outputs.retain" = retain, "inputs.publish" = publish,
                        "github.ref" = ref, "steps.packages.outputs.cache-hit" = "false"))
}
check_scenarios <- function(steps) {
  failures <- character()
  ref <- "hiv-surveillance-manager-v2026.12.02"
  cases <- list(
    list("cleared, routine build on main (the operator's build)", scenario("false", "", ""),
         c("Save R packages", "Upload candidate and evidence for review", HANDOVER)),
    list("cleared, routine build on another branch", scenario("false", "", "", ref = "refs/heads/feature"),
         c("Save R packages", "Upload candidate and evidence for review")),
    list("cleared, public reference rebuild (no private caller)", scenario("false", ref, ""), character()),
    list("cleared, reference rebuild in a private caller", scenario("false", ref, "true"),
         c("Save R packages", "Keep the candidate for the private check")),
    list("held, routine build on main", scenario("true", "", ""), character()),
    list("held, public reference rebuild", scenario("true", ref, ""), character()),
    list("held, reference rebuild in a private caller", scenario("true", ref, "true"),
         "Keep the candidate for the private check"))
  for (case in cases) {
    ran <- PUBLISHING[vapply(PUBLISHING, function(name) {
      s <- Filter(function(x) identical(x$name, name), steps)
      length(s) == 1L && evaluate(s[[1]][["if"]], case[[2]])
    }, logical(1))]
    if (!setequal(ran, case[[3]]))
      failures <- c(failures, sprintf("%s: runs [%s], expected [%s]", case[[1]],
                                      paste(ran, collapse = ", "), paste(case[[3]], collapse = ", ")))
  }
  failures
}

check_hiv <- function(file) {
  failures <- character()
  w <- yaml::read_yaml(file)
  inputs <- (w[["on"]] %||% w[["TRUE"]])$workflow_dispatch$inputs
  with <- w$jobs$build$with
  defaults <- c(sections_release_tag = "hiv-sections-latest", raw_data_release_tag = "data-raw-latest",
                census_release_tag = "", jheem2_ref = "dev",
                baseline_release_tag = "hiv-surveillance-manager-latest",
                syphilis_release_tag = "syphilis-manager-latest", reference_release_tag = "")
  for (k in names(defaults)) {
    if (!identical(inputs[[k]]$default %||% NA, defaults[[k]]))
      failures <- c(failures, sprintf("input %s: default is not '%s'", k, defaults[[k]]))
    passed <- with[[k]] %||% ""
    if (!grepl(paste0("inputs.", k), passed, fixed = TRUE) ||
        (nzchar(defaults[[k]]) && !grepl(defaults[[k]], passed, fixed = TRUE)) ||
        (!nzchar(defaults[[k]]) && !identical(passed, paste0("${{ inputs.", k, " }}"))))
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
  "a reproduction that may publish" = mutate("&& inputs.reference_release_tag == ''", ""),
  "evidence uploaded for a reference rebuild" = mutate(" && steps.plan.outputs.evidence_artifact == 'true'", ""),
  "a package cache saved for a public reference rebuild" = mutate(" && steps.plan.outputs.package_cache == 'true'", ""),
  "the full summary while held" = mutate('if [[ "$DETAIL" == full ]]; then', 'if true; then'))
for (name in names(controls))
  if (!length(check_build(controls[[name]]))) failures <- c(failures, paste("negative control not caught:", name))
hiv <- mutate("default: 'syphilis-manager-latest'", "default: 'syphilis-manager-v2026.10.30'",
              ".github/workflows/build-hiv-surveillance-manager.yml")
if (!length(check_hiv(hiv))) failures <- c(failures, "negative control not caught: a dated consumer default")
# (A control that can't be built, because the workflow no longer has the line it changes, is a failure.)
hiv.controls <- lapply(list(
  "the census alias put in place of a blank census input" =
    c("census_release_tag: ${{ inputs.census_release_tag }}",
      "census_release_tag: ${{ inputs.census_release_tag || 'census-manager-latest' }}"),
  "the census alias as the census input's default" = c("default: ''", "default: 'census-manager-latest'")),
  function(m) tryCatch(mutate(m[[1]], m[[2]], ".github/workflows/build-hiv-surveillance-manager.yml"), error = function(e) NA))
for (name in names(hiv.controls))
  if (is.na(hiv.controls[[name]]) || !length(check_hiv(hiv.controls[[name]])))
    failures <- c(failures, paste("negative control not caught:", name))

if (length(failures)) { cat(paste0("FAIL ", failures, "\n"), sep = ""); quit(save = "no", status = 1L) }
cat(sprintf("Workflow logging checks passed (%d data-bearing commands quiet; %d negative controls caught)\n",
            length(DATA_COMMANDS), length(controls) + 1L + length(hiv.controls)))
