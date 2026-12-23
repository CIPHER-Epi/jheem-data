# Every step in .github/workflows that publishes (creates, uploads, moves or deletes a
# release, or uploads an artifact) is under the publication hold:
#   - in a build, it runs only when the build's hold step (id: hold) says the manager's kind
#     is not held (census-builds, hiv-builds or syphilis-builds);
#   - in a promotion, a hold step (census-promotion, hiv-promotion or syphilis-promotion)
#     that stops the job comes first.
# A step also publishes if a script it runs does (scripts/ci/*.sh, such as promote_manager.sh).
# Also: the build and promote workflows run only when dispatched (or called), and while
# held a build's run summary leaves out the data-quality detail. Each hold step is also
# run, in a sandbox, against a held, a cleared, a missing, an empty, a directory and an
# unreadable hold file, and without the helper: only the cleared policy may publish.
# The one commit a workflow pushes is the syphilis spec, in the release job, under the same hold.
# One upload is not publication from this repository: in manager-build.yml, a private
# caller may keep its candidate as its own artifact (retain_candidate). That step must be
# gated on the private-retention check (id: private, scripts/ci/private_retention.sh,
# which refuses unless GitHub reports the running repository private and not the source;
# tests/import/test_input_sources.sh runs it against each case).
# Run from the repository root: Rscript tests/import/test_workflow_hold.R
library(yaml)

gated <- function(step) grepl("steps.hold.outputs.held == 'false'", step[["if"]] %||% "", fixed = TRUE)
retained <- function(step) grepl("steps.private.outputs.retain == 'true'", step[["if"]] %||% "", fixed = TRUE)
`%||%` <- function(x, y) if (is.null(x)) y else x
WRITES <- "gh release (create|upload|delete|edit)"
publishing.scripts <- Filter(function(f) any(grepl(WRITES, readLines(f))),
                             list.files("scripts/ci", pattern = "\\.sh$", full.names = TRUE))
publishes <- function(step) {
  run <- step$run %||% ""
  # census_pair.sh verify only reads; its other commands write.
  run <- gsub("scripts/ci/census_pair.sh verify", "", run, fixed = TRUE)
  grepl(WRITES, run) || any(vapply(publishing.scripts, grepl, NA, x = run, fixed = TRUE)) ||
    grepl("^actions/upload-artifact", step$uses %||% "")
}
# The kind each workflow's hold step must ask about. The shared build asks for the census's
# own kind when it builds the census (CENSUS.KIND, run below for both managers).
CENSUS.KIND <- 'case "$MANAGER_DIR" in census.manager) kind=census-builds ;; *) kind=hiv-builds ;; esac'
build.kind <- function(name) switch(name,
  "manager-build.yml" = paste0(CENSUS.KIND, "\nif bash scripts/ci/publication_cleared.sh \"$kind\"; then"),
  "census-shield-check.yml" = "publication_cleared.sh census-builds",
  "publication_cleared.sh syphilis-builds")
promotion.kind <- function(name)
  paste("publication_cleared.sh", switch(name, "promote-census-manager.yml" = "census-promotion",
                                       "promote-hiv-surveillance-manager.yml" = "hiv-promotion", "syphilis-promotion"))
open.writes <- c("build-syphilis-manager.yml" = "Auto-update spec")
# Not publication: the jheem2 check's marker, one file naming the jheem2 commit it checked.
MARKER <- list(workflow = "check-jheem2-dev.yml", step = "Record the commit as checked",
               path = "${{ runner.temp }}/commit.txt")

check.workflows <- function(dir) {
  failures <- character()
  fail <- function(...) failures <<- c(failures, paste0(...))
  files <- list.files(dir, pattern = "\\.ya?ml$", full.names = TRUE)
  if (!length(files)) stop("No workflows in ", dir)
  checked <- 0L
  for (file in files) {
    name <- basename(file)
    workflow <- yaml::read_yaml(file)
    triggers <- workflow[["on"]] %||% workflow[["TRUE"]]
    trigger.names <- if (is.list(triggers)) names(triggers) else as.character(triggers)
    is.build <- grepl("^(build-.*-manager|manager-build)\\.yml$", name)
    is.promote <- grepl("^promote-.*-manager\\.yml$", name)
    if ((is.build || is.promote) && length(setdiff(trigger.names, c("workflow_dispatch", "workflow_call"))))
      fail(name, ": runs on ", paste(trigger.names, collapse = ", "), "; expected dispatch only")

    for (job.name in names(workflow$jobs)) {
      steps <- workflow$jobs[[job.name]]$steps
      if (is.null(steps)) next
      step.names <- vapply(steps, function(s) s$name %||% "", "")
      hold.build <- which(vapply(steps, function(s) identical(s$id, "hold") &&
                                   grepl(build.kind(name), s$run %||% "", fixed = TRUE), NA))
      private.check <- which(vapply(steps, function(s) identical(s$id, "private") &&
                                      identical(s[["if"]], "inputs.retain_candidate") &&
                                      identical(trimws(s$run %||% ""),
                                                'bash scripts/ci/private_retention.sh "$REPO" "$SOURCE_REPOSITORY"'), NA))
      hold.promote <- which(vapply(steps, function(s)
        grepl(promotion.kind(name), s$run %||% "", fixed = TRUE) &&
          grepl("exit 1", s$run %||% "", fixed = TRUE), NA))
      for (i in seq_along(steps)) {
        step <- steps[[i]]
        if (grepl("git push", step$run %||% "", fixed = TRUE) &&
            (!identical(unname(open.writes[name]), step.names[[i]]) || !length(hold.build) || hold.build[[1]] > i || !gated(step)))
          fail(name, ": '", step.names[[i]], "' pushes commits")
        if (!publishes(step)) next
        if (identical(name, MARKER$workflow) && identical(step.names[[i]], MARKER$step) &&
            identical(step$with$path, MARKER$path)) next
        checked <- checked + 1L
        if (is.promote) {
          if (!length(hold.promote) || hold.promote[[1]] > i)
            fail(name, ": '", step.names[[i]], "' publishes without a promotion hold step before it")
        } else if (retained(step) && !gated(step)) {
          if (!identical(name, "manager-build.yml") || !length(private.check) || private.check[[1]] > i ||
              !identical(workflow$jobs[[job.name]]$env$REPO, "${{ github.repository }}"))
            fail(name, ": '", step.names[[i]], "' keeps an artifact without the private-retention check before it")
        } else if (!length(hold.build) || hold.build[[1]] > i || !gated(step)) {
          fail(name, ": '", step.names[[i]], "' publishes without its builds hold")
        }
      }
      summary <- Filter(function(s) identical(s$name, "Summarize candidate for review"), steps)
      for (s in summary) {
        # Held or a reference rebuild: the compact summary (fixed fields only); CANDIDATE.md
        # only when the publication plan says "full" (a routine build once cleared).
        if (!grepl("scripts/ci/compact_summary.sh", s$run, fixed = TRUE) ||
            !grepl('if [[ "$DETAIL" == full ]]', s$run, fixed = TRUE) ||
            !identical(s$env$DETAIL, "${{ steps.plan.outputs.detail }}"))
          fail(name, ": the run summary is not compact unless the publication plan allows the full one")
      }
    }
  }
  # The syphilis build keeps its validation report (with the data-quality detail) on the
  # runner: the validation runs through scripts/ci/quiet_step.sh, and the report reaches
  # the run summary, and the failure summary its detail, only when the publication plan
  # says "full" (a routine build once cleared). tests/import/test_syphilis_workflow.R
  # checks the rest of that build's logging and publishing.
  syphilis <- file.path(dir, "build-syphilis-manager.yml")
  if (file.exists(syphilis)) {
    steps <- yaml::read_yaml(syphilis)$jobs$build$steps
    step <- function(name) { s <- Filter(function(s) identical(s$name, name), steps); if (length(s)) s[[1]] else list() }
    validate <- step("Validate structure"); summary <- step("Summarize the build"); failure <- step("Summarize the failure")
    plan <- "${{ steps.plan.outputs.detail }}"
    if (!grepl("bash scripts/ci/quiet_step.sh _ci_outputs/validation_report.txt", validate$run %||% "", fixed = TRUE) ||
        grepl("tee", validate$run %||% "", fixed = TRUE) ||
        !identical(summary$env$DETAIL, plan) || !grepl('if [[ "$DETAIL" == full ]]', summary$run %||% "", fixed = TRUE) ||
        !identical(failure$env$DETAIL, plan) || !grepl('[[ "$DETAIL" == full ]] && detail=(--detail)', failure$run %||% "", fixed = TRUE))
      fail("build-syphilis-manager.yml: the validation report or failure detail can reach the log or a held summary")
  }
  list(failures = failures, checked = checked, files = length(files))
}

# Run a hold step's script in a sandbox repository root holding the helper and a policy.
# Returns "publish" if the step lets publishing go ahead (a build step writes held=false;
# a promotion step exits 0), "held" if not.
# "held" is a policy that holds every kind, whatever the live one has cleared so far.
ALL.HELD <- "tests/import/fixtures/publication-hold-all"
policies <- c("held", "cleared", "missing", "empty", "directory", "unreadable", "no-helper")
run.hold.step <- function(script, policy, manager = "hiv.surveillance.manager") {
  box <- tempfile("hold-step-"); dir.create(file.path(box, ".github"), recursive = TRUE)
  if (policy != "no-helper") {
    dir.create(file.path(box, "scripts", "ci"), recursive = TRUE)
    file.copy("scripts/ci/publication_cleared.sh", file.path(box, "scripts", "ci"))
  }
  hold <- file.path(box, ".github", "publication-hold")
  switch(policy,
         held = file.copy(ALL.HELD, hold),
         "census-cleared" = writeLines(grep("^census-", readLines(ALL.HELD), value = TRUE, invert = TRUE), hold),
         "hiv-cleared" = writeLines(grep("^hiv-", readLines(ALL.HELD), value = TRUE, invert = TRUE), hold),
         "syphilis-cleared" = writeLines(grep("^syphilis-", readLines(ALL.HELD), value = TRUE, invert = TRUE), hold),
         cleared = , "no-helper" = writeLines("# every hold lifted (test fixture)", hold),
         missing = NULL,
         empty = file.create(hold),
         directory = dir.create(hold),
         unreadable = { writeLines("sections", hold); Sys.chmod(hold, "000") })
  on.exit({ Sys.chmod(hold, "600"); unlink(box, recursive = TRUE) })
  writeLines(script, step <- file.path(box, "step.sh"))
  output <- file.path(box, "output"); file.create(output)
  status <- withr.env(system2("bash", c("-e", shQuote(step)), stdout = FALSE, stderr = FALSE),
                      GITHUB_OUTPUT = output, GITHUB_STEP_SUMMARY = file.path(box, "summary"),
                      LATEST_TAG = "example-latest", MANAGER_DIR = manager, CONNECTION_TEST = "false", box = box)
  held.line <- readLines(output, warn = FALSE)
  if (any(held.line == "held=true") || any(held.line == "held=false")) {
    if (status == 0L && identical(held.line, "held=false")) "publish" else "held"
  } else if (status == 0L) "publish" else "held"
}
withr.env <- function(expr, ..., box) {
  vars <- c(...); old <- Sys.getenv(c(names(vars), "PUBLICATION_HOLD_FILE"), unset = NA)
  Sys.unsetenv("PUBLICATION_HOLD_FILE"); do.call(Sys.setenv, as.list(vars))
  here <- getwd(); setwd(box)
  on.exit({ setwd(here); for (n in names(old)) if (is.na(old[[n]])) Sys.unsetenv(n) else
    do.call(Sys.setenv, setNames(list(old[[n]]), n)) })
  expr
}
unreadable.testable <- local({
  f <- tempfile(); writeLines("x", f); Sys.chmod(f, "000")
  ok <- file.access(f, 4) != 0; Sys.chmod(f, "600"); unlink(f); ok
})
check.hold.steps <- function(steps) {
  problems <- character()
  for (name in names(steps)) for (policy in policies) {
    if (policy == "unreadable" && !unreadable.testable) next
    outcome <- run.hold.step(steps[[name]], policy)
    expected <- if (policy == "cleared") "publish" else "held"
    if (!identical(outcome, expected))
      problems <- c(problems, sprintf("%s with a %s hold file: %s, expected %s", name, policy, outcome, expected))
  }
  problems
}
hold.steps <- list()
for (file in list.files(".github/workflows", pattern = "\\.ya?ml$", full.names = TRUE)) {
  for (job in yaml::read_yaml(file)$jobs) for (step in job$steps) {
    if (grepl("publication_cleared.sh", step$run %||% "", fixed = TRUE)) {
      # A workflow may check again in another job (manager-build.yml's release job): the
      # same step, so running one of them below tests both.
      if (!is.null(hold.steps[[basename(file)]]) && !identical(hold.steps[[basename(file)]], step$run))
        stop(basename(file), ": its hold steps differ")
      hold.steps[[basename(file)]] <- step$run
    }
  }
}

result <- check.workflows(".github/workflows")
if (length(hold.steps) != 6L) result$failures <- c(result$failures,
  sprintf("found %d workflow hold steps; expected 6", length(hold.steps)))
result$failures <- c(result$failures, check.hold.steps(hold.steps))
# Each manager is cleared alone: a workflow's hold step lets its own manager publish when that
# manager's kinds are cleared, and stays held when another manager's are.
manager.steps <- list("manager-build.yml" = c(census = "census.manager", hiv = "hiv.surveillance.manager"),
                      "census-shield-check.yml" = c(census = "census.manager"),
                      "promote-census-manager.yml" = c(census = "census.manager"),
                      "build-syphilis-manager.yml" = c(syphilis = "syphilis.manager"),
                      "promote-hiv-surveillance-manager.yml" = c(hiv = "hiv.surveillance.manager"),
                      "promote-syphilis-manager.yml" = c(syphilis = "syphilis.manager"))
stopifnot(setequal(names(manager.steps), names(hold.steps)))
for (name in names(manager.steps)) for (group in names(manager.steps[[name]])) {
  manager <- manager.steps[[name]][[group]]
  for (cleared in c("census", "hiv", "syphilis")) {
    policy <- paste0(cleared, "-cleared")
    outcome <- run.hold.step(hold.steps[[name]], policy, manager)
    expected <- if (cleared == group) "publish" else "held"
    if (!identical(outcome, expected)) result$failures <- c(result$failures,
      sprintf("%s for %s with %s: %s, expected %s", name, manager, policy, outcome, expected))
  }
}
# Negative control: a caller that counts only a listed kind as held, and so takes a read
# error or a missing helper for clearance, must be caught.
lenient <- paste('bash scripts/ci/publication_cleared.sh hiv-builds || status=$?',
                 'if [[ "${status:-0}" -eq 1 ]]; then echo "held=true" >> "$GITHUB_OUTPUT";',
                 'else echo "held=false" >> "$GITHUB_OUTPUT"; fi', sep = "\n")
if (!length(check.hold.steps(list(lenient = lenient))))
  result$failures <- c(result$failures, "negative control: a caller that treats read errors as clearance was not caught")
# Build: an artifact, a release (with the census's second one) and the private caller's
# candidate (3); syphilis build: three artifacts and a release (4); the census SHIELD check:
# the result recorded on a release (1); each promotion: one step that deletes and recreates
# the latest release, or both for the census (3).
if (result$checked != 11L) result$failures <- c(result$failures,
  sprintf("found %d publishing steps; expected 11", result$checked))

# Negative control: the same workflows with one gate removed must fail.
control <- tempfile("workflows-"); dir.create(control)
invisible(file.copy(list.files(".github/workflows", full.names = TRUE), control))
build <- file.path(control, "manager-build.yml")
text <- readLines(build)
gate <- grep("if: always() && steps.hold.outputs.held == 'false'", text, fixed = TRUE)
stopifnot(length(gate) == 1L)
text[gate] <- "        if: always()"
writeLines(text, build)
if (!length(check.workflows(control)$failures))
  result$failures <- c(result$failures, "negative control: an ungated artifact upload was not caught")
# Negative control: the private caller's candidate upload without its check must fail.
writeLines(readLines(file.path(".github/workflows", "manager-build.yml")), build)
text <- readLines(build)
gate <- grep("if: success() && steps.private.outputs.retain == 'true'", text, fixed = TRUE)
stopifnot(length(gate) == 1L)
text[gate] <- "        if: success() && steps.private.outputs.retain == 'true' || true"
check <- grep("run: bash scripts/ci/private_retention.sh", text, fixed = TRUE)
stopifnot(length(check) == 1L)
text[check] <- '        run: echo "retain=true" >> "$GITHUB_OUTPUT"'
writeLines(text, build)
if (!length(check.workflows(control)$failures))
  result$failures <- c(result$failures, "negative control: a candidate upload without the private-retention check was not caught")

if (length(result$failures)) {
  cat(paste0("FAIL ", result$failures, "\n"), sep = "")
  quit(save = "no", status = 1L)
}
cat(sprintf(paste("Workflow publication hold checks passed (%d publishing steps in %d workflows; %d hold steps",
                  "run against %d policies%s; all three negative controls caught)\n"),
            result$checked, result$files, length(hold.steps),
            length(policies) - !unreadable.testable, if (unreadable.testable) "" else ", unreadable skipped as root"))
