# build-syphilis-manager.yml from the merge to the end, as the workflow runs it, with
# fabricated data only. Part 1 checks the workflow's text; part 2 runs each step's own
# script (bash -e) in a scratch git workspace for fifteen scenarios, with stubs:
#   - Rscript: the merge, run_validation.R, generate_spec.R and census/compare.R print
#     made-up values (CANARIES below) and write made-up files; anything else (the
#     reproduction assessment) runs the real Rscript;
#   - /usr/bin/time -v (GNU, absent on macOS): replaced in the merge step's text by a stub
#     writing the same fields;
#   - gh: serves a made-up reference release from tfojo1/jheem_analyses and records every
#     call; a release it is asked to create is recorded, not made;
#   - git push: to a local bare repository standing in for origin.
# `uses:` steps (artifact uploads) are not run; their conditions are evaluated.
# Checked in every scenario: no made-up value and no problem-matcher line in the job log
# (every step's console output); no made-up value in a held or rebuild summary; which
# uploads would run; whether the spec commit is pushed (and touches only the spec); and
# that only a cleared routine build from main asks for a release.
# SYPHILIS_STEPS_TO_CONSOLE=true (the hosted syphilis log test, syphilis-log-safety-check.yml): each step's output is
# also printed to this process's console, i.e. the job log, as the build would print it, and
# the compact summaries of held and rebuild scenarios are appended to the job's step summary
# ($GITHUB_STEP_SUMMARY), so GitHub's problem matchers, log and summary see the real output.
# Run from the repository root: Rscript tests/import/test_syphilis_workflow.R
`%||%` <- function(x, y) if (is.null(x)) y else x
root <- getwd()
workflow <- ".github/workflows/build-syphilis-manager.yml"
w <- yaml::read_yaml(workflow)
steps <- w$jobs$build$steps
release_steps <- w$jobs$release$steps
failures <- 0L
expect <- function(name, ok, detail = "") {
  cat(if (isTRUE(ok)) "ok  " else "FAIL", name, if (!isTRUE(ok)) paste0("(", detail, ")") else "", "\n")
  if (!isTRUE(ok)) failures <<- failures + 1L
}

# ---------------------------------------------------------------------------------------
# Part 1: the workflow's text
# ---------------------------------------------------------------------------------------
logical_lines <- function(run) trimws(strsplit(gsub("\\\\\n[[:space:]]*", " ", run %||% ""), "\n", fixed = TRUE)[[1]])
DATA_COMMANDS <- c(merge = 'Rscript -e "', validation = "run_validation.R", spec = "generate_spec.R",
                   reproduction = "scripts/ci/check_reproduction.sh")
check_text <- function(file) {
  problems <- character()
  ws <- yaml::read_yaml(file); st <- ws$jobs$build$steps
  seen <- setNames(logical(length(DATA_COMMANDS)), names(DATA_COMMANDS))
  for (s in st) {
    name <- s$name %||% ""
    for (line in logical_lines(s$run)) {
      for (k in names(DATA_COMMANDS)) {
        at <- regexpr(DATA_COMMANDS[[k]], line, fixed = TRUE)
        if (at < 0 || (k == "merge" && name != "Run merge pipeline")) next
        seen[[k]] <- TRUE
        if (k == "reproduction") next  # quiet inside (checked in part 2)
        q <- regexpr("scripts/ci/quiet_step.sh", line, fixed = TRUE)
        if (q < 0 || q > at) problems <- c(problems, paste0(name, ": ", DATA_COMMANDS[[k]], " does not run through quiet_step.sh"))
        if (grepl("|", substr(line, 1, at), fixed = TRUE)) problems <- c(problems, paste0(name, ": ", DATA_COMMANDS[[k]], " is piped"))
      }
      if (grepl("\\btee\\b", line)) problems <- c(problems, paste0(name, ": tees output: ", line))
    }
    if (grepl("${{", s$run %||% "", fixed = TRUE)) problems <- c(problems, paste0(name, ": an expression inside run"))
    if (grepl("git tag|git push --tags|gh release (upload|edit|delete)", s$run %||% "")) problems <- c(problems, paste0(name, ": writes a tag"))
    if (grepl("^actions/cache@", s$uses %||% "")) problems <- c(problems, paste0(name, ": actions/cache saves after every build"))
  }
  for (s in ws$jobs$release$steps %||% list()) {
    if (grepl("${{", s$run %||% "", fixed = TRUE)) problems <- c(problems, paste0("release job, ", s$name, ": an expression inside run"))
    if (grepl("git tag|git push --tags|gh release (upload|edit|delete)", s$run %||% "")) problems <- c(problems, paste0("release job, ", s$name, ": writes a tag"))
  }
  problems <- c(problems, check_tokens(ws))
  for (k in names(seen)[!seen]) problems <- c(problems, paste("no step runs", DATA_COMMANDS[[k]]))
  get <- function(n) { x <- Filter(function(s) identical(s$name, n), st); if (length(x)) x[[1]] else list() }
  restore <- get("Restore R packages")
  if (!identical(restore$uses, "actions/cache/restore@v4") || !identical(restore[["if"]], "inputs.reference_release_tag == ''"))
    problems <- c(problems, "Restore R packages: a rebuild could start from a cached library")
  if (!grepl("cran${{ inputs.cran_snapshot_date || 'current' }}", restore$with$key %||% "", fixed = TRUE))
    problems <- c(problems, "Restore R packages: the key ignores the CRAN date")
  inputs <- (ws[["on"]] %||% ws[["TRUE"]])$workflow_dispatch$inputs
  defaults <- list(sections_release_tag = "syphilis-sections-latest", raw_data_release_tag = "data-raw-latest",
                   deps_release_tag = "data-managers-latest", jheem2_ref = "dev", force_update_spec = FALSE,
                   reference_release_tag = "", r_version = "release", cran_snapshot_date = "")
  for (k in names(defaults)) if (!identical(inputs[[k]]$default, defaults[[k]]))
    problems <- c(problems, sprintf("input %s: default is not '%s'", k, defaults[[k]]))
  c(problems, check_scenarios(st))
}

# The build job (installs, merge, validation, spec generation) holds a read-only
# token and keeps no checkout credentials; only the release job writes (the spec commit and the
# release), after checking the hold and the candidate's digest again, and it runs no R.
check_tokens <- function(ws) {
  problems <- character()
  b <- ws$jobs$build; r <- ws$jobs$release
  if (!identical(b$permissions, list(contents = "read"))) problems <- c(problems, "build job: its token can do more than read contents")
  for (s in b$steps) if (grepl("^actions/checkout@", s$uses %||% "") && !isFALSE(s$with[["persist-credentials"]]))
    problems <- c(problems, paste0("build job: '", s$name, "' keeps its credentials in the checkout"))
  if (any(grepl("git push", vapply(b$steps, function(s) s$run %||% "", ""), fixed = TRUE)))
    problems <- c(problems, "build job: pushes commits")
  if (is.null(r) || !identical(r$needs, "build") || !identical(r[["if"]], "needs.build.outputs.publish == 'true'") ||
      !identical(r$permissions, list(contents = "write")))
    return(c(problems, "release job: missing, or not limited to what the build hands over"))
  names <- vapply(r$steps, function(s) s$name %||% "", "")
  at <- function(n) match(n, names)
  if (anyNA(at(c("Check the publication hold", "Check they are the files the build made", "Auto-update spec", "Create versioned release"))) ||
      !(at("Check the publication hold") < at("Check they are the files the build made") &&
        at("Check they are the files the build made") < min(at("Auto-update spec"), at("Create versioned release"))))
    problems <- c(problems, "release job: the hold and the candidate's digest are not checked before it writes")
  if (at("Auto-update spec") < at("Create versioned release"))
    problems <- c(problems, "release job: the spec is pushed before the release exists")
  if (any(grepl("Rscript|install", vapply(r$steps, function(s) s$run %||% "", ""))))
    problems <- c(problems, "release job: runs R or installs packages while it can write")
  problems
}

# The workflow's conditions, evaluated: conjunctions of always(), success(), failure(),
# and <name> ==/!= '<value>'. Without a status function a step runs only on success.
evaluate <- function(condition, context, failed = FALSE) {
  if (is.null(condition)) return(!failed)
  terms <- trimws(strsplit(condition, "&&", fixed = TRUE)[[1]])
  status <- intersect(terms, c("always()", "success()", "failure()"))
  ok_status <- if (!length(status)) !failed else switch(status[[1]], "always()" = TRUE, "success()" = !failed, "failure()" = failed)
  ok_status && all(vapply(setdiff(terms, status), function(term) {
    m <- regmatches(term, regexec("^([A-Za-z0-9_.-]+) (==|!=) '([^']*)'$", term))[[1]]
    if (length(m) != 4L) stop("Cannot evaluate: ", term)
    v <- context[[m[[2]]]] %||% ""
    if (m[[3]] == "==") identical(v, m[[4]]) else !identical(v, m[[4]])
  }, logical(1)))
}
plan_context <- function(held, reference, ref) {
  out <- tempfile()
  env <- c(paste0("HELD=", held), paste0("REFERENCE=", reference), "RETAIN=", "PUBLISH=true",
           paste0("GIT_REF=", ref), paste0("GITHUB_OUTPUT=", out))
  stopifnot(system2("bash", "scripts/ci/publication_plan.sh", env = env, stdout = FALSE) == 0L)
  plan <- readLines(out); unlink(out)
  c(setNames(as.list(sub("^[^=]*=", "", plan)), paste0("steps.plan.outputs.", sub("=.*$", "", plan))),
    list("steps.hold.outputs.held" = held, "inputs.reference_release_tag" = reference, "github.ref" = ref,
         "steps.packages.outputs.cache-hit" = "false", "steps.validation.outputs.spec_update" = "true"))
}
HANDOVER <- c("Generate the updated spec", "Hand the release to the release job", "Upload the files for the release job")
PUBLISHING <- c("Save R packages", "Upload build artifacts", "Upload candidate manager", HANDOVER)
check_scenarios <- function(st) {
  problems <- character()
  ref <- "syphilis-manager-v2026.12.04"
  cases <- list(
    list("cleared, routine, main (Zoe's build)", plan_context("false", "", "refs/heads/main"),
         c("Save R packages", "Upload build artifacts", HANDOVER)),
    list("cleared, routine, another branch", plan_context("false", "", "refs/heads/feature"),
         c("Save R packages", "Upload build artifacts", "Upload candidate manager")),
    list("cleared, rebuild, main", plan_context("false", ref, "refs/heads/main"), character()),
    list("cleared, rebuild, another branch", plan_context("false", ref, "refs/heads/feature"), character()),
    list("held, routine, main", plan_context("true", "", "refs/heads/main"), character()),
    list("held, routine, another branch", plan_context("true", "", "refs/heads/feature"), character()),
    list("held, rebuild, main", plan_context("true", ref, "refs/heads/main"), character()))
  for (case in cases) {
    ran <- PUBLISHING[vapply(PUBLISHING, function(n) {
      s <- Filter(function(x) identical(x$name, n), st)
      length(s) == 1L && evaluate(s[[1]][["if"]], case[[2]])
    }, logical(1))]
    if (!setequal(ran, case[[3]]))
      problems <- c(problems, sprintf("%s: runs [%s], expected [%s]", case[[1]], paste(ran, collapse = ", "),
                                      paste(case[[3]], collapse = ", ")))
  }
  problems
}

p <- check_text(workflow)
expect("the workflow: data-bearing commands quiet, no tee, no expressions in run, defaults, cache and publishing conditions",
       !length(p), paste(p, collapse = "; "))
mutate <- function(from, to) {
  text <- readLines(workflow); hit <- grep(from, text, fixed = TRUE)
  stopifnot(length(hit) >= 1L)
  text[hit[[1]]] <- sub(from, to, text[hit[[1]]], fixed = TRUE)
  copy <- tempfile(fileext = ".yml"); writeLines(text, copy); copy
}
controls <- list(
  "the validation run without quiet_step" = mutate("bash scripts/ci/quiet_step.sh _ci_outputs/validation_report.txt \\", "\\"),
  "the merge's output teed" = mutate("bash scripts/ci/quiet_step.sh _ci_outputs/build_log.txt \\", "tee _ci_outputs/x < <(true); \\"),
  "a rebuild that updates the spec" = mutate("github.ref == 'refs/heads/main' && steps.hold.outputs.held == 'false' && inputs.reference_release_tag == '' && steps.validation.outputs.spec_update",
                                             "github.ref == 'refs/heads/main' && steps.hold.outputs.held == 'false' && steps.validation.outputs.spec_update"),
  "a build job that keeps its checkout credentials" = mutate("          persist-credentials: false", "          persist-credentials: true"),
  "a build job that can write" = mutate("      contents: read", "      contents: write"),
  "evidence uploaded for a rebuild" = mutate("always() && steps.hold.outputs.held == 'false' && steps.plan.outputs.evidence_artifact == 'true'",
                                             "always() && steps.hold.outputs.held == 'false'"),
  "a cache saved for a rebuild" = mutate(" && steps.plan.outputs.package_cache == 'true'", ""),
  "an expression inside run" = mutate("bash scripts/ci/check_reproduction.sh \"$REFERENCE_TAG\"", "bash scripts/ci/check_reproduction.sh \"${{ inputs.reference_release_tag }}\""),
  "a changed default" = mutate("default: 'data-raw-latest'", "default: 'data-raw-v2026.11.05'"))
controls[["the spec pushed before the release exists"]] <- local({
  text <- readLines(workflow)
  a <- grep("- name: Create versioned release", text, fixed = TRUE); b <- grep("- name: Auto-update spec", text, fixed = TRUE)
  stopifnot(length(a) == 1L, length(b) == 1L, a < b)
  copy <- tempfile(fileext = ".yml")
  writeLines(c(text[seq_len(a - 1L)], text[b:length(text)], text[a:(b - 1L)]), copy); copy
})
controls[["a rebuild restoring a cached library"]] <- local({
  text <- readLines(workflow); i <- grep("- name: Restore R packages", text, fixed = TRUE)
  j <- grep("if: inputs.reference_release_tag == ''", text, fixed = TRUE); j <- j[j > i][1]
  text[j] <- "        if: always()"; copy <- tempfile(fileext = ".yml"); writeLines(text, copy); copy
})
for (n in names(controls)) expect(paste("negative control caught:", n), length(check_text(controls[[n]])) > 0L)

# ---------------------------------------------------------------------------------------
# Part 2: the steps from the merge on, run with fabricated data
# ---------------------------------------------------------------------------------------
source("tests/helpers.R")
CANARIES <- readLines("tests/import/fixtures/syphilis_canaries.txt")
stopifnot(length(CANARIES) >= 5L)
TO_CONSOLE <- identical(Sys.getenv("SYPHILIS_STEPS_TO_CONSOLE"), "true")
printed_steps <- 0L
# SYPHILIS_TEST_BOX names a directory to keep the scenario workspaces in (for debugging).
box <- Sys.getenv("SYPHILIS_TEST_BOX", tempfile("syphilis-workflow-")); dir.create(box, showWarnings = FALSE)
bin <- file.path(box, "bin"); dir.create(bin)
real_rscript <- file.path(R.home("bin"), "Rscript")

writeLines(c(
  "#!/usr/bin/env bash",
  "# Stub Rscript (see tests/import/test_syphilis_workflow.R).",
  "case \"$*\" in",
  "  *syphilis.manager.merge.R*)",
  "    echo 'put data for CANARY-SYPH-COUNTY: 4815162342 rows'; echo 'Warning message: In put(): Fakesburg reconciliation'",
  "    echo 'fake_syph_total 9998887 (syph_canary_source)'",
  "    if [[ $FAKE_MERGE == fail ]]; then",
  "      echo 'Error in put.long.form(data = df) : location CANARY-SYPH-COUNTY has 9998887 rows'",
  "      echo 'Calls: source -> withVisible -> eval -> put.long.form'; echo 'Execution halted'; exit 1; fi",
  "    printf '%s' \"$FAKE_CANDIDATE\" > _ci_outputs/syphilis.manager.rdata; echo session > _ci_outputs/session_info.txt; exit 0 ;;",
  "  *run_validation.R*)",
  "    echo 'Loading manager from: _ci_outputs/syphilis.manager.rdata'; echo",
  "    if [[ $FAKE_VALIDATION == crash ]]; then echo 'Error in load(manager_path) : CANARY-SYPH-COUNTY bad'; echo 'Execution halted'; exit 1; fi",
  "    echo '=== STRUCTURAL VALIDATION ==='; echo",
  "    echo 'Checked 3 outcomes, 4 sources, 5 ontologies, 108 stratifications (120 total)'",
  "    case $FAKE_VALIDATION in",
  "      pass) echo 'Result: 120 passed, 0 failed'; echo; echo 'RESULT: PASS (no changes)'; code=0 ;;",
  "      additions) echo 'Result: 120 passed, 0 failed'; echo; echo 'WARNINGS:'; echo '  New dimension value CANARY-SYPH-COUNTY in Fakesburg'; echo",
  "                 echo 'RESULT: PASS with additions (1 warning, 0 notices — spec will be auto-updated)'; code=2 ;;",
  "      fail) echo 'Result: 118 passed, 2 failed'; echo; echo 'FAILURES:'; echo '  [ERROR] year lost values in fake_syph_total: 9998887'",
  "            echo '  [ERROR] location CANARY-SYPH-COUNTY missing'; echo; echo 'RESULT: FAIL (2 failures, 0 warnings)'; code=1 ;;",
  "      fail2) echo 'Result: 118 passed, 2 failed'; echo; echo 'FAILURES:'; echo '  [ERROR] year lost values in fake_syph_total: 9998887'",
  "            echo '  [ERROR] ontology Fakesburg changed'; echo; echo 'RESULT: FAIL (2 failures, 0 warnings)'; code=1 ;;",
  "    esac",
  "    echo; echo '=== DATA QUALITY REPORT ==='; echo '--- Dimension Value Sanity ---'",
  "    echo '  3 issue(s) found (2 known issue(s) suppressed):'",
  "    echo '  WARNING: Location dimension contains 1 unrecognized code(s): CANARY-SYPH-COUNTY'; echo '    at: diagnoses > Fakesburg'",
  "    echo '--- Marginal Consistency (via inspect.marginals) ---'",
  "    echo '  Outcomes checked: 10 (ok: 8, with discrepancies: 2, errors: 0)'",
  "    echo '    fake_syph_total: 4815162342 vs sum 9998887'",
  "    exit $code ;;",
  "  *generate_spec.R*)",
  "    echo 'Outcomes: 3 (syph_canary_source)'",
  "    printf '{\"metadata\": {\"generated_at\": \"fixture %s\"}}\\n' \"$FAKE_VALIDATION\" > data_processing/syphilis.manager/validation/syphilis_manager_spec.json ;;",
  "  *census/compare.R*)",
  "    echo 'Structural checks: CANARY-SYPH-COUNTY 9998887'; [[ -n $COMPARE_REPORT ]] && cp \"$COMPARE_REPORT\" \"$4\"; exit \"${COMPARE_STATUS:-0}\" ;;",
  "  *) exec \"$REAL_RSCRIPT\" \"$@\" ;;",
  "esac"), file.path(bin, "Rscript"))
writeLines(c(
  "#!/usr/bin/env bash",
  "# Stub for GNU /usr/bin/time -v -o <file> <command...>",
  "[[ $1 == -o ]] || exit 64; out=$2; shift 2; SECONDS=0; \"$@\"; rc=$?",
  "{ [[ $rc -ne 0 ]] && echo \"Command exited with non-zero status $rc\"",
  "  echo \"\tElapsed (wall clock) time (h:mm:ss or m:ss): 0:0$SECONDS.00\"",
  "  echo \"\tMaximum resident set size (kbytes): 2097152\"; } > \"$out\"",
  "exit $rc"), file.path(bin, "gnu-time"))
writeLines(c(
  "#!/usr/bin/env bash",
  "# Stub gh: the reference release on tfojo1/jheem_analyses; records every call.",
  "echo \"$*\" >> \"$GH_CALLS\"",
  "case \"$1 $2\" in",
  "  \"api repos/\"*) f=\"$GH_HOSTS/${2##*/tags/}.json\"; [[ -f \"$f\" ]] || exit 1",
  "    if [[ \"${3:-}\" == --jq ]]; then jq -r \"$4\" \"$f\"; else cat \"$f\"; fi ;;",
  "  \"release download\") tag=$3; shift 3; p= d=.",
  "    while (( $# )); do case $1 in --pattern) p=$2; shift 2;; --dir) d=$2; shift 2;; *) shift;; esac; done",
  "    mkdir -p \"$d\"; cp \"$GH_HOSTS/$tag/$p\" \"$d/\" ;;",
  "  \"release view\") exit 1 ;;",
  "  \"release create\") [[ -z \"$FAKE_RELEASE_FAILS\" ]] || { echo 'HTTP 502' >&2; exit 1; }; printf '%s\\n' \"$@\" > \"$GH_RELEASE\" ;;",
  "  *) echo \"stub gh: unexpected $*\" >&2; exit 2 ;;",
  "esac"), file.path(bin, "gh"))
Sys.chmod(file.path(bin, c("Rscript", "gnu-time", "gh")), "755")

# The made-up reference: a manager file and its validation report, listed as historical.
REF_TAG <- "syphilis-manager-v2026.12.04"
hosts <- file.path(box, "hosts"); dir.create(file.path(hosts, REF_TAG), recursive = TRUE)
writeLines("the published reference", file.path(hosts, REF_TAG, "syphilis.manager.rdata"))
ref_report <- c("=== STRUCTURAL VALIDATION ===", "", "Checked 3 outcomes, 4 sources, 5 ontologies, 108 stratifications (120 total)",
                "Result: 120 passed, 0 failed", "", "RESULT: PASS (no changes)", "", "=== DATA QUALITY REPORT ===",
                "--- Dimension Value Sanity ---", "  3 issue(s) found (2 known issue(s) suppressed):",
                "--- Marginal Consistency (via inspect.marginals) ---", "  Outcomes checked: 10 (ok: 8, with discrepancies: 2, errors: 0)")
writeLines(ref_report, file.path(hosts, REF_TAG, "validation_report.txt"))
sha <- function(f) digest::digest(file = f, algo = "sha256")
REF_SHA <- sha(file.path(hosts, REF_TAG, "syphilis.manager.rdata"))
jsonlite::write_json(list(tag_name = REF_TAG, assets = lapply(c("syphilis.manager.rdata", "validation_report.txt"), function(a)
  list(name = a, digest = paste0("sha256:", sha(file.path(hosts, REF_TAG, a)))))), file.path(hosts, paste0(REF_TAG, ".json")), auto_unbox = TRUE)
historical <- c("# fixture", vapply(c("syphilis.manager.rdata", "validation_report.txt"), function(a)
  paste(REF_TAG, a, "tfojo1/jheem_analyses", sha(file.path(hosts, REF_TAG, a)), sep = "\t"), ""))
# A Dec 9-like reference: built against the same (pre-update) spec, its validation found two
# structural failures; a rebuild must report them as the same, and any change as a difference.
REF9_TAG <- "syphilis-manager-v2026.12.09"
dir.create(file.path(hosts, REF9_TAG))
writeLines("the published reference, Dec 9 style", file.path(hosts, REF9_TAG, "syphilis.manager.rdata"))
writeLines(c("=== STRUCTURAL VALIDATION ===", "", "Checked 3 outcomes, 4 sources, 5 ontologies, 108 stratifications (120 total)",
             "Result: 118 passed, 2 failed", "", "FAILURES:", "  [ERROR] year lost values in fake_syph_total: 9998887",
             "  [ERROR] location CANARY-SYPH-COUNTY missing", "", "RESULT: FAIL (2 failures, 0 warnings)", "",
             "=== DATA QUALITY REPORT ===", "--- Dimension Value Sanity ---", "  3 issue(s) found (2 known issue(s) suppressed):",
             "--- Marginal Consistency (via inspect.marginals) ---", "  Outcomes checked: 10 (ok: 8, with discrepancies: 2, errors: 0)"),
           file.path(hosts, REF9_TAG, "validation_report.txt"))
jsonlite::write_json(list(tag_name = REF9_TAG, assets = lapply(c("syphilis.manager.rdata", "validation_report.txt"), function(a)
  list(name = a, digest = paste0("sha256:", sha(file.path(hosts, REF9_TAG, a)))))), file.path(hosts, paste0(REF9_TAG, ".json")), auto_unbox = TRUE)
historical <- c(historical, vapply(c("syphilis.manager.rdata", "validation_report.txt"), function(a)
  paste(REF9_TAG, a, "tfojo1/jheem_analyses", sha(file.path(hosts, REF9_TAG, a)), sep = "\t"), ""))

RUN_FROM <- which(vapply(steps, function(s) identical(s$name, "Run merge pipeline"), NA))
SPEC <- "data_processing/syphilis.manager/validation/syphilis_manager_spec.json"
run_scenario <- function(name, held, reference = "", ref = "refs/heads/main", merge = "ok", validation = "pass",
                         force = "false", compare = "good", release_fails = FALSE, push_fails = FALSE) {
  ws <- file.path(box, gsub("[^a-z0-9]+", "-", tolower(name))); dir.create(ws)
  git <- function(...) system2("git", c("-C", shQuote(ws), ...), stdout = FALSE, stderr = FALSE)
  for (d in c("scripts", "census", "validation")) file.symlink(file.path(root, d), file.path(ws, d))
  dir.create(file.path(ws, dirname(SPEC)), recursive = TRUE); writeLines('{"metadata": {"generated_at": "active"}}', file.path(ws, SPEC))
  dir.create(file.path(ws, ".github")); writeLines(historical, file.path(ws, ".github/historical-inputs.tsv"))
  writeLines(c("/scripts", "/census", "/validation", "/_ci_outputs/", "/_ci_inputs/", "/*.sh", "/*.out"), file.path(ws, ".gitignore"))
  remote <- file.path(box, paste0(basename(ws), ".git")); system2("git", c("init", "-q", "--bare", "-b", "main", shQuote(remote)))
  git("init", "-q", "-b", "main"); git("add", "-A"); git("-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q", "-m", "fixture")
  git("remote", "add", "origin", shQuote(remote)); git("push", "-q", "-u", "origin", "main")
  if (push_fails) { hook <- file.path(remote, "hooks", "pre-receive"); dir.create(dirname(hook), showWarnings = FALSE)
    writeLines(c("#!/bin/sh", "exit 1"), hook); Sys.chmod(hook, "755") }
  remote_before <- system2("git", c("-C", shQuote(remote), "rev-parse", "main"), stdout = TRUE)
  dir.create(file.path(ws, "_ci_outputs")); dir.create(file.path(ws, "_ci_inputs/deps"), recursive = TRUE)
  writeLines("deps", file.path(ws, "_ci_inputs/deps/surveillance.manager.rdata"))
  writeLines(c("sections_published_at=2026-12-04T16:48:26Z", "sections_exact=syphilis-sections-v2026.12.04",
               paste0("sections_files_sha256=", strrep("a", 64)), "raw_data_exact=data-raw-v2026.11.05",
               "deps_exact=data-managers-v2026.12.03", paste0("jheem2_commit=", strrep("b", 40)),
               paste0("locations_commit=", strrep("c", 40)), "r_version=4.6.2", "cran_snapshot=unpinned",
               paste0(sha(file.path(ws, "_ci_inputs/deps/surveillance.manager.rdata")), "  _ci_inputs/deps/surveillance.manager.rdata")),
             file.path(ws, "_ci_outputs/input_identity.txt"))
  candidate <- paste("fabricated candidate", name)
  cand_sha <- digest::digest(charToRaw(candidate), algo = "sha256", serialize = FALSE)
  rebuild <- nov5; relabelled <- nov5; relabelled$url <- list("changed")
  report <- compare_managers(nov5, if (compare == "good") rebuild else relabelled)
  ref_sha <- if (nzchar(reference)) sha(file.path(hosts, reference, "syphilis.manager.rdata")) else REF_SHA
  report$reproduction$reference_sha256 <- ref_sha; report$reproduction$candidate_sha256 <- cand_sha
  report_file <- file.path(ws, "compare_report.out"); write_report(report, report_file)

  context <- c(plan_context(held, reference, ref), list("inputs.force_update_spec" = force, "inputs.jheem2_ref" = "dev"))
  context[["steps.validation.outputs.spec_update"]] <- NULL
  job_env <- c(GH_TOKEN = "fixture", REPO = "CIPHER-Epi/jheem-data", DATA_REPO = "CIPHER-Epi/jheem-data",
               SECTIONS_RELEASE = "syphilis-sections-latest", RAW_RELEASE = "data-raw-latest", DEPS_RELEASE = "data-managers-latest",
               REFERENCE_TAG = reference, FORCE_UPDATE_SPEC = force, R_VERSION = "release", CRAN_SNAPSHOT_DATE = "")
  fixed_env <- c(PATH = paste(bin, Sys.getenv("PATH"), sep = ":"), REAL_RSCRIPT = real_rscript, GH_HOSTS = hosts,
                 GH_CALLS = file.path(ws, "gh_calls.out"), GH_RELEASE = file.path(ws, "gh_release.out"),
                 GITHUB_STEP_SUMMARY = file.path(ws, "summary.out"), GITHUB_SHA = strrep("0", 40), GITHUB_REF = ref,
                 FAKE_MERGE = merge, FAKE_VALIDATION = validation, FAKE_CANDIDATE = candidate,
                 COMPARE_REPORT = report_file, COMPARE_STATUS = "0", FAKE_RELEASE_FAILS = if (release_fails) "yes" else "")
  file.create(file.path(ws, c("summary.out", "gh_calls.out")))
  failed <- FALSE; ran <- character(); would_upload <- character(); failed_at <- NA_character_
  run_step <- function(s, i, extra_env = character()) {
    if (!evaluate(s[["if"]], context, failed)) return(invisible())
    if (!is.null(s$uses)) { if (grepl("upload-artifact", s$uses)) would_upload <<- c(would_upload, s$name); return(invisible()) }
    script <- gsub("/usr/bin/time -v -o", file.path(bin, "gnu-time -o"), s$run, fixed = TRUE)
    step_env <- vapply(s$env %||% list(), function(v) {
      v <- as.character(v); m <- regmatches(v, regexec("^\\$\\{\\{ ([^}]+) \\}\\}$", v))[[1]]
      if (length(m) == 2L) as.character(context[[trimws(m[[2]])]] %||% "") else v
    }, "")
    out <- file.path(ws, sprintf("step%02d.out", i)); f <- file.path(ws, sprintf("step%02d.sh", i)); writeLines(script, f)
    gh_out <- file.path(ws, sprintf("output%02d.out", i)); file.create(gh_out)
    env <- c(job_env, extra_env, step_env, fixed_env, GITHUB_OUTPUT = gh_out)
    old <- setwd(ws)
    code <- system2("env", c(paste0(names(env), "=", shQuote(env)), "bash", "-e", f), stdout = out, stderr = out)
    setwd(old)
    ran <<- c(ran, s$name)
    if (TO_CONSOLE) {  # what the build's job log would show for this step
      cat(sprintf("::group::%s / %s (exit %d)\n", name, s$name, code)); printed_steps <<- printed_steps + 1L
      writeLines(readLines(out)); cat("::endgroup::\n")
    }
    if (!is.null(s$id)) for (line in readLines(gh_out)) if (grepl("=", line, fixed = TRUE))
      context[[paste0("steps.", s$id, ".outputs.", sub("=.*$", "", line))]] <<- sub("^[^=]*=", "", line)
    if (code != 0L && !failed) { failed <<- TRUE; failed_at <<- s$name }
  }
  for (i in RUN_FROM:length(steps)) run_step(steps[[i]], i)
  # The release job, when the build hands over (its own hold step is tested in test_workflow_hold.R;
  # the hold is the build's here): the job's outputs as GitHub passes them, its steps in this workspace.
  if (!failed && identical(context[["steps.handover.outputs.publish"]], "true")) {
    for (k in c("publish", "build_date", "candidate_sha256", "spec_update", "spec_action"))
      context[[paste0("needs.build.outputs.", k)]] <- context[[paste0("steps.handover.outputs.", k)]] %||% ""
    release_env <- c(BUILD_DATE = context[["needs.build.outputs.build_date"]],
                     CANDIDATE_SHA256 = context[["needs.build.outputs.candidate_sha256"]],
                     SPEC_ACTION = context[["needs.build.outputs.spec_action"]], JHEEM2_REF = "dev")
    for (j in seq_along(release_steps)) if (!identical(release_steps[[j]]$id, "hold")) run_step(release_steps[[j]], 50L + j, release_env)
  }
  console <- unlist(lapply(list.files(ws, "^step[0-9]+\\.out$", full.names = TRUE), readLines))
  summary <- readLines(file.path(ws, "summary.out"))
  # A held or rebuild scenario's summary must be compact: append it to the job's own summary.
  if (TO_CONSOLE && nzchar(Sys.getenv("GITHUB_STEP_SUMMARY")) && !(held == "false" && reference == ""))
    cat(c(sprintf("### Scenario: %s", name), "", summary, ""), file = Sys.getenv("GITHUB_STEP_SUMMARY"), sep = "\n", append = TRUE)
  remote_after <- system2("git", c("-C", shQuote(remote), "rev-parse", "main"), stdout = TRUE)
  pushed <- if (identical(remote_before, remote_after)) character() else
    system2("git", c("-C", shQuote(remote), "diff", "--name-only", remote_before, remote_after), stdout = TRUE)
  calls <- readLines(file.path(ws, "gh_calls.out"))
  list(ws = ws, failed_at = failed_at, ran = ran, would_upload = would_upload, console = console, summary = summary,
       pushed = pushed, release = file.exists(file.path(ws, "gh_release.out")),
       writes = grep("^release (create|upload|edit|delete)|^api .*-X", calls, value = TRUE),
       commit_message = if (length(pushed)) system2("git", c("-C", shQuote(remote), "log", "-1", "--format=%B", "main"), stdout = TRUE) else "",
       local_log = function(f) { p <- file.path(ws, "_ci_outputs", f); if (file.exists(p)) readLines(p) else character() })
}
leaks <- function(lines) sum(vapply(CANARIES, function(c) sum(grepl(c, lines, fixed = TRUE)), 0))
matchable <- function(lines) sum(grepl("^(Error|Warning)( in .* )?: .*$|^.* [.][.][.] (ERROR|WARNING)$|^.*:[0-9]+: [A-Za-z0-9_]+: [A-Za-z0-9_]+$", lines))
common <- function(label, r, full_summary = FALSE) {
  expect(paste0(label, ": no made-up value or problem-matcher line in the job log"),
         leaks(r$console) == 0 && matchable(r$console) == 0, paste(head(r$console[grepl(paste(CANARIES, collapse = "|"), r$console)], 3), collapse = " | "))
  if (full_summary) expect(paste0(label, ": the summary shows the validation report (cleared routine build, as before)"), leaks(r$summary) > 0)
  else expect(paste0(label, ": no made-up value in the summary"), leaks(r$summary) == 0, paste(head(r$summary[grepl(paste(CANARIES, collapse = "|"), r$summary)], 2), collapse = " | "))
  if (!"Run merge pipeline" %in% r$ran || !is.na(r$failed_at) && r$failed_at == "Run merge pipeline") return(invisible())
  expect(paste0(label, ": the runner-local logs hold the made-up values (the check is not vacuous)"),
         leaks(c(r$local_log("build_log.txt"), r$local_log("validation_report.txt"))) > 0)
}
row <- function(r, label) grep(paste0("^\\| ", label, " \\|"), r$summary, value = TRUE)

r <- run_scenario("held routine main pass", held = "true")
common("held, routine, main, validation passes", r)
expect("held, routine, main: succeeds with a compact summary; no spec push, release or upload",
       is.na(r$failed_at) && any(grepl("compact summary", r$summary)) && !length(r$pushed) && !r$release && !length(r$writes) && !length(r$would_upload) &&
         grepl("pass; 120 checks, 120 passed, 0 failed", row(r, "Structural validation \\(active spec\\)")) &&
         grepl("3 issues; 2 known issues suppressed", row(r, "Data quality: dimension values")) &&
         grepl("10 outcomes checked; 8 ok, 2 with discrepancies, 0 errors", row(r, "Data quality: marginal consistency")) &&
         grepl("0:0[0-9].00 wall; 2.0 GiB", row(r, "Merge")), paste(r$failed_at, length(r$pushed), r$release))

r <- run_scenario("held routine main additions", held = "true", validation = "additions")
common("held, routine, main, additions", r)
expect("held, routine, main, additions: the spec is not pushed while held (it goes with the release); no release or upload",
       is.na(r$failed_at) && !length(r$pushed) && !r$release && !length(r$would_upload) && !("Auto-update spec" %in% r$ran),
       paste(r$failed_at, paste(r$pushed, collapse = ",")))

r <- run_scenario("held routine main force", held = "true", validation = "fail", force = "true")
expect("held, routine, main, regressions with force_update_spec: recorded as force_update, not pushed while held",
       is.na(r$failed_at) && !length(r$pushed) && grepl("force_update", row(r, "Spec")), paste(r$failed_at))

r <- run_scenario("cleared routine main pass", held = "false")
common("cleared, routine, main", r, full_summary = TRUE)
expect("cleared, routine, main: the release job releases (as before) with the validation report in its notes; evidence and the release files uploaded",
       is.na(r$failed_at) && r$release && setequal(r$would_upload, c("Upload build artifacts", "Upload the files for the release job")) &&
         !length(r$pushed) && leaks(readLines(file.path(r$ws, "gh_release.out"))) > 0 &&
         all(c("Hand the release to the release job", "Check they are the files the build made", "Create versioned release") %in% r$ran) &&
         any(grepl("syphilis-manager-v[0-9]{4}[.][0-9]{2}[.][0-9]{2}$", readLines(file.path(r$ws, "gh_release.out")))),
       paste(r$failed_at, paste(r$would_upload, collapse = ",")))

r <- run_scenario("cleared routine main additions", held = "false", validation = "additions")
common("cleared, routine, main, additions", r, full_summary = TRUE)
expect("cleared, routine, main, additions: the release job commits the regenerated spec (touching only the spec) and releases",
       is.na(r$failed_at) && identical(r$pushed, SPEC) && leaks(r$commit_message) == 0 && r$release &&
         "Generate the updated spec" %in% r$ran && "Auto-update spec" %in% r$ran &&
         any(grepl("^Release: syphilis-manager-v[0-9]{4}[.][0-9]{2}[.][0-9]{2}$", r$commit_message)),
       paste(r$failed_at, paste(r$pushed, collapse = ",")))
# If the release can't be made, the spec must stay as it was: pushed on its own, it would let the
# next build pass the same removal without anyone being told.
r <- run_scenario("cleared routine main force release fails", held = "false", validation = "fail", force = "true", release_fails = TRUE)
expect("cleared, routine, main, a removal accepted but the release fails: stops there; the spec is not pushed",
       identical(r$failed_at, "Create versioned release") && !r$release && !length(r$pushed) && !("Auto-update spec" %in% r$ran),
       paste(r$failed_at, paste(r$pushed, collapse = ",")))
r <- run_scenario("cleared routine main additions push fails", held = "false", validation = "additions", push_fails = TRUE)
expect("cleared, routine, main, the spec can't be pushed: fails, naming the release that was published",
       identical(r$failed_at, "Auto-update spec") && r$release && !length(r$pushed) &&
         any(grepl("^::error::syphilis-manager-v[0-9.]+ is published, but its spec change was not saved", r$console)),
       paste(r$failed_at))

r <- run_scenario("cleared routine branch pass", held = "false", ref = "refs/heads/feature")
common("cleared, routine, another branch", r, full_summary = TRUE)
expect("cleared, routine, another branch: uploads evidence and its candidate; no release or spec push",
       is.na(r$failed_at) && setequal(r$would_upload, c("Upload build artifacts", "Upload candidate manager")) && !r$release && !length(r$pushed))

r <- run_scenario("cleared rebuild main pass", held = "false", reference = REF_TAG)
common("cleared, rebuild, main", r)
expect("cleared, rebuild, main: reproduces; review findings as the reference's; no spec push, release, upload or gh write",
       is.na(r$failed_at) && grepl("yes; 9 of 9 requirements met", row(r, "Reproduces the reference")) &&
         grepl("yes; 0 of 13 counts differ", row(r, "Review findings as the reference's")) &&
         grepl(REF_SHA, row(r, "Reference"), fixed = TRUE) && !length(r$pushed) && !r$release && !length(r$writes) && !length(r$would_upload),
       paste(r$failed_at, row(r, "Reproduces the reference"), row(r, "Review findings as the reference's")))

r <- run_scenario("held rebuild main additions", held = "true", reference = REF_TAG, validation = "additions")
common("held, rebuild, main, additions against the active spec", r)
expect("held, rebuild, main, additions: the spec is not touched; findings differ; still reproduces",
       is.na(r$failed_at) && !length(r$pushed) && grepl("unchanged_rebuild", row(r, "Spec")) &&
         grepl("^\\| Review findings as the reference's \\| no;", row(r, "Review findings as the reference's")) && !length(r$writes))

r <- run_scenario("held rebuild regressions", held = "true", reference = REF_TAG, validation = "fail")
expect("held, rebuild, regressions against the active spec: recorded, not gating (the reproduction decides)",
       is.na(r$failed_at) && grepl("fail; 120 checks, 118 passed, 2 failed", row(r, "Structural validation \\(active spec\\)")) && !length(r$pushed))

r <- run_scenario("held rebuild dec9 same failures", held = "true", reference = REF9_TAG, validation = "fail")
common("held, rebuild of a Dec 9-like reference, same pre-update-spec failures", r)
expect("held, rebuild, the reference's own 2 failures found again: reproduces; findings the same, message by message; spec untouched",
       is.na(r$failed_at) && grepl("yes; 9 of 9 requirements met", row(r, "Reproduces the reference")) &&
         grepl("^\\| Review findings as the reference's \\| yes; 0 of 13 counts differ", row(r, "Review findings as the reference's")) &&
         grepl("failures: 2 same, 0 only here, 0 only in the reference", row(r, "Structural messages as the reference's"), fixed = TRUE) &&
         grepl("unchanged_rebuild", row(r, "Spec")) && !length(r$pushed) && !length(r$writes) && !length(r$would_upload),
       paste(r$failed_at, row(r, "Structural messages as the reference's")))

r <- run_scenario("held rebuild dec9 changed failure", held = "true", reference = REF9_TAG, validation = "fail2")
common("held, rebuild of a Dec 9-like reference, one failure changed", r)
expect("held, rebuild, one failure differs from the reference's: reported as a difference, not approved; still not gating",
       is.na(r$failed_at) && grepl("^\\| Review findings as the reference's \\| no;", row(r, "Review findings as the reference's")) &&
         grepl("failures: 1 same, 1 only here, 1 only in the reference", row(r, "Structural messages as the reference's"), fixed = TRUE) &&
         !length(r$pushed) && !length(r$writes),
       paste(r$failed_at, row(r, "Structural messages as the reference's")))

r <- run_scenario("held rebuild not reproduced", held = "true", reference = REF_TAG, compare = "relabelled")
common("held, rebuild, not reproduced", r)
expect("held, rebuild with changed metadata: fails at the reproduction check; compact failure summary; nothing written",
       identical(r$failed_at, "Check that the candidate reproduces the reference") && any(grepl("^## Build failed", r$summary)) &&
         any(grepl("FAIL Verified metadata equivalent", r$console)) && !length(r$pushed) && !length(r$writes) && !length(r$would_upload),
       paste(r$failed_at))

r <- run_scenario("held routine merge fails", held = "true", merge = "fail")
common("held, routine, the merge fails", r)
expect("held, routine, the merge fails: stops there; a fixed category; later steps skipped",
       identical(r$failed_at, "Run merge pipeline") && any(r$summary == "- Category: Another R error") &&
         !("Validate structure" %in% r$ran) && !length(r$writes), paste(r$failed_at))

r <- run_scenario("held routine validation crashes", held = "true", validation = "crash")
common("held, routine, the validation crashes", r)
expect("held, routine, the validation crashes: an error, not taken for regressions; compact failure summary",
       identical(r$failed_at, "Validate structure") && any(grepl("did not complete", r$console)) && !any(grepl("Structural regressions", r$console)) &&
         any(grepl("^- Category:", r$summary)), paste(r$failed_at))

r <- run_scenario("cleared routine main regressions", held = "false", validation = "fail")
common("cleared, routine, main, regressions", r, full_summary = TRUE)
expect("cleared, routine, main, regressions: stops; the detailed failure summary and evidence (as before); no release or push",
       identical(r$failed_at, "Validate structure") && identical(r$would_upload, "Upload build artifacts") && !r$release && !length(r$pushed),
       paste(r$failed_at, r$would_upload))

if (TO_CONSOLE) cat(sprintf("Build steps printed to this log: %d\n", printed_steps))
if (failures) { cat(failures, "syphilis workflow check(s) failed\n"); quit(save = "no", status = 1L) }
cat("Syphilis workflow checks passed\n")
