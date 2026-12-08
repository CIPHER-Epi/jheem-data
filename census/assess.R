# Assess a census build and write its summary for review.
# Usage (from the repository root):
#   Rscript census/assess.R <comparisons.json> <manifest.tsv> <work-dir> <summary.md>
# e.g. census/reference/2026-11-05-comparisons.json and census/reference/2026-11-05.tsv.
# <work-dir> holds what the build step wrote: inputs.tsv (census/check_inputs.R),
# report-expected.json and report-baseline.json (census/compare.R), the
# `/usr/bin/time -v` records merge-time.txt, compare-expected-time.txt and
# compare-baseline-time.txt, and environment.txt (key=value lines).
# Exits 1 unless the build reproduces the expected release and shows exactly the
# known changes from the baseline. The summary holds aggregate facts only.
# Links use GITHUB_SERVER_URL, GITHUB_REPOSITORY and CODE_SHA when set.

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 4L) {
  stop("Usage: Rscript census/assess.R <comparisons.json> <manifest.tsv> <work-dir> <summary.md>")
}
source("census/assessment.R")
reference <- read_json_file(args[[1]])
manifest <- read_manifest(args[[2]])
work <- args[[3]]
in_work <- function(name) file.path(work, name)

server <- Sys.getenv("GITHUB_SERVER_URL", "https://github.com")
repository <- Sys.getenv("GITHUB_REPOSITORY")
code_sha <- Sys.getenv("CODE_SHA")
release_link <- function(tag) {
  sprintf("[`%s`](%s/%s/releases/tag/%s)", tag, server, reference$source_repository, tag)
}
commit_link <- function(repo, sha) {
  if (!nzchar(sha)) return("not recorded")
  sprintf("[`%s@%s`](%s/%s/commit/%s)", repo, substr(sha, 1, 8), server, repo, sha)
}
code_link <- function(path) {
  if (!nzchar(repository) || !nzchar(code_sha)) return(sprintf("`%s`", path))
  sprintf("[`%s`](%s/%s/blob/%s/%s)", path, server, repository, code_sha, path)
}
yes_no <- function(x) if (isTRUE(x)) "yes" else "no"

# -- Gather -----------------------------------------------------------------------

inputs <- if (file.exists(in_work("inputs.tsv"))) {
  read.delim(in_work("inputs.tsv"), colClasses = "character")
} else NULL
inputs_ok <- !is.null(inputs) && nrow(inputs) > 0L && all(inputs$ok == "TRUE")

comparisons <- list()
for (role in c("expected", "baseline")) {
  path <- in_work(sprintf("report-%s.json", role))
  spec <- reference$comparisons[[role]]
  if (file.exists(path)) {
    observed <- report_outcome(read_json_file(path))
    result <- compare_outcome(observed, spec$outcome)
  } else {
    observed <- NULL
    result <- list(matches = FALSE, facts = character(), unexpected = "comparison did not complete",
                   missing = outcome_facts(spec$outcome))
  }
  comparisons[[role]] <- c(result, list(observed = observed, spec = spec,
                                        release = release_of(manifest, role),
                                        candidate_sha256 = if (file.exists(path))
                                          read_json_file(path)$reproduction$candidate_sha256 else NA))
}
evidence <- reproduction_evidence(comparisons$expected$observed, comparisons$expected$spec$outcome)
reproduced <- comparisons$expected$matches && all(evidence$ok)
v <- verdict(inputs_ok, reproduced, comparisons$baseline$matches)

# The structural differences from the baseline, each marked known (recorded for the
# hosted Nov 5 build) or not. A separate review item: not a failure of reproduction.
known_failures <- as_chr(comparisons$baseline$spec$outcome$structural_failures)
review_items <- comparisons$baseline$observed$structural_failures
review_known <- review_items %in% known_failures
review_text <- if (is.null(comparisons$baseline$observed)) {
  "\u274c the comparison did not complete"
} else if (!length(review_items)) {
  "none"
} else {
  paste(sprintf("%s %s", ifelse(review_known,
    "\U0001f50e known, recorded by the hosted Nov 5 build (published as a prerelease needing review); not a reproduction failure:",
    "\u274c not recorded for the hosted Nov 5 build:"), review_items), collapse = "<br>")
}

environment <- if (file.exists(in_work("environment.txt"))) {
  lines <- grep("=", readLines(in_work("environment.txt"), warn = FALSE), value = TRUE, fixed = TRUE)
  setNames(sub("^[^=]*=", "", lines), sub("=.*$", "", lines))
} else character()
env <- function(key) if (key %in% names(environment)) environment[[key]] else ""

resources <- lapply(c(merge = "merge-time.txt", expected = "compare-expected-time.txt",
                      baseline = "compare-baseline-time.txt"),
                    function(name) parse_time_v(in_work(name)))

# -- Write ------------------------------------------------------------------------

mark <- function(ok) if (isTRUE(ok)) "\u2705" else "\u274c"

describe <- function(observed) {
  if (is.null(observed)) return("did not complete")
  sprintf(paste0("%d of %d arrays differ, %.0f changed cells; verified metadata fields that differ: %s; ",
                 "structural checks: %d, differences: %d (see the review item)"),
          length(observed$array_differences), observed$arrays_compared, observed$changed_cells,
          if (length(observed$metadata_differences))
            paste(sprintf("`%s`", observed$metadata_differences), collapse = ", ") else "none",
          observed$structural_checks, length(observed$structural_failures))
}

comparison_section <- function(role) {
  c_ <- comparisons[[role]]
  ok <- c_$matches && (role != "expected" || all(evidence$ok))
  out <- c(sprintf("### %s %s", mark(ok), c_$spec$title), "",
           sprintf("Compared with %s. %s", release_link(c_$release), c_$spec$meaning), "")
  if (role == "expected") {
    out <- c(out, paste("Reproduction requirements, each checked on its own (the structural",
                        "comparison's pass/fail field is not used):"), "",
             "| Requirement | Observed | Result |", "|---|---|---|",
             sprintf("| %s | %s | %s |", evidence$requirement, evidence$observed,
                     vapply(evidence$ok, mark, "")), "")
  }
  out <- c(out, "Every fact the comparison states, against the recorded outcome:", "")
  if (c_$matches) {
    out <- c(out, "All observed, and nothing else:", "", sprintf("- %s", c_$facts))
  } else {
    if (length(c_$unexpected)) out <- c(out, "**Observed but not expected:**", "",
                                        sprintf("- %s", c_$unexpected), "")
    if (length(c_$missing)) out <- c(out, "**Expected but not observed:**", "",
                                     sprintf("- %s", c_$missing), "")
    matched <- setdiff(c_$facts, c_$unexpected)
    if (length(matched)) out <- c(out, "As expected:", "", sprintf("- %s", matched))
  }
  c(out, "")
}

hosted <- reference$hosted_build
headline <- c(reproduced = "Reproduced", not_reproduced = "Not reproduced",
              baseline_record_mismatch = "Reproduced, but the known-changes record does not match",
              inputs_differ = "Inputs differ")[[v$status]]

summary <- c(
  sprintf("## Census build: %s", headline), "",
  sprintf("**%s.** %s", headline, v$text), "",
  "| Check | Result |", "|---|---|",
  sprintf("| Inputs are the hosted Nov 5 build's (%s) | %s %s |",
          paste(sprintf("`%s`", unique(manifest$release)), collapse = ", "),
          mark(inputs_ok),
          if (is.null(inputs)) "not checked" else
            sprintf("%d of %d files match the recorded SHA-256", sum(inputs$ok == "TRUE"), nrow(inputs))),
  sprintf("| Reproduction of %s | %s %s |", release_link(comparisons$expected$release),
          mark(reproduced), paste(c(if (reproduced) "Reproduced:" else "**Not** reproduced:",
                                    sprintf("%s %s: %s", vapply(evidence$ok, mark, ""),
                                            evidence$requirement, evidence$observed)),
                                  collapse = "<br>")),
  sprintf("| Known changes from %s | %s %s %s |", release_link(comparisons$baseline$release),
          mark(comparisons$baseline$matches),
          if (comparisons$baseline$matches) "Exactly as the hosted Nov 5 build recorded:" else
            "**Not** as the hosted Nov 5 build recorded:",
          describe(comparisons$baseline$observed)),
  sprintf("| Review item: structural difference from %s | %s |", comparisons$baseline$release,
          review_text),
  sprintf("| SHIELD consumer check | \u23f3 **pending**: %s |", reference$consumers$SHIELD),
  "",
  comparison_section("expected"),
  comparison_section("baseline"),
  "### Inputs", "",
  sprintf("Downloaded from the dated public releases on `%s` by %s, which verifies each file's SHA-256 against %s (the digests the hosted build recorded); every file present is checked again here.",
          reference$source_repository, code_link("scripts/fetch-census-reference.sh"),
          code_link("census/reference/2026-11-05.tsv")), "",
  "| Input | Release | File | SHA-256 | Recorded by the hosted build |", "|---|---|---|---|---|",
  if (!is.null(inputs)) sprintf("| %s | %s | `%s` | `%s` | %s |", inputs$role,
                                 ifelse(is.na(inputs$release), "not in the manifest",
                                        vapply(inputs$release, release_link, "")), inputs$file,
                                 ifelse(is.na(inputs$sha256) | inputs$sha256 == "NA", "missing", inputs$sha256),
                                 ifelse(inputs$ok == "TRUE", "\u2705 same", "\u274c different")),
  "",
  "### Environment", "",
  "| | This run | Hosted Nov 5 build |", "|---|---|---|",
  sprintf("| Runner | %s | %s |", env("runner_image"), hosted$runner_image),
  sprintf("| R | %s | 4.4.2 |", env("r_version")),
  sprintf("| CRAN packages | Posit Package Manager snapshot %s | snapshot 2026-10-27 |", env("cran_snapshot")),
  vapply(c("jheem2", "locations", "distributions"), function(name) {
    sprintf("| %s | %s (version %s) | same commit |", name,
            commit_link(env(paste0(name, "_repository")), env(paste0(name, "_commit"))),
            env(paste0(name, "_version")))
  }, ""),
  sprintf("| Build code | %s | %s |", if (nzchar(repository) && nzchar(code_sha))
            commit_link(repository, code_sha) else "local",
          commit_link(reference$source_repository, hosted$commit)),
  "",
  "### Resources", "",
  "| Step | This run | Hosted Nov 5 build |", "|---|---|---|",
  sprintf("| Merge (%s) | %s | %s |", code_link("census/merge.R"), format_resources(resources$merge),
          format_resources(list(seconds = hosted$merge_seconds, max_rss_kib = hosted$merge_max_rss_kib))),
  sprintf("| Comparison with %s | %s | |", comparisons$expected$release, format_resources(resources$expected)),
  sprintf("| Comparison with %s | %s | |", comparisons$baseline$release, format_resources(resources$baseline)),
  "",
  "### Scope", "",
  sprintf("- Candidate SHA-256 `%s`. The file stays on the runner: it is not uploaded, cached, released or promoted.",
          comparisons$expected$candidate_sha256),
  "- File bytes are not compared with the published file: a manager records when it was built, so every build's digest differs. Reproduction is judged on the stored data (every array, cell by cell, including missing values) and the verified metadata fields; `creation.date`, `last.modified.date` and runtime methods are excluded.",
  "- The sections are the published ones; rebuilding sections from raw data is not tested here.",
  "- SHIELD, and any other application that uses the census, checks a candidate on its own side by digest. That check is pending for this candidate.",
  sprintf("- Code: %s, %s, %s, %s; expected outcomes: %s.", code_link("census/merge.R"),
          code_link("census/compare.R"), code_link("census/assessment.R"), code_link("validation"),
          code_link("census/reference/2026-11-05-comparisons.json")),
  ""
)
writeLines(summary, args[[4]])

cat(sprintf("Inputs: %s\n", if (inputs_ok) "the hosted Nov 5 build's" else "DIFFERENT or unchecked"))
for (role in names(comparisons)) {
  c_ <- comparisons[[role]]
  cat(sprintf("%s: %s\n", c_$spec$title, if (c_$matches) "as expected" else "NOT as expected"))
  for (fact in c_$unexpected) cat("  observed but not expected: ", fact, "\n", sep = "")
  for (fact in c_$missing) cat("  expected but not observed: ", fact, "\n", sep = "")
}
cat("SHIELD consumer check: pending (not run here)\n")
cat(sprintf("Verdict: %s. %s\n", v$status, v$text))
if (!v$passed) quit(save = "no", status = 1L)
