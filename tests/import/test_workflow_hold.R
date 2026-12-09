# Every step in .github/workflows that publishes (creates, uploads, moves or deletes a
# release, or uploads an artifact) is under the publication hold:
#   - in a build, it runs only when the build's hold step (id: hold, kind manager-builds)
#     says the kind is not held;
#   - in a promotion, a hold step (kind manager-promotion) that stops the job comes first.
# Also: the build and promote workflows run only when dispatched (or called), and while
# held a build's run summary leaves out the data-quality detail.
# The one write left open is the syphilis spec commit (a structural spec, not a release).
# Run from the repository root: Rscript tests/import/test_workflow_hold.R
library(yaml)

gated <- function(step) grepl("steps.hold.outputs.held == 'false'", step[["if"]] %||% "", fixed = TRUE)
`%||%` <- function(x, y) if (is.null(x)) y else x
publishes <- function(step) {
  run <- step$run %||% ""
  grepl("gh release (create|upload|delete|edit)", run) ||
    grepl("^actions/upload-artifact", step$uses %||% "")
}
open.writes <- c("build-syphilis-manager.yml" = "Auto-update spec")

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
                                   grepl("publication_hold.sh manager-builds", s$run %||% "", fixed = TRUE), NA))
      hold.promote <- which(vapply(steps, function(s)
        grepl("publication_hold.sh manager-promotion", s$run %||% "", fixed = TRUE) &&
          grepl("exit 1", s$run %||% "", fixed = TRUE), NA))
      for (i in seq_along(steps)) {
        step <- steps[[i]]
        if (grepl("git push", step$run %||% "", fixed = TRUE) &&
            !identical(unname(open.writes[name]), step.names[[i]]))
          fail(name, ": '", step.names[[i]], "' pushes commits")
        if (!publishes(step)) next
        checked <- checked + 1L
        if (is.promote) {
          if (!length(hold.promote) || hold.promote[[1]] > i)
            fail(name, ": '", step.names[[i]], "' publishes without a promotion hold step before it")
        } else if (!length(hold.build) || hold.build[[1]] > i || !gated(step)) {
          fail(name, ": '", step.names[[i]], "' publishes without the manager-builds hold")
        }
      }
      summary <- Filter(function(s) identical(s$name, "Summarize candidate for review"), steps)
      for (s in summary) {
        if (!grepl("/^## Data quality$/,/^## Scope$/", s$run, fixed = TRUE) ||
            !identical(s$env$HELD, "${{ steps.hold.outputs.held }}"))
          fail(name, ": the run summary does not leave out the data-quality detail while held")
      }
    }
  }
  # The syphilis build prints its validation report (with the data-quality detail) to
  # the log and, on failure, to the summary: while held, only the structural part.
  syphilis <- file.path(dir, "build-syphilis-manager.yml")
  if (file.exists(syphilis)) {
    steps <- yaml::read_yaml(syphilis)$jobs$build$steps
    step <- function(name) Filter(function(s) identical(s$name, name), steps)[[1]]
    validate <- step("Validate structure"); failure <- step("Summarize the failure")
    if (!identical(validate$env$HELD, "${{ steps.hold.outputs.held }}") ||
        !grepl("sed '/^=== DATA QUALITY REPORT ===/,$d'", validate$run, fixed = TRUE) ||
        !identical(failure$env$HELD, "${{ steps.hold.outputs.held }}") ||
        !grepl("validation_structural.txt", failure$run, fixed = TRUE))
      fail("build-syphilis-manager.yml: the validation log or failure summary shows the data-quality detail while held")
  }
  list(failures = failures, checked = checked, files = length(files))
}

result <- check.workflows(".github/workflows")
# Build: an artifact and a release (2); syphilis build: two artifacts and a release (3);
# each promotion: one step that deletes and recreates the latest release (3).
if (result$checked != 8L) result$failures <- c(result$failures,
  sprintf("found %d publishing steps; expected 8", result$checked))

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

if (length(result$failures)) {
  cat(paste0("FAIL ", result$failures, "\n"), sep = "")
  quit(save = "no", status = 1L)
}
cat(sprintf("Workflow publication hold checks passed (%d publishing steps in %d workflows; negative control caught)\n",
            result$checked, result$files))
