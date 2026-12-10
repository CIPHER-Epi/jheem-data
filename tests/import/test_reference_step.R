# manager-build.yml's "Check that the candidate reproduces the reference" step, run as the
# workflow runs it (its own script, bash -e), with a stub gh serving the reference from a
# fixture host and a stub census/compare.R that writes a given report and exits with a
# given status. The real validation/assess_reproduction.R decides. No jheem2, no network.
# Run from the repository root: Rscript tests/import/test_reference_step.R
source("tests/helpers.R")
root <- getwd()
step <- Filter(function(s) identical(s$name, "Check that the candidate reproduces the reference"),
               yaml::read_yaml(".github/workflows/manager-build.yml")$jobs$build$steps)
stopifnot(length(step) == 1L)
script <- step[[1]]$run

box <- tempfile("reference-step-"); dir.create(box)
bin <- file.path(box, "bin"); dir.create(bin)
real_rscript <- file.path(R.home("bin"), "Rscript")
writeLines(c("#!/usr/bin/env bash",
             "# Stub Rscript: census/compare.R copies $COMPARE_REPORT (if any) to its report path and",
             "# exits $COMPARE_STATUS; everything else runs the real Rscript.",
             'if [[ "$1" == census/compare.R ]]; then',
             '  [[ -n "${COMPARE_REPORT:-}" ]] && cp "$COMPARE_REPORT" "$4"',
             '  exit "${COMPARE_STATUS:-0}"',
             "fi",
             'exec "$REAL_RSCRIPT" "$@"'), file.path(bin, "Rscript"))
hosts <- file.path(box, "hosts"); dir.create(hosts)
writeLines(c("#!/usr/bin/env bash",
             "# Stub gh: the reference release on tfojo1/jheem_analyses, from $GH_HOSTS.",
             'case "$1 $2" in',
             '  "api repos/"*) f="$GH_HOSTS/${2##*/tags/}.json"; [[ -f "$f" ]] || exit 1; cat "$f" ;;',
             '  "release download") tag=$3; shift 3; p= d=.',
             '    while (( $# )); do case $1 in --pattern) p=$2; shift 2;; --dir) d=$2; shift 2;; *) shift;; esac; done',
             '    mkdir -p "$d"; cp "$GH_HOSTS/$tag/$p" "$d/" ;;',
             '  *) echo "stub gh: $*" >&2; exit 2 ;;',
             "esac"), file.path(bin, "gh"))
Sys.chmod(file.path(bin, c("Rscript", "gh")), "755")

TAG <- "census-manager-v2026.11.05"; FILE <- "census.manager.rdata"
dir.create(file.path(hosts, TAG))
writeLines("the published reference", file.path(hosts, TAG, FILE))
REF <- digest::digest(file = file.path(hosts, TAG, FILE), algo = "sha256")
jsonlite::write_json(list(tag_name = TAG, assets = list(list(name = FILE, digest = paste0("sha256:", REF)))),
                     file.path(hosts, paste0(TAG, ".json")), auto_unbox = TRUE)
list_file <- file.path(box, "historical-inputs.tsv")
writeLines(paste(TAG, FILE, "tfojo1/jheem_analyses", REF, sep = "\t"), list_file)

report_file <- function(reference, candidate, ref = REF, cand, edit = identity) {
  report <- compare_managers(reference, candidate)
  report$reproduction$reference_sha256 <- ref
  report$reproduction$candidate_sha256 <- cand
  path <- tempfile(fileext = ".json"); write_report(edit(report), path); path
}

# Run the step in a fresh workspace. Returns its exit status and reference_check.json.
run_step <- function(report, status, stale_report = NULL) {
  ws <- tempfile("ws-"); dir.create(file.path(ws, "_ci_outputs"), recursive = TRUE)
  for (d in c("scripts", "census", "validation")) file.symlink(file.path(root, d), file.path(ws, d))
  writeLines("the candidate", file.path(ws, "_ci_outputs", FILE))
  cand <- digest::digest(file = file.path(ws, "_ci_outputs", FILE), algo = "sha256")
  writeLines(sprintf("%s  _ci_outputs/%s", cand, FILE), file.path(ws, "_ci_outputs", "candidate_sha256.txt"))
  if (!is.null(stale_report)) file.copy(stale_report(cand), file.path(ws, "_ci_outputs", "reference_report.json"))
  writeLines(script, file.path(ws, "step.sh"))
  env <- c(PATH = paste(bin, Sys.getenv("PATH"), sep = ":"), REAL_RSCRIPT = real_rscript, GH_HOSTS = hosts,
           REFERENCE_TAG = TAG, MANAGER_FILE = FILE, REPO = "CIPHER-Epi/private-check", DATA_REPO = "CIPHER-Epi/jheem-data",
           HISTORICAL_INPUTS = list_file, GITHUB_STEP_SUMMARY = file.path(ws, "summary.md"),
           COMPARE_REPORT = if (is.null(report)) "" else report(cand), COMPARE_STATUS = as.character(status))
  old <- setwd(ws); on.exit(setwd(old))
  code <- system2("env", c(paste0(names(env), "=", shQuote(env)), "bash", "-e", "step.sh"), stdout = FALSE, stderr = FALSE)
  check <- file.path(ws, "_ci_outputs", "reference_check.json")
  list(code = code, check = if (file.exists(check)) jsonlite::read_json(check),
       sources = utils::read.delim(file.path(ws, "_ci_outputs", "input_sources.tsv"), colClasses = "character"))
}
rebuild <- nov5; rebuild$creation.date <- "2026-12-09"
relabelled <- nov5; relabelled$url <- list("changed")
failures <- 0L
expect <- function(name, ok) { cat(if (ok) "ok  " else "FAIL", name, "\n"); if (!ok) failures <<- failures + 1L }

good <- function(cand) report_file(nov5, rebuild, cand = cand)
r <- run_step(good, 0L)
expect("a complete, matching comparison passes the step and records it",
       r$code == 0L && isTRUE(r$check$reproduced) && identical(r$check$reference$sha256, REF) &&
         identical(r$sources$repository, "tfojo1/jheem_analyses") && identical(r$sources$kind, "historical"))
r <- run_step(good, 1L)
expect("the same report with a failed comparison (exit 1) fails the step", r$code != 0L && isFALSE(r$check$reproduced))
r <- run_step(NULL, 1L, stale_report = good)
expect("a crashed comparison fails the step, though an earlier report was left in place", r$code != 0L && isFALSE(r$check$reproduced))
r <- run_step(function(cand) report_file(nov5, relabelled, cand = cand), 0L)
expect("identical data with a changed URL fails the step", r$code != 0L && isFALSE(r$check$reproduced))
r <- run_step(function(cand) report_file(nov5, rebuild, cand = cand, edit = function(x) { x$arrays <- NULL; x }), 0L)
expect("a report without array counts (validate_candidate.R's form) fails the step", r$code != 0L)
r <- run_step(function(cand) report_file(nov5, rebuild, ref = strrep("b", 64), cand = cand), 0L)
expect("a report about another reference file fails the step", r$code != 0L)
r <- run_step(function(cand) report_file(nov5, rebuild, cand = strrep("d", 64)), 0L)
expect("a report about another candidate file fails the step", r$code != 0L)

if (failures) { cat(failures, "reference-step test(s) failed\n"); quit(save = "no", status = 1L) }
cat("Reference step tests passed\n")
