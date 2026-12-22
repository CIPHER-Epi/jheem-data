# The HIV build's census input, from the manual dispatch to both census reads of the merge,
# without GitHub or data. The workflow files are read as YAML; the census value the dispatch
# passes is resolved through Build HIV Surveillance Manager's `with`; then the real steps run in
# a scratch workspace against a stub gh that serves made-up releases from two hosts and logs
# every lookup and download:
#   1. manager-build.yml's "Read the manager's build settings and check inputs" (config.sh's
#      CENSUS_DECLARATION reaches the later steps through GITHUB_ENV);
#   2. manager-build.yml's "Resolve the inputs";
#   3. data_processing/hiv.surveillance.manager/ci/inputs.sh, as the shared build runs it;
#   4. data_processing/hiv.surveillance.manager/ci/merge.sh, with a stub Rscript for its census
#      check and for the merge (which records the environment it was given); then the merge's
#      census statements (updated.data.aggregation.jheem.R: both reads, the first read's digest
#      and the check that the second read is the same bytes) are evaluated with that environment,
#      the shared reader (data_processing/census.manager/full_census_reads.R) and a stub
#      load.data.manager that records the file each read loads. The content checks are stubbed
#      here (the files are made up); they are tested on made-up managers elsewhere.
# The Full Census Manager check (check_census_input.R) needs jheem2; here a stub Rscript stands
# in for it (a made-up file saying "smaller census" is refused); the check itself is tested on
# made-up managers in data_processing/hiv.surveillance.manager/ci/test_check_census_input.R.
# What must hold:
#   - blank and unset census inputs use the one declaration (data_processing/census.manager/
#     FULL_CENSUS_RELEASE, whatever dated release it names), from the host
#     .github/historical-inputs.tsv gives it; with the declaration's tag line alone changed,
#     the historical fixture census-manager-v2026.11.05 is read from tfojo1/jheem_analyses as
#     census.manager.rdata, and a dated full product from the data repository as
#     full.census.manager.rdata;
#   - dated inputs, with or without a same-day suffix, are used as given;
#   - full-census-manager-latest, declared or given, is read as the dated release it was promoted
#     from, and both are recorded: once it is declared, promoting a newer census is enough for the
#     next build to use it. An alias that is missing or names no dated full census stops the build;
#   - census-manager-latest (the smaller census) and malformed inputs are refused before any
#     release is looked up;
#   - each read is verified, recorded with its host, and read only from its host: a missing
#     release or asset, or wrong bytes, stops inputs.sh, with no other host asked and no census
#     file handed on; the smaller census in place of the full one stops merge.sh before the
#     merge starts;
#   - both merge reads get the verified file, and only while its bytes are unchanged.
# Run from the repository root: Rscript tests/import/test_hiv_census_input.R (needs yaml, bash, jq)
# HIV_CENSUS_INPUT_EVIDENCE=<directory> keeps each traced build's records there (made-up content).
suppressPackageStartupMessages(library(yaml))
`%||%` <- function(a, b) if (is.null(a)) b else a
root <- normalizePath(".")
stopifnot(file.exists("data_processing/hiv.surveillance.manager/ci/inputs.sh"))
ALIAS <- "full-census-manager-latest"
OLD <- "tfojo1/jheem_analyses"; NEW <- "CIPHER-Epi/jheem-data"
DECLARATION <- "data_processing/census.manager/FULL_CENSUS_RELEASE"
MERGE.READS <- "data_processing/hiv.surveillance.manager/hiv.surveillance.processing.for.merging/updated.data.aggregation.jheem.R"
READER <- "data_processing/census.manager/full_census_reads.R"
Sys.unsetenv(c("FULL_CENSUS_MANAGER_FILE", "FULL_CENSUS_RELEASE", "CENSUS_MANAGER_CACHE_FILE", "CENSUS_MANAGER_SHARED_FILE"))
failures <- character()
check <- function(ok, what) {
    cat(sprintf("%s %s\n", if (isTRUE(ok)) "ok  " else "FAIL", what))
    if (!isTRUE(ok)) failures <<- c(failures, what)
}
triggers <- function(w) w[["on"]] %||% w[["TRUE"]]   # YAML 1.1 reads the key `on` as TRUE
read.workflow <- function(f) yaml::read_yaml(file.path(".github/workflows", f))

# 1. The workflows: the manual input, the caller's `with`, the shared build's env and steps ------
hiv <- read.workflow("build-hiv-surveillance-manager.yml")
dispatch.input <- triggers(hiv)$workflow_dispatch$inputs$census_release_tag
passed <- hiv$jobs$build$with$census_release_tag
mb <- read.workflow("manager-build.yml")
steps <- mb$jobs$build$steps
step <- function(name) { s <- Filter(function(x) identical(x$name, name), steps); stopifnot(length(s) == 1L); s[[1]] }
settings.step <- step("Read the manager's build settings and check inputs")
resolve.step <- step("Resolve the inputs")
inputs.step <- step("Download and verify the baseline and other inputs")
merge.step <- step("Build isolated candidate and measure Linux resources")
check(identical(dispatch.input$required, FALSE) && identical(dispatch.input$default, ""),
      "the manual census input is optional and blank by default")
check(identical(passed, "${{ inputs.census_release_tag }}"),
      "Build HIV Surveillance Manager passes the census input on as given (no alias put in its place)")
check(identical(mb$jobs$build$env$CENSUS_RELEASE, "${{ inputs.census_release_tag }}") &&
      !any(vapply(steps, function(s) "CENSUS_RELEASE" %in% names(s$env), logical(1))),
      "the shared build gives every step the census input unchanged")
check(grepl('bash "data_processing/$MANAGER_DIR/ci/inputs.sh"', inputs.step$run, fixed = TRUE) &&
      grepl('bash "data_processing/$MANAGER_DIR/ci/merge.sh"', merge.step$run, fixed = TRUE) &&
      which(vapply(steps, function(s) identical(s$name, resolve.step$name), TRUE)) <
          which(vapply(steps, function(s) identical(s$name, "Install system and R dependencies"), TRUE)),
      "the shared build resolves inputs before installing anything, then runs inputs.sh and merge.sh")
callers <- Filter(function(f) any(vapply(read.workflow(f)$jobs, function(j) identical(j$uses, "./.github/workflows/manager-build.yml"), TRUE)),
                  list.files(".github/workflows", pattern = "\\.ya?ml$"))
census.callers <- Filter(function(f) any(vapply(read.workflow(f)$jobs, function(j) !is.null(j$with$census_release_tag), TRUE)), callers)
check(identical(census.callers, "build-hiv-surveillance-manager.yml"),
      "only the HIV build passes a census input to the shared build (the census build's baseline is separate)")
resolve.dispatch <- function(dispatch) {   # what the caller passes for given dispatch inputs
    m <- regmatches(passed, regexec("^\\$\\{\\{ inputs\\.([a-z_]+) \\}\\}$", passed))[[1]]
    stopifnot(length(m) == 2L)
    dispatch[[m[[2]]]] %||% ""
}

# 2. The real historical list: the declaration is a historical input from the original host ------
sh <- function(script, env = character(), dir = root) {   # env: named values, quoted for the shell
    out <- suppressWarnings(system2("bash", c("-c", shQuote(paste("cd", shQuote(dir), "&&", script))),
                                    stdout = TRUE, stderr = TRUE, env = if (length(env)) paste0(names(env), "=", shQuote(env)) else character()))
    list(ok = is.null(attr(out, "status")), out = out)
}
declared <- sh(paste("source scripts/ci/manager_build.sh && declared_full_census_release", DECLARATION))$out
host <- sh(paste("source scripts/ci/manager_build.sh && input_host", shQuote(declared)), c(DATA_REPO = NEW, PATH = "/nonexistent:/usr/bin:/bin:/sbin"))
listed <- read.delim(".github/historical-inputs.tsv", header = FALSE, comment.char = "#", colClasses = "character")
row <- listed[listed$V1 == declared, ]
asset.of <- function(tag) if (startsWith(tag, "full-")) "full.census.manager.rdata" else "census.manager.rdata"
# Where the committed declaration is read from: its listed repository, or the data repository.
DECLARED <- list(tag = declared, exact = if (declared == ALIAS) "full-census-manager-v2027.01.15" else declared, asset = asset.of(declared), repo = if (nrow(row)) row$V3[[1]] else NEW,
                 kind = if (nrow(row)) "historical" else "new")
cat(sprintf("Declared census release: %s (%s input on %s, as %s)\n", declared, DECLARED$kind, DECLARED$repo, DECLARED$asset))
check(host$ok && identical(host$out, paste(DECLARED$kind, DECLARED$repo)) &&
      (!nrow(row) || (nrow(row) == 1L && identical(row$V2, DECLARED$asset) && identical(row$V3, OLD))),
      "the committed declaration names one full census release; if listed, with exactly its asset on tfojo1/jheem_analyses")
HISTORICAL <- "census-manager-v2026.11.05"   # fixture: the declared release before any change, listed as historical
hist.row <- listed[listed$V1 == HISTORICAL, ]
check(nrow(hist.row) == 1L && identical(hist.row$V2, "census.manager.rdata") && identical(hist.row$V3, OLD),
      "census-manager-v2026.11.05 is listed with one asset, census.manager.rdata, on tfojo1/jheem_analyses")

# 3. Made-up releases on both hosts, a stub gh and a stub Rscript ------
tmp <- tempfile("hiv-census-input-"); dir.create(file.path(tmp, "bin"), recursive = TRUE)
slug <- function(repo) sub("/", "__", repo, fixed = TRUE)
sha <- function(file) sub(" .*", "", system2("sha256sum", shQuote(file), stdout = TRUE))
release <- function(repo, tag, assets, body = "", digests = list()) {   # assets: name = content
    d <- file.path(tmp, "hosts", slug(repo), tag); dir.create(d, recursive = TRUE, showWarnings = FALSE)
    listing <- lapply(names(assets), function(n) {
        if (file.exists(assets[[n]])) file.copy(assets[[n]], file.path(d, n), overwrite = TRUE) else writeLines(assets[[n]], file.path(d, n))
        list(name = n, digest = paste0("sha256:", digests[[n]] %||% sha(file.path(d, n))))
    })
    jsonlite::write_json(list(tag_name = tag, body = body, assets = listing), file.path(d, "release.json"), auto_unbox = TRUE)
}
hosted <- function(repo, tag, asset) file.path(tmp, "hosts", slug(repo), tag, asset)
movement <- file.path(tmp, "movement.tar.gz")
dir.create(file.path(tmp, "m/data_raw/movement/county.to.county"), recursive = TRUE)
writeLines("made-up flows", file.path(tmp, "m/data_raw/movement/county.to.county/a.txt"))
system2("tar", c("-czf", movement, "-C", file.path(tmp, "m"), "data_raw"))
FULL <- function(tag) paste("full census, made up, as released in", tag)
for (repo in c(OLD, NEW)) {   # every routine input on the data repository only
    if (repo == NEW) {
        release(NEW, "hiv-sections-latest", list(SHA256SUMS.txt = "sums"), "**Snapshot:** `hiv-sections-v2027.01.01`")
        release(NEW, "hiv-sections-v2027.01.01", list(SHA256SUMS.txt = "sums"))
        release(NEW, "hiv-surveillance-manager-latest", list(surveillance.manager.rdata = "baseline"), "**Promoted from:** `hiv-surveillance-manager-v2027.01.02`")
        release(NEW, "hiv-surveillance-manager-v2027.01.02", list(surveillance.manager.rdata = "baseline"))
    }
    # The raw data and syphilis manager: on the data repository, and on the original host, where
    # config.sh's SHARED_INPUTS_REPO reads them until syphilis moves (tests/import/test_hiv_inputs.sh).
    release(repo, "data-raw-latest", list(`data-raw-movement.tar.gz` = movement), "**Points to:** `data-raw-v2027.01.01`")
    release(repo, "data-raw-v2027.01.01", list(`data-raw-movement.tar.gz` = movement))
    release(repo, "syphilis-manager-latest", list(syphilis.manager.rdata = "syphilis"), "**Promoted from:** `syphilis-manager-v2027.01.02`")
    release(repo, "syphilis-manager-v2027.01.02", list(syphilis.manager.rdata = "syphilis"))
    # Both hosts publish both aliases; neither may ever be read.
    release(repo, "census-manager-latest", list(census.manager.rdata = "smaller census, made up"), "**Promoted from:** `census-manager-v2027.02.01`")
    release(repo, "full-census-manager-latest", list(full.census.manager.rdata = FULL("full-census-manager-v2027.01.15")),
            "**Promoted from:** `full-census-manager-v2027.01.15`")
}
release(OLD, "census-manager-v2026.11.05", list(census.manager.rdata = FULL("census-manager-v2026.11.05")))
# The same tag on the data repository, with identical bytes: never read in place of the original host.
release(NEW, "census-manager-v2026.11.05", list(census.manager.rdata = FULL("census-manager-v2026.11.05")))
release(NEW, "full-census-manager-v2027.01.15", list(full.census.manager.rdata = FULL("full-census-manager-v2027.01.15")))
release(NEW, "full-census-manager-v2027.01.15.2", list(full.census.manager.rdata = FULL("full-census-manager-v2027.01.15.2")))
release(OLD, "full-census-manager-v2027.01.16", list(full.census.manager.rdata = FULL("full-census-manager-v2027.01.16")))  # only on OLD
release(NEW, "census-manager-v2027.02.01", list(census.manager.rdata = "smaller census, made up"))   # after the switch
release(NEW, "full-census-manager-v2027.02.02", list(census.manager.rdata = "smaller census, made up"))  # no full asset
release(NEW, "full-census-manager-v2027.02.03", list(full.census.manager.rdata = "smaller census, made up"))  # smaller as full
release(NEW, "full-census-manager-v2027.02.04", list(full.census.manager.rdata = FULL("full-census-manager-v2027.02.04")),
        digests = list(full.census.manager.rdata = strrep("0", 64)))   # bytes differ from the published digest
# The committed declaration, on the host it is read from (if no fixture above is that release)
if (!file.exists(hosted(DECLARED$repo, DECLARED$tag, DECLARED$asset)))
    release(DECLARED$repo, DECLARED$tag, stats::setNames(list(FULL(DECLARED$tag)), DECLARED$asset))
list.file <- file.path(tmp, "historical-inputs.tsv")
historical.rows <- unique(rbind(c(HISTORICAL, "census.manager.rdata", OLD),
                                if (DECLARED$kind == "historical") c(DECLARED$tag, DECLARED$asset, OLD)))
writeLines(c("# made-up list: the real list's census rows, with the made-up files' digests",
             apply(historical.rows, 1, function(x) paste(c(x, sha(hosted(x[[3]], x[[1]], x[[2]]))), collapse = "\t"))), list.file)
writeLines(c('#!/usr/bin/env bash',
  '# Stub gh: made-up releases; logs "<host> <tag>" for each lookup or download.',
  'box=$GH_STUB_BOX',
  'case "$1 $2" in',
  '  "api repos/"*)',
  '    path=${2#repos/}; jqf=""; [[ "${3:-}" == --jq ]] && jqf=$4',
  '    repo=${path%%/releases/*}; tag=${path##*/tags/}; echo "$repo $tag" >> "$box/calls"',
  '    f="$box/hosts/$(printf "%s" "$repo" | sed "s#/#__#")/$tag/release.json"',
  '    [[ -f "$f" ]] || { echo "HTTP 404: Not Found" >&2; exit 1; }',
  '    if [[ -n "$jqf" ]]; then jq -r "$jqf" "$f"; else cat "$f"; fi ;;',
  '  "release download")',
  '    tag=$3; shift 3; repo= pattern= dir=.',
  '    while (( $# )); do case $1 in --repo) repo=$2; shift 2;; --pattern) pattern=$2; shift 2;; --dir) dir=$2; shift 2;; *) shift;; esac; done',
  '    echo "$repo $tag download" >> "$box/calls"',
  '    src="$box/hosts/$(printf "%s" "$repo" | sed "s#/#__#")/$tag/$pattern"',
  '    [[ -f "$src" ]] || { echo "no asset $pattern" >&2; exit 1; }',
  '    mkdir -p "$dir"; cp "$src" "$dir/" ;;',
  '  "release view")',
  '    tag=$3; repo=$5; echo "$repo $tag" >> "$box/calls"',
  '    f="$box/hosts/$(printf "%s" "$repo" | sed "s#/#__#")/$tag/release.json"',
  '    [[ -f "$f" ]] || { echo "release not found" >&2; exit 1; }',
  '    jq -r .body "$f" ;;',
  '  *) echo "stub gh: unexpected $*" >&2; exit 2 ;;',
  'esac'), file.path(tmp, "bin", "gh"))
writeLines(c('#!/usr/bin/env bash',
  '# Stub Rscript: the census check (a made-up "smaller census" is refused) and the merge (records its environment).',
  'if [[ "$1" == data_processing/hiv.surveillance.manager/ci/check_census_input.R ]]; then',
  '  echo "$2" >> "$GH_STUB_BOX/checked"',
  '  if grep -q "smaller census" "$2"; then echo "$(basename "$2") is not the Full Census Manager (stub)" >&2; exit 1; fi',
  '  echo "Census input $(basename "$2"): the Full Census Manager (stub)"; exit 0',
  'elif [[ "$1" == -e ]]; then',
  '  env | grep -E "^(CENSUS_MANAGER_CACHE_FILE|CENSUS_MANAGER_SHARED_FILE|COUNTY_TO_COUNTY_DIR)=" > "$GH_STUB_BOX/merge_env"; exit 0',
  'fi',
  'echo "stub Rscript: unexpected $*" >&2; exit 2'), file.path(tmp, "bin", "Rscript"))
Sys.chmod(file.path(tmp, "bin", c("gh", "Rscript")), "755")

# 4. One manual build: the four steps in a scratch workspace ------
copied <- c("scripts/ci/manager_build.sh", DECLARATION, MERGE.READS, READER,
            file.path("data_processing/hiv.surveillance.manager/ci", c("config.sh", "inputs.sh", "merge.sh", "check_census_input.R")))
read.env <- function(file) {   # KEY=value lines, as GitHub reads GITHUB_ENV
    if (!file.exists(file)) return(character())
    lines <- readLines(file); stats::setNames(sub("^[^=]*=", "", lines), sub("=.*$", "", lines))
}
build <- function(name, dispatch, declaration.tag = NULL, after.inputs = NULL) {
    work <- file.path(tmp, "work", name)
    for (f in copied) { dir.create(file.path(work, dirname(f)), recursive = TRUE, showWarnings = FALSE); file.copy(f, file.path(work, f)) }
    if (!is.null(declaration.tag)) {   # change only the declaration's tag line
        d <- readLines(file.path(work, DECLARATION)); tag.line <- grep("^[^#[:space:]]", d)
        stopifnot(length(tag.line) == 1L); d[tag.line] <- declaration.tag; writeLines(d, file.path(work, DECLARATION))
    }
    dir.create(file.path(work, "_ci_outputs"))
    for (f in c("_ci_outputs/input_identity.txt", "_ci_outputs/build_info_rows.md", "github_env")) file.create(file.path(work, f))
    for (f in c("calls", "checked", "merge_env")) unlink(file.path(tmp, f))
    census <- resolve.dispatch(dispatch)
    # The shared build's job environment for this dispatch (the census input as the caller passes it)
    base <- c(PATH = paste0(file.path(tmp, "bin"), ":", Sys.getenv("PATH")), GH_STUB_BOX = tmp,
              GITHUB_ENV = file.path(work, "github_env"), GITHUB_WORKSPACE = work,
              REPO = NEW, DATA_REPO = NEW, SOURCE_REPOSITORY = NEW, SOURCE_REF = "",
              MANAGER_DIR = "hiv.surveillance.manager", SECTIONS_RELEASE = "hiv-sections-latest",
              BASELINE_TAG = "hiv-surveillance-manager-latest", REFERENCE_TAG = "", RAW_RELEASE = "data-raw-latest",
              CENSUS_RELEASE = census, SYPHILIS_CONSUMER_RELEASE = "syphilis-manager-latest",
              HISTORICAL_INPUTS = list.file)
    with.env <- function() { e <- read.env(file.path(work, "github_env")); c(base[setdiff(names(base), names(e))], e) }
    calls <- function() if (file.exists(file.path(tmp, "calls"))) readLines(file.path(tmp, "calls")) else character()
    r <- list(census = census, settings = sh(settings.step$run, base, work))
    r$resolve <- if (r$settings$ok) sh(resolve.step$run, with.env(), work)
    r$resolve.calls <- calls(); unlink(file.path(tmp, "calls"))
    # inputs.sh runs whatever the resolve step found, to show it refuses on its own too
    r$inputs <- if (r$settings$ok) sh('bash "data_processing/$MANAGER_DIR/ci/inputs.sh"', with.env(), work)
    r$input.calls <- calls()
    r$env <- read.env(file.path(work, "github_env"))
    r$identity <- read.env(file.path(work, "_ci_outputs/input_identity.txt"))
    r$sources <- if (file.exists(file.path(work, "_ci_outputs/input_sources.tsv")))
        read.delim(file.path(work, "_ci_outputs/input_sources.tsv"), colClasses = "character")
    r$census.files <- list.files(file.path(work, "_ci_inputs/census"))
    if (!is.null(after.inputs)) after.inputs(work)
    if (r$inputs$ok) {
        r$merge <- sh('bash "data_processing/$MANAGER_DIR/ci/merge.sh"', with.env(), work)
        merge.env <- read.env(file.path(tmp, "merge_env"))
        reads <- character()
        if (length(merge.env)) {   # the merge's census statements, with the environment merge.sh gave it
            old <- Sys.getenv(names(merge.env), unset = NA); do.call(Sys.setenv, as.list(merge.env))
            scope <- new.env(parent = globalenv())
            sys.source(file.path(work, READER), envir = scope)   # the merge's source() of the reader
            scope$load.data.manager <- function(file, name = NULL, ...) { reads <<- c(reads, file); list() }
            scope$require.full.census.manager <- scope$require.census.tables <- function(...) invisible(TRUE)
            is.assign <- function(e, to) is.call(e) && (identical(e[[1]], as.name("=")) || identical(e[[1]], as.name("<-"))) &&
                identical(deparse(e[[2]]), to)
            r$same.census <- tryCatch({
                for (e in as.list(parse(file.path(work, MERGE.READS))))
                    if ((is.assign(e, "census.manager") && is.call(e[[3]]) && identical(deparse(e[[3]][[1]]), "load.full.census.manager")) ||
                        is.assign(e, "merge.census.sha256") || (is.call(e) && identical(deparse(e[[1]]), "require.same.census")))
                        utils::capture.output(eval(e, scope))
                "same"
            }, error = function(e) conditionMessage(e))
            for (k in names(old)) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k))
        }
        r$reads <- reads
    }
    r$checked <- if (file.exists(file.path(tmp, "checked"))) basename(readLines(file.path(tmp, "checked"))) else character()
    r$work <- work
    r
}
summary.line <- function(name, r) {
    census <- if (identical(r$census, "")) "(blank)" else r$census
    outcome <- if (isTRUE(r$inputs$ok) && isTRUE(r$merge$ok)) {
        s <- r$sources[r$sources$asset %in% c("census.manager.rdata", "full.census.manager.rdata"), ]
        sprintf("%s (%s) from %s as %s, %d merge reads", r$identity[["census_release"]], r$identity[["census_release_source"]],
                s$repository, s$asset, length(r$reads))
    } else sprintf("stopped (resolve %s, inputs %s%s)", if (isTRUE(r$resolve$ok)) "ok" else "refused",
                   if (isTRUE(r$inputs$ok)) "ok" else "refused", if (!is.null(r$merge)) paste0(", merge ", if (r$merge$ok) "ok" else "refused") else "")
    sprintf("  %-46s census %-36s -> %s", name, census, outcome)
}
census.calls <- function(calls) grep(" (full-)?census-manager-", calls, value = TRUE)

# 5. Scenarios ------
read.ok <- function(name, r, tag, source, repo, asset, kind, choice = tag) {   # choice: the alias, if it was named
    s <- r$sources; s <- if (!is.null(s)) s[s$asset == asset, ]
    expected <- sha(hosted(repo, tag, asset))
    file <- file.path(r$work, "_ci_inputs/census", asset)
    check(r$settings$ok && r$resolve$ok && r$inputs$ok && isTRUE(r$merge$ok), sprintf("%s: every step succeeds", name))
    check(identical(unname(r$identity[c("census_release", "census_release_source", "census_asset", "census_exact")]),
                    c(choice, source, asset, tag)), sprintf("%s: recorded as %s (%s), %s of %s", name, choice, source, asset, tag))
    check(!is.null(s) && nrow(s) == 1L && identical(c(s$tag, s$repository, s$kind, s$expected_sha256, s$actual_sha256),
                                                     c(tag, repo, kind, expected, expected)),
          sprintf("%s: read from %s (%s input) and verified", name, repo, kind))
    check(identical(r$census.files, asset) && identical(r$checked, asset), sprintf("%s: only %s downloaded and checked", name, asset))
    asked <- census.calls(c(r$resolve.calls, r$input.calls))
    others <- setdiff(unique(sub(" .*", "", asked)), repo)
    aliases <- unique(sub("^[^ ]+ ", "", grep("latest", asked, value = TRUE)))   # looked up, never downloaded
    check(!length(others) && identical(aliases, if (choice == tag) character() else choice) &&
          identical(grep(" download$", asked, value = TRUE), paste(repo, tag, "download")),
          sprintf("%s: the census asked of %s only, and downloaded by its dated tag", name, repo))
    check(identical(unname(r$env[c("CENSUS_INPUT_FILE", "CENSUS_INPUT_SHA256")]), c(file.path("_ci_inputs/census", asset), expected)) &&
          identical(r$reads, rep(file.path(r$work, "_ci_inputs/census", asset), 2L)) && identical(r$same.census, "same") &&
          identical(sha(file), expected),
          sprintf("%s: both merge reads get that file", name))
}
refused.before.lookup <- function(name, r, why) {
    check(r$settings$ok && !r$resolve$ok && any(grepl(why, r$resolve$out, fixed = TRUE)) &&
          any(grepl("Leave the census input blank", r$resolve$out, fixed = TRUE)) && !length(r$resolve.calls),
          sprintf("%s: refused in Resolve the inputs before any lookup", name))
    check(!r$inputs$ok && any(grepl(why, r$inputs$out, fixed = TRUE)) && !length(r$input.calls) && !length(r$census.files) &&
          is.na(r$env["CENSUS_INPUT_FILE"]), sprintf("%s: inputs.sh refuses it on its own, before any lookup", name))
}
refused.at.merge <- function(name, r, asked) {
    check(r$inputs$ok && !r$merge$ok && any(grepl("is not the Full Census Manager", r$merge$out, fixed = TRUE)) &&
          !length(r$reads) && length(r$checked) == 1L, sprintf("%s: merge.sh stops it before the merge starts", name))
    hosts <- unique(sub(" .*", "", census.calls(c(r$resolve.calls, r$input.calls))))
    check(identical(hosts, asked), sprintf("%s: the census asked of %s only", name, paste(asked, collapse = " ")))
}
stops.before.merge <- function(name, r, why, asked) {
    check(!r$inputs$ok && any(grepl(why, r$inputs$out, fixed = TRUE)) && is.null(r$merge) && is.na(r$env["CENSUS_INPUT_FILE"]) &&
          !any(grepl("^census_", names(r$identity))), sprintf("%s: inputs.sh stops before the merge, recording no census", name))
    hosts <- unique(sub(" .*", "", census.calls(c(r$resolve.calls, r$input.calls))))
    check(identical(hosts, asked), sprintf("%s: the census asked of %s only", name, paste(asked, collapse = " ")))
}

results <- list()
evidence <- Sys.getenv("HIV_CENSUS_INPUT_EVIDENCE")
keep <- function(name, r) {   # one directory per traced build: requests, records, step output, merge reads
    d <- file.path(evidence, gsub("[^A-Za-z0-9.-]+", "_", name)); dir.create(d, recursive = TRUE, showWarnings = FALSE)
    writeLines(c(paste("census input:", if (identical(r$census, "")) "(blank)" else r$census), summary.line(name, r)), file.path(d, "summary.txt"))
    writeLines(c("# Resolve the inputs", r$resolve.calls, "# inputs.sh", r$input.calls), file.path(d, "host_requests.txt"))
    for (step in c("settings", "resolve", "inputs", "merge")) if (!is.null(r[[step]])) writeLines(r[[step]]$out, file.path(d, paste0(step, "_output.txt")))
    for (f in c("_ci_outputs/input_sources.tsv", "_ci_outputs/input_identity.txt", "_ci_outputs/build_info_rows.md", "github_env"))
        if (file.exists(file.path(r$work, f))) file.copy(file.path(r$work, f), file.path(d, basename(f)), overwrite = TRUE)
    writeLines(c(paste("census check ran on:", paste(r$checked, collapse = " ")), paste("merge census read:", sub(r$work, "<workspace>", r$reads, fixed = TRUE))),
               file.path(d, "merge_reads.txt"))
}
run <- function(name, ...) {
    r <- build(name, ...); results[[name]] <<- r; cat(summary.line(name, r), "\n")
    if (nzchar(evidence)) keep(name, r)
    r
}

r <- run("blank", list(census_release_tag = ""))
read.ok("blank census input", r, DECLARED$exact, "declared", DECLARED$repo, DECLARED$asset, DECLARED$kind, DECLARED$tag)
r <- run("unset", list())
read.ok("census input not given", r, DECLARED$exact, "declared", DECLARED$repo, DECLARED$asset, DECLARED$kind, DECLARED$tag)
r <- run("declaration Nov 5", list(census_release_tag = ""), declaration.tag = HISTORICAL)
read.ok("declaration's tag line set to census-manager-v2026.11.05", r, HISTORICAL, "declared", OLD, "census.manager.rdata", "historical")
r <- run("declaration full", list(census_release_tag = ""), declaration.tag = "full-census-manager-v2027.01.15")
read.ok("declaration's tag line set to full-census-manager-v2027.01.15", r, "full-census-manager-v2027.01.15", "declared", NEW,
        "full.census.manager.rdata", "new")
r <- run("dated Nov 5", list(census_release_tag = HISTORICAL))
read.ok("dated census-manager-v2026.11.05", r, HISTORICAL, "input", OLD, "census.manager.rdata", "historical")
r <- run("dated full", list(census_release_tag = "full-census-manager-v2027.01.15"))
read.ok("dated full-census-manager-v2027.01.15", r, "full-census-manager-v2027.01.15", "input", NEW, "full.census.manager.rdata", "new")
r <- run("dated suffix", list(census_release_tag = "full-census-manager-v2027.01.15.2"))
read.ok("dated full-census-manager-v2027.01.15.2 (same-day suffix)", r, "full-census-manager-v2027.01.15.2", "input", NEW,
        "full.census.manager.rdata", "new")
r <- run("alias input", list(census_release_tag = ALIAS))
read.ok("the promoted full census as the input", r, "full-census-manager-v2027.01.15", "input", NEW, "full.census.manager.rdata", "new", ALIAS)
check(any(grepl("`full-census-manager-latest` (input) | `full-census-manager-v2027.01.15`", readLines(file.path(r$work, "_ci_outputs/build_info_rows.md")), fixed = TRUE)),
      "  ... and the release notes name the dated release it stood for")
# The alias declared, as after the first promotion. Then a newer census is promoted and nothing else changes.
r <- run("declaration alias", list(census_release_tag = ""), declaration.tag = ALIAS)
read.ok("the promoted full census declared", r, "full-census-manager-v2027.01.15", "declared", NEW, "full.census.manager.rdata", "new", ALIAS)
promoted.from <- function(body) release(NEW, ALIAS, list(full.census.manager.rdata = FULL("full-census-manager-v2027.01.15")), body)
release(NEW, ALIAS, list(full.census.manager.rdata = FULL("full-census-manager-v2027.01.15.2")), "**Promoted from:** `full-census-manager-v2027.01.15.2`")
r <- run("after a newer promotion", list(census_release_tag = ""), declaration.tag = ALIAS)
read.ok("a newer census promoted, nothing else changed: the next build", r, "full-census-manager-v2027.01.15.2", "declared", NEW,
        "full.census.manager.rdata", "new", ALIAS)
for (bad in list(c("names no release", "no such line"), c("names the smaller census", "**Promoted from:** `census-manager-v2027.02.01`"),
                 c("names itself", "**Promoted from:** `full-census-manager-latest`"))) {
    promoted.from(bad[[2]])
    stops.before.merge(paste("the alias", bad[[1]]), run(paste("alias", bad[[1]]), list(census_release_tag = ""), declaration.tag = ALIAS),
                       "does not name the dated full census it was promoted from", NEW)
}
unlink(file.path(tmp, "hosts", slug(NEW), ALIAS), recursive = TRUE)
r <- run("alias missing", list(census_release_tag = ""), declaration.tag = ALIAS)
check(!r$resolve$ok, "no promoted full census on the data repository stops Resolve the inputs")
stops.before.merge("no promoted full census (tfojo1/jheem_analyses has one, and is not asked)", r, "so there is no promoted full census to read", NEW)
promoted.from("**Promoted from:** `full-census-manager-v2027.01.15`")   # restored
refused.before.lookup("census-manager-latest", run("smaller alias", list(census_release_tag = "census-manager-latest")), "is the smaller census")
for (bad in c("census-manager-v2026.11.5", "census-manager-v2026.11.05x", "full-census-manager", "syphilis-manager-v2026.12.04",
              "census-manager-v2026.11.05 ", "../census-manager-v2026.11.05"))
    refused.before.lookup(sprintf("malformed '%s'", bad), run(paste("malformed", bad), list(census_release_tag = bad)),
                          "is not a full census release")
r <- run("declaration malformed", list(census_release_tag = ""), declaration.tag = "census-manager-latest")
check(!r$resolve$ok && any(grepl("must name exactly one full census release", r$resolve$out)) && !length(r$resolve.calls) &&
      !r$inputs$ok && !length(r$input.calls), "a declaration naming the smaller census's alias is refused before any lookup")
r <- run("missing release", list(census_release_tag = "full-census-manager-v2027.01.16"))
check(!r$resolve$ok && identical(unique(sub(" .*", "", census.calls(r$resolve.calls))), NEW),
      "a dated release missing from the data repository stops Resolve the inputs; tfojo1/jheem_analyses, which has it, is not asked")
stops.before.merge("missing release", r, "was not found on", NEW)
stops.before.merge("missing asset", run("missing asset", list(census_release_tag = "full-census-manager-v2027.02.02")),
                   "full.census.manager.rdata is not published", NEW)
stops.before.merge("wrong bytes (data repository)", run("wrong bytes new", list(census_release_tag = "full-census-manager-v2027.02.04")),
                   "not the expected", NEW)
# The original host's asset replaced after it was listed; GitHub's published digest follows it,
# so only the digest in the list can tell.
release(OLD, HISTORICAL, list(census.manager.rdata = "replaced after it was listed"))
r <- run("wrong bytes historical", list(census_release_tag = ""), declaration.tag = HISTORICAL)
stops.before.merge("wrong bytes (original host, GitHub's digest updated)", r, "not the expected", OLD)
release(OLD, HISTORICAL, list(census.manager.rdata = FULL(HISTORICAL)))   # restored
refused.at.merge("the smaller census as a full product", run("smaller as full", list(census_release_tag = "full-census-manager-v2027.02.03")), NEW)
refused.at.merge("a dated census-manager release made after the switch (smaller)",
                 run("smaller dated", list(census_release_tag = "census-manager-v2027.02.01")), NEW)
r <- run("changed before the merge", list(census_release_tag = ""),
         after.inputs = function(work) {   # whichever census file inputs.sh verified
             f <- list.files(file.path(work, "_ci_inputs/census"), full.names = TRUE); stopifnot(length(f) == 1L)
             writeLines("changed", f) })
check(r$inputs$ok && !r$merge$ok && any(grepl("is not the file inputs.sh verified", r$merge$out)) && !length(r$reads),
      "a census changed after it was verified stops merge.sh before R starts")

unlink(tmp, recursive = TRUE)
if (length(failures)) { cat(sprintf("%d check(s) failed\n", length(failures))); quit(save = "no", status = 1L) }
cat(sprintf("HIV census input checks passed (%d builds traced)\n", length(results)))
