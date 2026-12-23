# build-syphilis-manager.yml's input steps, run as the workflow runs them (each step's own
# script, bash -e), against a stub gh serving two fixture hosts: tfojo1/jheem_analyses (the
# original host) and CIPHER-Epi/jheem-data (this repository). The files are made up: a few
# bytes each, and tar archives holding one text file. No jheem2, no network, no real data.
# Run from the repository root: Rscript tests/import/test_syphilis_inputs.R
root <- getwd()
steps <- yaml::read_yaml(".github/workflows/build-syphilis-manager.yml")$jobs$build$steps
step <- function(name) {
  found <- Filter(function(s) identical(s$name, name), steps)
  stopifnot(length(found) == 1L, !grepl("${{", found[[1]]$run, fixed = TRUE))
  found[[1]]$run
}
INPUT_STEPS <- c("Check the build's settings", "Resolve the inputs", "Download section files", "Download raw data",
                 "Download manager dependencies", "Verify downloads and record exact inputs",
                 "Arrange CI inputs into Q_ROOT layout")
scripts <- vapply(INPUT_STEPS, step, "")

box <- tempfile("syphilis-inputs-"); dir.create(box)
OLD <- "tfojo1/jheem_analyses"; NEW <- "CIPHER-Epi/jheem-data"
slug <- function(repo) sub("/", "__", repo, fixed = TRUE)
sha <- function(path) digest::digest(file = path, algo = "sha256")

# A fixture release: files with the given contents (or tar archives of data_raw/<name>/x.txt).
release <- function(repo, tag, files = list(), raw = character(), body = "") {
  dir <- file.path(box, "hosts", slug(repo), tag); dir.create(dir, recursive = TRUE)
  for (name in names(files)) writeBin(charToRaw(files[[name]]), file.path(dir, name))
  for (name in raw) {
    src <- tempfile(); dir.create(file.path(src, "data_raw", name), recursive = TRUE)
    writeLines(paste("raw", name), file.path(src, "data_raw", name, "x.txt"))
    system2("tar", c("-czf", shQuote(file.path(dir, paste0("data-raw-", name, ".tar.gz"))), "-C", shQuote(src), "data_raw"))
  }
  assets <- list.files(dir)
  jsonlite::write_json(list(tag_name = tag, body = body, published_at = "2026-12-04T16:48:26Z",
                            assets = lapply(assets, function(a) list(name = a, digest = paste0("sha256:", sha(file.path(dir, a)))))),
                       file.path(box, "hosts", slug(repo), paste0(tag, ".json")), auto_unbox = TRUE)
  invisible(dir)
}
sections <- function() {
  files <- setNames(as.list(paste("section", 1:4)), paste0("syphilis.manager_section", 1:4, ".rdata"))
  sums <- paste0(vapply(names(files), function(n) digest::digest(charToRaw(files[[n]]), algo = "sha256", serialize = FALSE), ""),
                 "  ", names(files), collapse = "\n")
  c(files, list(SHA256SUMS.txt = paste0(sums, "\n"), provenance.json = "{}"))
}
deps <- list(surveillance.manager.rdata = "hiv manager", stratification_analysis_results_county_based.rdata = "strat")

# The original host: the dated December 4 inputs, and its own aliases (never to be read).
release(OLD, "syphilis-sections-v2026.12.04", sections())
release(OLD, "data-raw-v2026.11.05", raw = c("movement", "syphilis", "census_sas"))
release(OLD, "data-managers-v2026.12.03", deps)
release(OLD, "syphilis-manager-v2026.12.04", list(syphilis.manager.rdata = "published manager"))
release(OLD, "syphilis-sections-latest", sections(), body = "**Snapshot:** `syphilis-sections-v2026.12.04`")
release(OLD, "data-raw-latest", body = "**Points to:** `data-raw-v2026.11.05`")
release(OLD, "data-managers-latest", body = "**Points to:** `data-managers-v2026.12.03`")
oldhost <- file.path(box, "hosts", slug(OLD))

listing <- function(tags, path = file.path(box, "historical-inputs.tsv")) {
  rows <- unlist(lapply(tags, function(tag) {
    dir <- file.path(oldhost, tag)
    vapply(list.files(dir), function(a) paste(tag, a, OLD, sha(file.path(dir, a)), sep = "\t"), "")
  }))
  writeLines(c("# fixture list", rows), path); path
}
full_list <- listing(c("syphilis-sections-v2026.12.04", "data-raw-v2026.11.05", "data-managers-v2026.12.03",
                       "syphilis-manager-v2026.12.04"))

# Stub gh: reads $GH_STUB_BOX/hosts; logs "<repo> <tag>" for every release lookup or download.
bin <- file.path(box, "bin"); dir.create(bin)
writeLines(c(
  "#!/usr/bin/env bash",
  "h=$GH_STUB_BOX/hosts; slug() { printf '%s' \"$1\" | sed 's#/#__#'; }",
  "case \"$1 $2\" in",
  "  \"api repos/\"*) p=${2#repos/}; repo=${p%%/releases/*}; tag=${p##*/tags/}; echo \"$repo $tag\" >> \"$GH_STUB_BOX/calls\"",
  "    if [[ -f \"$GH_STUB_BOX/fail_api\" ]] && grep -qxF -- \"$tag\" \"$GH_STUB_BOX/fail_api\"; then echo 'HTTP 502: Bad Gateway' >&2; exit 1; fi",
  "    f=\"$h/$(slug \"$repo\")/$tag.json\"; [[ -f \"$f\" ]] || { echo 'HTTP 404' >&2; exit 1; }",
  "    if [[ \"${3:-}\" == --jq ]]; then jq -r \"$4\" \"$f\"; else cat \"$f\"; fi ;;",
  "  \"release download\") tag=$3; shift 3; repo= p= d=.",
  "    while (( $# )); do case $1 in --repo) repo=$2; shift 2;; --pattern) p=$2; shift 2;; --dir) d=$2; shift 2;; *) shift;; esac; done",
  "    echo \"$repo $tag\" >> \"$GH_STUB_BOX/calls\"; [[ -n \"$repo\" ]] || { echo 'no --repo' >&2; exit 3; }",
  "    mkdir -p \"$d\"; cp \"$h/$(slug \"$repo\")/$tag/$p\" \"$d/\" ;;",
  "  \"release view\") tag=$3; shift 3; repo= q=",
  "    while (( $# )); do case $1 in --repo) repo=$2; shift 2;; -q) q=$2; shift 2;; *) shift;; esac; done",
  "    echo \"$repo $tag\" >> \"$GH_STUB_BOX/calls\"; f=\"$h/$(slug \"$repo\")/$tag.json\"",
  "    [[ -f \"$f\" ]] || { echo 'release not found' >&2; exit 1; }",
  "    case $q in .body) jq -r .body \"$f\";; .publishedAt) jq -r .published_at \"$f\";; *) exit 2;; esac ;;",
  "  *) echo \"stub gh: $*\" >&2; exit 2 ;;",
  "esac"), file.path(bin, "gh"))
# GitHub's runners have GNU tar; drop the GNU-only option on a BSD tar.
writeLines(c("#!/usr/bin/env bash", "args=()", "for a in \"$@\"; do [[ $a == --delay-directory-restore ]] || args+=(\"$a\"); done",
             "exec /usr/bin/tar \"${args[@]}\""), file.path(bin, "tar"))
Sys.chmod(file.path(bin, c("gh", "tar")), "755")

# Run the input steps in a fresh workspace; stop at the first failing step.
run_steps <- function(inputs, list_file = full_list, until = length(INPUT_STEPS), fail_lookup = NULL) {
  # fail_lookup: list(tag =, from =): lookups of that tag fail (HTTP 502) from step `from` on.
  unlink(file.path(box, "fail_api"))
  ws <- tempfile("ws-"); dir.create(file.path(ws, ".github"), recursive = TRUE)
  file.symlink(file.path(root, "scripts"), file.path(ws, "scripts"))
  file.copy(list_file, file.path(ws, ".github", "historical-inputs.tsv"))
  dir.create(file.path(ws, "_jheem2")); system2("git", c("-C", shQuote(file.path(ws, "_jheem2")), "init", "-q"))
  system2("git", c("-C", shQuote(file.path(ws, "_jheem2")), "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-q",
                   "--allow-empty", "-m", "fixture"))
  writeLines(character(), file.path(box, "calls"))
  defaults <- c(SECTIONS_RELEASE = "syphilis-sections-latest", RAW_RELEASE = "data-raw-latest",
                DEPS_RELEASE = "data-managers-latest", REFERENCE_TAG = "", FORCE_UPDATE_SPEC = "false",
                R_VERSION = "release", CRAN_SNAPSHOT_DATE = "", JHEEM2_REF = "dev")
  env <- c(defaults[setdiff(names(defaults), names(inputs))], inputs,
           PATH = paste(bin, Sys.getenv("PATH"), sep = ":"), GH_STUB_BOX = box, GH_TOKEN = "fixture",
           REPO = NEW, DATA_REPO = NEW, GITHUB_SHA = strrep("0", 40), GITHUB_STEP_SUMMARY = file.path(ws, "summary.md"),
           GITHUB_REPOSITORY = NEW, GITHUB_ENV = file.path(ws, "github_env"))
  file.create(file.path(ws, "github_env"))
  results <- character()
  for (i in seq_len(until)) {
    if (!is.null(fail_lookup) && identical(INPUT_STEPS[[i]], fail_lookup$from)) writeLines(fail_lookup$tag, file.path(box, "fail_api"))
    f <- file.path(ws, sprintf("step%02d.sh", i)); writeLines(scripts[[i]], f)
    for (line in readLines(file.path(ws, "github_env")))  # what earlier steps exported, as GitHub passes it on
      env[[sub("=.*$", "", line)]] <- sub("^[^=]*=", "", line)
    old <- setwd(ws)
    code <- system2("env", c(paste0(names(env), "=", shQuote(env)), "bash", "-e", f),
                    stdout = file.path(ws, sprintf("step%02d.log", i)), stderr = file.path(ws, sprintf("step%02d.log", i)))
    setwd(old)
    results[[INPUT_STEPS[[i]]]] <- if (code == 0L) "ok" else "failed"
    if (code != 0L) break
  }
  unlink(file.path(box, "fail_api"))
  calls <- readLines(file.path(box, "calls"))
  list(results = results, failed_at = names(results)[results == "failed"][1], ws = ws,
       hosts = sort(unique(sub(" .*$", "", calls[nzchar(calls)]))),
       log = function(i) paste(readLines(file.path(ws, sprintf("step%02d.log", i))), collapse = "\n"))
}
failures <- 0L
expect <- function(name, ok, detail = "") {
  cat(if (ok) "ok  " else "FAIL", name, if (!ok) detail, "\n"); if (!ok) failures <<- failures + 1L
}
id <- function(r, key) sub("^[^=]*=", "", grep(paste0("^", key, "="), readLines(file.path(r$ws, "_ci_outputs/input_identity.txt")), value = TRUE))
sources <- function(r) utils::read.delim(file.path(r$ws, "_ci_outputs/input_sources.tsv"), colClasses = "character")

# Routine defaults on this repository as it is today (no releases here): stop before installing.
r <- run_steps(list())
expect("routine defaults with no releases here stop at 'Resolve the inputs', never reading the original host",
       identical(r$failed_at, "Resolve the inputs") && identical(r$hosts, NEW) && grepl("not found on CIPHER-Epi/jheem-data", r$log(2)),
       paste(r$failed_at, r$hosts))

# Routine defaults once this repository has its own releases (a future state): Zoe's path.
release(NEW, "syphilis-sections-v2026.12.10", sections())
release(NEW, "syphilis-sections-latest", sections(), body = "**Snapshot:** `syphilis-sections-v2026.12.10`")
release(NEW, "data-raw-v2026.12.10", raw = c("movement", "syphilis"))
# The raw data and dependency aliases only point to the dated releases: they hold no files.
release(NEW, "data-raw-latest", body = "**Points to:** `data-raw-v2026.12.10`")
release(NEW, "data-managers-v2026.12.10", deps)
release(NEW, "data-managers-latest", body = "**Points to:** `data-managers-v2026.12.10`")
r <- run_steps(list())
expect("routine defaults read every input from this repository and record the dated releases behind the aliases",
       is.na(r$failed_at) && identical(r$hosts, NEW) && all(sources(r)$kind == "new") &&
         identical(id(r, "sections_exact"), "syphilis-sections-v2026.12.10") && identical(id(r, "raw_data_exact"), "data-raw-v2026.12.10") &&
         identical(id(r, "deps_exact"), "data-managers-v2026.12.10") && identical(id(r, "reference_release"), "none") &&
         file.exists(file.path(r$ws, "_ci_root/data_managers/data.manager.merge/syphilis.manager_section4.rdata")) &&
         file.exists(file.path(r$ws, "_ci_root/data_managers/surveillance.manager.rdata")) &&
         file.exists(file.path(r$ws, "_ci_inputs/raw/data_raw/syphilis/x.txt")),
       paste(r$failed_at, r$hosts))
unlink(file.path(box, "hosts", slug(NEW)), recursive = TRUE)

# Rebuilding December 4: its dated inputs, read only from the original host.
dec4 <- list(SECTIONS_RELEASE = "syphilis-sections-v2026.12.04", RAW_RELEASE = "data-raw-v2026.11.05",
             DEPS_RELEASE = "data-managers-v2026.12.03", REFERENCE_TAG = "syphilis-manager-v2026.12.04",
             R_VERSION = "4.6.2", CRAN_SNAPSHOT_DATE = "2026-12-04", JHEEM2_REF = "ed710747637538213a386817939a0c371b8f1756")
r <- run_steps(dec4)
s <- if (is.na(r$failed_at)) sources(r) else NULL
expect("the December 4 inputs are read only from the original host, each with its listed SHA-256",
       is.na(r$failed_at) && identical(r$hosts, OLD) && all(s$kind == "historical") && all(s$actual_sha256 == s$expected_sha256) &&
         setequal(unique(s$tag), c("syphilis-sections-v2026.12.04", "data-raw-v2026.11.05", "data-managers-v2026.12.03")) &&
         sum(s$tag == "data-raw-v2026.11.05") == 3L && identical(id(r, "reference_release"), "syphilis-manager-v2026.12.04") &&
         identical(id(r, "sections_exact"), "syphilis-sections-v2026.12.04") && identical(id(r, "cran_snapshot"), "2026-12-04"),
       paste(r$failed_at, r$hosts))

# A list naming only one raw archive of a release that publishes three (as an HIV-only list
# would): the syphilis build must not read just that one.
partial <- listing(c("syphilis-sections-v2026.12.04", "data-managers-v2026.12.03", "syphilis-manager-v2026.12.04"),
                   file.path(box, "partial.tsv"))
cat(paste("data-raw-v2026.11.05", "data-raw-movement.tar.gz", OLD,
          sha(file.path(oldhost, "data-raw-v2026.11.05", "data-raw-movement.tar.gz")), sep = "\t"), "\n",
    file = partial, append = TRUE, sep = "")
r <- run_steps(dec4, list_file = partial)
expect("a historical raw release listed only in part is refused, naming the unlisted archives",
       identical(r$failed_at, "Download raw data") && grepl("published but not pinned (2)", r$log(4), fixed = TRUE) &&
         identical(r$hosts, OLD),
       paste(r$failed_at, r$log(4)))

# A historical section file replaced after it was listed (GitHub's digest follows the new bytes).
d <- file.path(oldhost, "syphilis-sections-v2026.12.04")
orig <- readBin(file.path(d, "syphilis.manager_section2.rdata"), "raw", 100)
writeBin(charToRaw("replaced"), file.path(d, "syphilis.manager_section2.rdata"))
r <- run_steps(dec4)
expect("a historical section file that changed since it was listed is refused",
       identical(r$failed_at, "Download section files") && grepl("not the expected", r$log(3)), paste(r$failed_at))
writeBin(orig, file.path(d, "syphilis.manager_section2.rdata"))

# A manifest that does not match the section files.
bad <- sections(); bad$SHA256SUMS.txt <- sub("section3", "section9", bad$SHA256SUMS.txt)
release(OLD, "syphilis-sections-v2026.12.05", bad)
r <- run_steps(modifyList(dec4, list(SECTIONS_RELEASE = "syphilis-sections-v2026.12.05")),
               list_file = listing(c("syphilis-sections-v2026.12.05", "data-raw-v2026.11.05", "data-managers-v2026.12.03",
                                     "syphilis-manager-v2026.12.04"), file.path(box, "bad-manifest.tsv")))
expect("section files that are not exactly the manifest's are refused", identical(r$failed_at, "Download section files"),
       paste(r$failed_at))

# A dated tag that is not listed is looked up here only, and is missing here.
r <- run_steps(modifyList(dec4, list(RAW_RELEASE = "data-raw-v2026.10.01")))
expect("an unlisted dated tag is looked up only in this repository, and stops the build",
       identical(r$failed_at, "Resolve the inputs") && grepl("data-raw-v2026.10.01 was not found on CIPHER-Epi/jheem-data", r$log(2)),
       paste(r$failed_at))

# --- Pinned and published must agree in both directions; lookup errors are not absences ---
# The catalog of a fixture release without one asset (the file stays; only the host's list
# of assets drops it), as if that asset had been deleted from the release.
uncatalog <- function(repo, tag, asset) {
  f <- file.path(box, "hosts", slug(repo), paste0(tag, ".json")); saved <- readLines(f)
  j <- jsonlite::read_json(f); j$assets <- Filter(function(a) a$name != asset, j$assets)
  jsonlite::write_json(j, f, auto_unbox = TRUE)
  function() writeLines(saved, f)
}
restore <- uncatalog(OLD, "data-raw-v2026.11.05", "data-raw-syphilis.tar.gz")
r <- run_steps(dec4)
expect("a pinned raw archive missing from the historical release is refused (2 of 3 published)",
       identical(r$failed_at, "Download raw data") &&
         grepl("pinned but not published (1): data-raw-syphilis.tar.gz", r$log(4), fixed = TRUE) &&
         !file.exists(file.path(r$ws, "_ci_root")), paste(r$failed_at, r$log(4)))
restore()

restore <- uncatalog(OLD, "syphilis-sections-v2026.12.04", "SHA256SUMS.txt")
r <- run_steps(dec4)
expect("a pinned section manifest missing from the historical release is refused",
       identical(r$failed_at, "Download section files") && grepl("pinned true, published false", r$log(3), fixed = TRUE) &&
         !dir.exists(file.path(r$ws, "_ci_inputs/sections_manifest")), paste(r$failed_at, r$log(3)))
restore()

no_manifest_list <- file.path(box, "no-manifest-pin.tsv")
writeLines(grep("^syphilis-sections-v2026.12.04\tSHA256SUMS.txt\t", readLines(full_list), value = TRUE, invert = TRUE),
           no_manifest_list)
r <- run_steps(dec4, list_file = no_manifest_list)
expect("a published section manifest the list does not pin is refused",
       identical(r$failed_at, "Download section files") && grepl("pinned false, published true", r$log(3), fixed = TRUE),
       paste(r$failed_at))

r <- run_steps(dec4, fail_lookup = list(tag = "syphilis-sections-v2026.12.04", from = "Download section files"))
expect("a lookup error for the sections release stops the build (not read as no manifest)",
       identical(r$failed_at, "Download section files") && grepl("a lookup error, not an absent asset", r$log(3), fixed = TRUE) &&
         !file.exists(file.path(r$ws, "_ci_inputs/sections/syphilis.manager_section1.rdata")), paste(r$failed_at, r$log(3)))

r <- run_steps(dec4, fail_lookup = list(tag = "data-raw-v2026.11.05", from = "Download raw data"))
expect("a lookup error for the raw-data release stops the build",
       identical(r$failed_at, "Download raw data") && grepl("a lookup error, not an absent asset", r$log(4), fixed = TRUE),
       paste(r$failed_at, r$log(4)))

# Genuinely optional manifests: an older historical release that neither publishes nor pins
# one, and an older release in this repository that publishes none (lookup succeeded).
old <- sections(); old$SHA256SUMS.txt <- NULL; old$provenance.json <- NULL
release(OLD, "syphilis-sections-v2026.10.20", old)
r <- run_steps(modifyList(dec4, list(SECTIONS_RELEASE = "syphilis-sections-v2026.10.20")),
               list_file = listing(c("syphilis-sections-v2026.10.20", "data-raw-v2026.11.05", "data-managers-v2026.12.03",
                                     "syphilis-manager-v2026.12.04"), file.path(box, "older-historical.tsv")))
expect("an older historical release without a manifest (neither pinned nor published) is read, each file by its digest",
       is.na(r$failed_at) && grepl("publishes no SHA256SUMS.txt", r$log(3), fixed = TRUE) &&
         file.exists(file.path(r$ws, "_ci_inputs/sections/syphilis.manager_section4.rdata")), paste(r$failed_at))
release(NEW, "syphilis-sections-v2026.10.21", old)
release(NEW, "data-raw-v2026.12.10", raw = c("movement", "syphilis"))
release(NEW, "data-managers-v2026.12.10", deps)
r <- run_steps(list(SECTIONS_RELEASE = "syphilis-sections-v2026.10.21", RAW_RELEASE = "data-raw-v2026.12.10",
                    DEPS_RELEASE = "data-managers-v2026.12.10"))
expect("an older release here without a manifest is read when its lookup succeeds",
       is.na(r$failed_at) && identical(r$hosts, NEW) && grepl("publishes no SHA256SUMS.txt", r$log(3), fixed = TRUE), paste(r$failed_at))
r <- run_steps(list(SECTIONS_RELEASE = "syphilis-sections-v2026.10.21", RAW_RELEASE = "data-raw-v2026.12.10",
                    DEPS_RELEASE = "data-managers-v2026.12.10"),
               fail_lookup = list(tag = "syphilis-sections-v2026.10.21", from = "Download section files"))
expect("the same release with a lookup error stops the build instead",
       identical(r$failed_at, "Download section files") && grepl("a lookup error, not an absent asset", r$log(3), fixed = TRUE),
       paste(r$failed_at))
unlink(file.path(box, "hosts", slug(NEW)), recursive = TRUE)

# Settings that a rebuild may not have.
for (case in list(list("force_update_spec with a reference", list(FORCE_UPDATE_SPEC = "true")),
                  list("an alias as the reference", list(REFERENCE_TAG = "syphilis-manager-latest")),
                  list("a malformed CRAN date", list(CRAN_SNAPSHOT_DATE = "Dec 4")))) {
  r <- run_steps(modifyList(dec4, case[[2]]), until = 1L)
  expect(paste("a rebuild with", case[[1]], "stops at its settings check"), identical(r$failed_at, "Check the build's settings"))
}

if (failures) { cat(failures, "syphilis input test(s) failed\n"); quit(save = "no", status = 1L) }
cat("Syphilis build input tests passed\n")
