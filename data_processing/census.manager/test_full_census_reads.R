# The local census reads, on made-up census managers (arbitrary sequences, not data): HIV section 1
# (section.1.processing.R, with the tables adult.population.00.25.R reads), both census reads of the
# HIV merge (updated.data.aggregation.jheem.R, with its census deaths table) and syphilis section 3
# (section3_cached.census.data.R and section3_cached.fertility.data.R, run in full: every put is
# recorded). Each case lays out a working copy as import/README.md describes:
#   <root>/a/jheem-data      this repository's census reader, declaration and those scripts
#   <root>/a/jheem_analyses  the analysis checkout; here a stand-in for its manager loader
#                            (commoncode/cache_manager.R) that serves made-up releases, records every
#                            load, and whose ordinary download (census-manager-latest) is the smaller
#                            census, as it will be once the smaller census is the default
#   <root>/cached            census.manager.rdata: the smaller census, as an ordinary download leaves it
# and runs the scripts' census statements from <root>/a/jheem-data in a fresh R process.
# What must hold:
#   - with no settings, each step reads the declared release (census-manager-v2026.11.05, or a
#     full-census-manager release when only the declaration's tag line names one), through the
#     loader by its dated tag, never the ordinary download or the cached copy;
#   - the HIV merge's two reads are the same file (same SHA-256); every table each step reads has
#     exactly its dimensions and years; syphilis section 3 makes the same 19 puts from either release;
#   - dated releases (with a same-day suffix) and full census files can be named instead, and a
#     file (as the HIV build hands the merge) needs no analysis checkout;
#   - refused, before the step reads anything: the smaller census as a release or file, two
#     settings at once, a merge whose two reads differ, a release without the analysis checkout,
#     a table with a renamed or missing dimension, a release whose bytes changed after it was
#     verified or whose identity is not the requested one, a missing release, and
#     census-manager-latest;
#   - full-census-manager-latest, declared or set, reads the dated release it was promoted from and
#     says which; after a newer promotion the same declaration reads the newer one.
# Needs jheem2, dplyr, digest and jsonlite. Run from the repository root with Rscript.
# FULL_CENSUS_READS_EVIDENCE=<directory> keeps each case's record and loader log there.
suppressPackageStartupMessages({ library(jheem2); library(jsonlite) })
`%||%` <- function(a, b) if (is.null(a)) b else a
READER <- "data_processing/census.manager/full_census_reads.R"
DECLARATION <- "data_processing/census.manager/FULL_CENSUS_RELEASE"
SECTION1 <- "data_processing/hiv.surveillance.manager/hiv.surveillance.processing.for.merging/section.1.processing.R"
ADULT.POPULATION <- "data_processing/hiv.surveillance.manager/adult.population.00.25.R"
MERGE <- "data_processing/hiv.surveillance.manager/hiv.surveillance.processing.for.merging/updated.data.aggregation.jheem.R"
SYPHILIS3 <- c("data_processing/syphilis.manager/section3_cached.census.data.R", "data_processing/syphilis.manager/section3_cached.fertility.data.R")
for (f in c(READER, DECLARATION, SECTION1, ADULT.POPULATION, MERGE, SYPHILIS3)) stopifnot(file.exists(f))
source(READER)
OLD <- "tfojo1/jheem_analyses"; NEW <- "CIPHER-Epi/jheem-data"
root <- tempfile("full-census-reads-"); dir.create(root)
evidence <- Sys.getenv("FULL_CENSUS_READS_EVIDENCE")
failures <- character()
check <- function(ok, what) {
    cat(sprintf("%s %s\n", if (isTRUE(ok)) "ok  " else "FAIL", what))
    if (!isTRUE(ok)) failures <<- c(failures, what)
}

# 1. Made-up census managers ------
ONTOLOGIES <- list(census = list(age = c("0-4 years", "5-9 years"), race = c("white", "black"),
                                 ethnicity = c("hispanic", "not hispanic"), sex = c("male", "female")),
                   single.year.age.census = list(age = c("< 1 year", "1 year"), race = c("white", "black"),
                                                 ethnicity = c("hispanic", "not hispanic"), sex = c("male", "female")))
ONTOLOGIES$census.cdc.wonder.births.deaths <- ONTOLOGIES$census
ONTOLOGIES$cdc.fertility <- ONTOLOGIES$census[c("age", "race", "ethnicity")]
# Every table the three steps read, and the 2005-2017 single-year table both managers keep (on the
# smaller one, $year__location__age would partially match it).
FULL.TABLES <- unique(rbind(SYPHILIS.SECTION3.CENSUS.TABLES, HIV.SECTION1.CENSUS.TABLES, HIV.MERGE.CENSUS.TABLES, FULL.CENSUS.MARKERS,
    read.census.tables("
outcome    source            ontology               stratification                            years
population census.population single.year.age.census year__location__age__race__ethnicity__sex 2005:2017
")))
SMALLER.TABLES <- FULL.TABLES[!(FULL.TABLES$ontology == "single.year.age.census" & FULL.TABLES$years == "2020:2025"), ]
make.census <- function(tables, description) {
    m <- create.data.manager("census.manager", description = description)
    register <- function(outcome, scale = "non.negative.number", denominator = NULL)
        m$register.outcome(outcome, denominator.outcome = denominator,
                           metadata = create.outcome.metadata(scale = scale, display.name = outcome, axis.name = outcome,
                                                              units = "people", description = outcome))
    for (outcome in c("population", "deaths", "female.population")) register(outcome)
    register("fertility.rate", "rate", "female.population")
    m$register.parent.source("census", full.name = "Census", short.name = "census")
    m$register.parent.source("NCHS", full.name = "NCHS", short.name = "NCHS")
    m$register.source("census.population", parent.source = "census", full.name = "Census Population", short.name = "census.population")
    m$register.source("census.deaths", parent.source = "NCHS", full.name = "Census Deaths", short.name = "census.deaths")
    m$register.source("cdc_wonder", parent.source = "NCHS", full.name = "CDC Wonder", short.name = "cdc_wonder")
    m$register.source("cdc.wonder.natality", parent.source = "NCHS", full.name = "CDC Wonder Natality", short.name = "cdc.wonder.natality")
    for (o in names(ONTOLOGIES))
        m$register.ontology(o, ont = do.call(jheem2::ontology, c(list(year = NULL, location = NULL), ONTOLOGIES[[o]])))
    offset <- 0
    for (i in seq_len(nrow(tables))) {
        t <- tables[i, ]
        dims <- strsplit(t$stratification, "__", fixed = TRUE)[[1]]
        dn <- lapply(stats::setNames(dims, dims), function(d) switch(d, year = parse.census.years(t$years),
                                                                       location = c("24005", "24510", "US"), ONTOLOGIES[[t$ontology]][[d]]))
        n <- prod(lengths(dn))
        m$put(data = array(offset + seq_len(n), dim = lengths(dn), dimnames = dn), outcome = t$outcome, source = t$source,
              ontology.name = t$ontology, dimension.values = list(), url = "https://example.org/census", details = "Made-up")
        offset <- offset + n
    }
    m
}
# Change one table's array in the manager's private i.data only, as a malformed file would hold it.
alter.table <- function(m, key, f) { p <- m$.__enclos_env__$private; p$i.data[[key]] <- f(p$i.data[[key]]); m }
DEATHS <- c("deaths", "estimate", "census.deaths", "census", "year__location")
SINGLE.YEAR <- c("population", "estimate", "census.population", "single.year.age.census", "year__location__age")
SINGLE.YEAR.SEX <- c("population", "estimate", "census.population", "single.year.age.census", "year__location__age__sex")
save.census <- function(m, file) { census.manager <- m; save(census.manager, file = file); file }
fixtures <- file.path(root, "fixtures"); dir.create(fixtures)
FILES <- list(
    legacy = save.census(make.census(FULL.TABLES, "Made-up full census, as released before the switch"), file.path(fixtures, "legacy.rdata")),
    full = save.census(make.census(FULL.TABLES, "Made-up Full Census Manager"), file.path(fixtures, "full.rdata")),
    smaller = save.census(make.census(SMALLER.TABLES, "Made-up smaller census"), file.path(fixtures, "smaller.rdata")),
    renamed = save.census(alter.table(alter.table(make.census(FULL.TABLES, "Made-up full census, dimensions renamed"), DEATHS,
                                                  function(a) { names(dimnames(a))[2] <- "area"; a }),
                                      SINGLE.YEAR, function(a) { names(dimnames(a))[1] <- "year_old"; a }), file.path(fixtures, "renamed.rdata")),
    missing = save.census(alter.table(alter.table(make.census(FULL.TABLES, "Made-up full census, dimensions missing"), DEATHS,
                                                  function(a) array(a[, 1], dim = dim(a)[1], dimnames = dimnames(a)[1])),
                                      SINGLE.YEAR.SEX, function(a) a[, , , 1]), file.path(fixtures, "missing.rdata")))
SHA <- lapply(FILES, census.file.sha256)
stopifnot(length(unique(unlist(SHA))) == length(SHA))
label.of <- function(sha) { n <- names(SHA)[vapply(SHA, identical, TRUE, sha)]; if (length(n)) n else if (is.null(sha) || is.na(sha)) "none" else "unknown" }

# 2. Made-up releases, served by the stand-in loader: releases/<tag>/{<asset>, release.json} ------
releases <- file.path(root, "releases"); dir.create(releases)
publish <- function(tag, repository, fixture, published.sha256 = SHA[[fixture]], promoted.from = "") {
    d <- file.path(releases, tag); dir.create(d, showWarnings = FALSE)
    asset <- census.asset(tag); file.copy(FILES[[fixture]], file.path(d, asset), overwrite = TRUE)
    write_json(list(repository = repository, asset = asset, sha256 = published.sha256, promoted_from = promoted.from),
               file.path(d, "release.json"), auto_unbox = TRUE)
}
publish("census-manager-v2026.11.05", OLD, "legacy")
publish("census-manager-v2026.11.05.2", OLD, "legacy")
publish("census-manager-v2026.11.06", NEW, "legacy")                 # recorded under another repository than the configuration gives
publish("census-manager-latest", OLD, "smaller")                     # the ordinary download: the smaller census
publish("full-census-manager-v2026.12.21", NEW, "full")
publish("full-census-manager-latest", NEW, "full", promoted.from = "full-census-manager-v2026.12.21")
publish("full-census-manager-v2026.12.26", NEW, "legacy")            # another full census, to promote later
publish("full-census-manager-v2026.12.22", NEW, "smaller")           # the smaller census published as a full product
publish("full-census-manager-v2026.12.23", NEW, "renamed")
publish("full-census-manager-v2026.12.24", NEW, "full")
invisible(file.copy(FILES$legacy, file.path(releases, "full-census-manager-v2026.12.24", "full.census.manager.rdata"), overwrite = TRUE))  # bytes changed after its digest was published
publish("full-census-manager-v2026.12.25", NEW, "missing")
# The committed declaration, whatever it names: published (if no fixture above is that release) on the
# repository the stand-in configuration gives its asset, with the full fixture's bytes.
committed <- full.census.release()
COMMITTED.FIXTURE <- if (startsWith(committed, "full-")) "full" else "legacy"
if (!dir.exists(file.path(releases, committed))) publish(committed, if (startsWith(committed, "full-")) NEW else OLD, COMMITTED.FIXTURE)
STUB.LOADER <- c(
    "# Stand-in for the analysis checkout's commoncode/cache_manager.R (tests only): made-up releases.",
    "JHEEM.CACHE.DIR <- '../../cached'",
    "stub.log <- function(...) cat(paste0(...), '\\n', sep = '', file = Sys.getenv('CENSUS_STUB_LOG'), append = TRUE)",
    "get.github.release.source <- function(file) jsonlite::read_json('../jheem_analyses/commoncode/data_manager_sources.json')[[file, exact = TRUE]]",
    "get.data.manager.resolution <- function(data.manager) attr(data.manager, 'jheem.manager.resolution', exact = TRUE)",
    "load.data.manager.from.cache <- function(file, set.as.default = FALSE, offline = FALSE, release.tag = NULL) {",
    "    stub.log('load ', file, ' ', if (is.null(release.tag)) 'ordinary' else release.tag)",
    "    tag <- if (is.null(release.tag)) get.github.release.source(file)$latest_tag else release.tag",
    "    d <- file.path(Sys.getenv('CENSUS_STUB_RELEASES'), tag)",
    "    # A product's own alias is read as the dated release it was promoted from, as the real loader does.",
    "    if (!is.null(release.tag) && identical(tag, get.github.release.source(file)$latest_tag)) {",
    "        tag <- jsonlite::read_json(file.path(d, 'release.json'))$promoted_from; d <- file.path(Sys.getenv('CENSUS_STUB_RELEASES'), tag) }",
    "    if (!nzchar(tag) || !dir.exists(d)) stop('Cannot load.data.manager.from.cache(): Could not resolve GitHub Release tag ', tag, ' (stand-in)')",
    "    meta <- jsonlite::read_json(file.path(d, 'release.json'))",
    "    if (is.null(release.tag)) {   # the ordinary download: the cached copy, no release identity",
    "        dest <- file.path(JHEEM.CACHE.DIR, file); file.copy(file.path(d, meta$asset), dest, overwrite = TRUE)",
    "        return(jheem2::load.data.manager(file = dest, set.as.default = set.as.default))",
    "    }",
    "    dest <- file.path(JHEEM.CACHE.DIR, 'data-managers', file, tag); dir.create(dest, recursive = TRUE, showWarnings = FALSE)",
    "    dest <- file.path(dest, meta$asset); file.copy(file.path(d, meta$asset), dest, overwrite = TRUE)",
    "    m <- jheem2::load.data.manager(file = dest, set.as.default = set.as.default)",
    "    attr(m, 'jheem.manager.resolution') <- list(manager = file, repository = meta$repository, resolved_tag = tag,",
    "                                                asset = meta$asset, sha256 = meta$sha256, local_path = normalizePath(dest))",
    "    m",
    "}")
SOURCES <- list(census.manager.rdata = list(source = "github-release", repo = OLD, latest_tag = "census-manager-latest", asset = "census.manager.rdata"),
                full.census.manager.rdata = list(source = "github-release", repo = NEW, latest_tag = "full-census-manager-latest", asset = "full.census.manager.rdata"))

# 3. The consumers' census statements, run in a fresh R process from the working copy's root ------
DRIVER <- file.path(root, "driver.R")
writeLines(c(
"args <- commandArgs(TRUE); consumer <- args[[1]]; out <- args[[2]]",
"suppressPackageStartupMessages({ library(jheem2); library(dplyr) })",
"`%||%` <- function(a, b) if (is.null(a)) b else a",
"statements <- function(file) as.list(parse(file, keep.source = FALSE))",
"is.assign <- function(e, to) is.call(e) && (identical(e[[1]], as.name('=')) || identical(e[[1]], as.name('<-'))) && identical(deparse(e[[2]]), to)",
"is.call.to <- function(e, f) is.call(e) && identical(e[[1]], as.name(f))",
"is.reader <- function(e) is.call.to(e, 'source') && grepl('full_census_reads.R', paste(deparse(e), collapse = ''), fixed = TRUE)",
"# Every census.manager$data$<outcome>$<metric>$<source>$<ontology>$<stratification> expression in some files (comments ignored)",
"table.reads <- function(files) { code <- unlist(lapply(files, function(f) sub('#.*$', '', readLines(f, warn = FALSE))))",
"  hits <- unique(unlist(regmatches(code, gregexpr('census[.]manager[$]data([$][A-Za-z0-9_.]+){5}', code))))",
"  stats::setNames(lapply(hits, function(h) parse(text = h)[[1]]), hits) }",
"census.of <- function(m) list(sha256 = attr(m, 'census.sha256', exact = TRUE) %||% NA, selection = attr(m, 'census.selection', exact = TRUE) %||% NA,",
"  description = tryCatch(m$description, error = function(e) NA))",
"described <- function(x) list(dims = names(dimnames(x)), years = dimnames(x)[['year', exact = TRUE]])",
"res <- list(consumer = consumer, reads = list(), tables = list(), puts = list())",
"puts <- list()",
"data.manager <- list(put.long.form = function(data, ...) { a <- list(...); d <- data[, sort(names(data)), drop = FALSE]; rownames(d) <- NULL",
"  puts[[length(puts) + 1]] <<- list(ontology = a$ontology.name, source = a$source, rows = nrow(data), columns = sort(names(data)), hash = digest::digest(d)) })",
"res$error <- tryCatch({",
"  if (consumer == 'section1') {",
"    for (e in statements(args[[3]])) if (is.reader(e) || is.assign(e, 'census.manager')) { eval(e, globalenv()); if (is.assign(e, 'census.manager')) res$reads[[1]] <- census.of(census.manager) }",
"    reads <- table.reads(args[[4]])",
"  } else if (consumer == 'merge') {",
"    for (e in statements(args[[3]])) {",
"      if (is.reader(e) || is.assign(e, 'merge.census.sha256') || is.call.to(e, 'require.same.census')) eval(e, globalenv())",
"      else if (is.assign(e, 'census.manager')) { eval(e, globalenv()); res$reads[[length(res$reads) + 1]] <- census.of(census.manager) }",
"      else if (is.assign(e, 'census.deaths.by.county')) { eval(e, globalenv()); res$deaths.columns <- names(census.deaths.by.county) }",
"    }",
"    reads <- table.reads(args[[3]])",
"  } else {",
"    for (f in args[-(1:2)]) source(f)",
"    res$reads[[1]] <- census.of(census.manager)",
"    reads <- table.reads(args[-(1:2)])",
"  }",
"  res$tables <- lapply(reads, function(x) described(eval(x, globalenv())))",
"  NA",
"}, error = function(e) conditionMessage(e))",
"res$puts <- puts",
"jsonlite::write_json(res, out, auto_unbox = TRUE, null = 'null', digits = NA)"), DRIVER)
ARGS <- list(section1 = c(SECTION1, ADULT.POPULATION), merge = MERGE, section3 = SYPHILIS3)

COPIED <- c(READER, DECLARATION, SECTION1, ADULT.POPULATION, MERGE, SYPHILIS3)
case.number <- 0
run <- function(consumer, env = character(), declaration.tag = NULL, sibling = TRUE) {
    case.number <<- case.number + 1
    case <- file.path(root, sprintf("case%02d", case.number)); data <- file.path(case, "a", "jheem-data")
    for (f in COPIED) { dir.create(file.path(data, dirname(f)), recursive = TRUE, showWarnings = FALSE); file.copy(f, file.path(data, f)) }
    if (!is.null(declaration.tag)) {   # change only the declaration's tag line
        d <- readLines(file.path(data, DECLARATION)); tag.line <- grep("^[^#[:space:]]", d)
        stopifnot(length(tag.line) == 1L); d[tag.line] <- declaration.tag; writeLines(d, file.path(data, DECLARATION))
    }
    if (sibling) {
        dir.create(file.path(case, "a", "jheem_analyses", "commoncode"), recursive = TRUE)
        writeLines(STUB.LOADER, file.path(case, "a", "jheem_analyses", "commoncode", "cache_manager.R"))
        write_json(SOURCES, file.path(case, "a", "jheem_analyses", "commoncode", "data_manager_sources.json"), auto_unbox = TRUE)
    }
    dir.create(file.path(case, "cached")); file.copy(FILES$smaller, file.path(case, "cached", "census.manager.rdata"))
    log <- file.path(case, "loader_calls.txt"); file.create(log)
    out <- file.path(case, "result.json")
    command <- paste("cd", shQuote(data), "&&", shQuote(file.path(R.home("bin"), "Rscript")), shQuote(DRIVER), consumer, shQuote(out),
                     paste(shQuote(ARGS[[consumer]]), collapse = " "))
    e <- c(env, CENSUS_STUB_LOG = log, CENSUS_STUB_RELEASES = releases)
    console <- suppressWarnings(system2("bash", c("-c", shQuote(command)), stdout = TRUE, stderr = TRUE,
                                        env = paste0(names(e), "=", shQuote(e))))
    r <- if (file.exists(out)) read_json(out) else list(error = paste(console, collapse = "\n"))
    r$calls <- readLines(log); r$console <- console; r$case <- basename(case)
    r$ordinary.copy <- label.of(census.file.sha256(file.path(case, "cached", "census.manager.rdata")))
    if (nzchar(evidence)) {
        d <- file.path(evidence, r$case); dir.create(d, recursive = TRUE, showWarnings = FALSE)
        file.copy(c(out, log), d); writeLines(console, file.path(d, "console.txt"))
    }
    r
}
loaded <- function(r) vapply(r$reads, function(x) label.of(x$sha256 %||% NA), "")
summary.of <- function(r) {
    what <- if (is.na(r$error %||% NA)) sprintf("reads %s; %d tables; %d puts", paste(loaded(r), collapse = " + "), length(r$tables), length(r$puts))
            else paste("refused:", substr(gsub("\n.*", "", r$error), 1, 150))
    sprintf("[%s] %s; loader calls: %s; ordinary copy: %s", r$case, what,
            if (length(r$calls)) paste(r$calls, collapse = ", ") else "none", r$ordinary.copy)
}
# Every table a step read has exactly its dimensions (as its name lists) and the years its list requires.
tables.ok <- function(r, required) {
    if (!length(r$tables)) return(FALSE)
    all(vapply(names(r$tables), function(expr) {
        key <- strsplit(sub("^census[.]manager[$]data[$]", "", expr), "$", fixed = TRUE)[[1]]
        t <- required[required$outcome == key[1] & required$source == key[3] & required$ontology == key[4] & required$stratification == key[5], ]
        x <- r$tables[[expr]]
        nrow(t) == 1L && setequal(unlist(x$dims), strsplit(key[5], "__", fixed = TRUE)[[1]]) && length(unlist(x$dims)) == length(strsplit(key[5], "__", fixed = TRUE)[[1]]) &&
            all(parse.census.years(t$years) %in% unlist(x$years))
    }, TRUE))
}
expect.read <- function(what, r, fixture, reads = 1L, calls = character(), required, puts = NULL) {
    check(is.na(r$error %||% NA) && identical(loaded(r), rep(fixture, reads)) && identical(r$calls, calls) &&
          identical(r$ordinary.copy, "smaller") && tables.ok(r, required) && (is.null(puts) || length(r$puts) == puts),
          paste(what, "->", summary.of(r)))
}
expect.refusal <- function(what, r, message, calls = character()) {
    check(!is.na(r$error %||% NA) && grepl(message, r$error, fixed = TRUE) && identical(r$calls, calls) && !length(r$puts) &&
          identical(r$ordinary.copy, "smaller"), paste(what, "->", summary.of(r)))
}

# 4. Cases ------
NOV5 <- "census-manager-v2026.11.05"; FULLTAG <- "full-census-manager-v2026.12.21"
nov5.call <- paste("load census.manager.rdata", NOV5); full.call <- paste("load full.census.manager.rdata", FULLTAG)
cat(sprintf("Committed declaration: %s\n", committed))
# The declaration's tag line names the Nov 5 census, or a dated full product; no other setting.
for (d in list(list(NOV5, "legacy", nov5.call), list(FULLTAG, "full", full.call))) {
    tag <- d[[1]]
    expect.read(sprintf("HIV section 1, no settings, declaration %s", tag), run("section1", declaration.tag = tag), d[[2]],
                calls = d[[3]], required = HIV.SECTION1.CENSUS.TABLES)
    r <- run("merge", declaration.tag = tag)
    expect.read(sprintf("HIV merge (interactive), no settings, declaration %s: both reads", tag), r, d[[2]], reads = 2L,
                calls = rep(d[[3]], 2), required = HIV.MERGE.CENSUS.TABLES)
    check(identical(r$reads[[1]]$sha256, r$reads[[2]]$sha256) && setequal(intersect(unlist(r$deaths.columns), c("year", "location")), c("year", "location")),
          sprintf("  ... the two reads have the same SHA-256 (%s), and census deaths has year and location columns", substr(r$reads[[1]]$sha256 %||% "", 1, 12)))
    r3 <- run("section3", declaration.tag = tag)
    expect.read(sprintf("syphilis section 3, no settings, declaration %s", tag), r3, d[[2]], calls = d[[3]],
                required = SYPHILIS.SECTION3.CENSUS.TABLES, puts = 19L)
    if (tag == NOV5) puts.nov5 <- r3$puts else check(identical(r3$puts, puts.nov5), "  ... the same 19 puts as from the Nov 5 census")
}
expect.read(sprintf("HIV section 1, the committed declaration (%s), no settings", committed), run("section1"),
            COMMITTED.FIXTURE, calls = paste("load", census.asset(committed), committed),
            required = HIV.SECTION1.CENSUS.TABLES)
# Dated releases and files named instead of the declaration
expect.read("HIV section 1, FULL_CENSUS_RELEASE=census-manager-v2026.11.05.2 (same-day suffix)",
            run("section1", c(FULL_CENSUS_RELEASE = "census-manager-v2026.11.05.2")), "legacy",
            calls = "load census.manager.rdata census-manager-v2026.11.05.2", required = HIV.SECTION1.CENSUS.TABLES)
expect.read("syphilis section 3, FULL_CENSUS_MANAGER_FILE (a full census file), no analysis checkout",
            run("section3", c(FULL_CENSUS_MANAGER_FILE = FILES$full), sibling = FALSE), "full", required = SYPHILIS.SECTION3.CENSUS.TABLES, puts = 19L)
r <- run("merge", c(CENSUS_MANAGER_CACHE_FILE = FILES$full, CENSUS_MANAGER_SHARED_FILE = FILES$full), sibling = FALSE)
expect.read("HIV merge as the build runs it (both file variables, the verified file), no analysis checkout", r, "full", reads = 2L,
            required = HIV.MERGE.CENSUS.TABLES)
# Refusals
expect.refusal("the smaller census as a full product release (FULL_CENSUS_RELEASE=full-census-manager-v2026.12.22), HIV section 1",
               run("section1", c(FULL_CENSUS_RELEASE = "full-census-manager-v2026.12.22")), "is not the Full Census Manager",
               calls = "load full.census.manager.rdata full-census-manager-v2026.12.22")
expect.refusal("the smaller census as a full census file (FULL_CENSUS_MANAGER_FILE), syphilis section 3: no puts",
               run("section3", c(FULL_CENSUS_MANAGER_FILE = FILES$smaller)), "is not the Full Census Manager")
expect.refusal("the smaller census as the build's verified file (both merge file variables)",
               run("merge", c(CENSUS_MANAGER_CACHE_FILE = FILES$smaller, CENSUS_MANAGER_SHARED_FILE = FILES$smaller), sibling = FALSE),
               "is not the Full Census Manager")
expect.refusal("two settings at once (FULL_CENSUS_MANAGER_FILE and FULL_CENSUS_RELEASE), HIV section 1",
               run("section1", c(FULL_CENSUS_MANAGER_FILE = FILES$full, FULL_CENSUS_RELEASE = NOV5)), "Census selection conflict")
expect.refusal("two settings at once (CENSUS_MANAGER_CACHE_FILE and FULL_CENSUS_RELEASE), HIV merge",
               run("merge", c(CENSUS_MANAGER_CACHE_FILE = FILES$full, FULL_CENSUS_RELEASE = NOV5)), "Census selection conflict")
r <- run("merge", c(CENSUS_MANAGER_CACHE_FILE = FILES[[if (COMMITTED.FIXTURE == "full") "legacy" else "full"]]))
expect.refusal("HIV merge with only its first read's file set: the second read (the declared release) is another file", r,
               "The HIV merge's two census reads give different census files", calls = paste("load", census.asset(committed), committed))
check(is.null(r$deaths.columns), "  ... and census deaths is never built")
expect.refusal("no analysis checkout next to this one, no settings, HIV section 1", run("section1", sibling = FALSE),
               "is read with the analysis checkout's manager loader, ../jheem_analyses/commoncode/cache_manager.R, which is not there")
expect.refusal("no analysis checkout next to this one, no settings, HIV merge", run("merge", sibling = FALSE), "which is not there")
for (k in list(list("section1", "single.year.age.census/year__location__age has dimensions (year_old, location, age)"),
               list("merge", "census.deaths/census/year__location has dimensions (year, area), not exactly (year, location)"),
               list("section3", "has dimensions (year, area)")))
    expect.refusal(sprintf("renamed dimensions (full-census-manager-v2026.12.23), %s", k[[1]]),
                   run(k[[1]], c(FULL_CENSUS_RELEASE = "full-census-manager-v2026.12.23")), k[[2]],
                   calls = "load full.census.manager.rdata full-census-manager-v2026.12.23")
for (k in list(list("section1", "year__location__age__sex has dimensions (year, location, age), not exactly (year, location, age, sex)"),
               list("merge", "census.deaths/census/year__location has dimensions (year), not exactly (year, location)"),
               list("section3", "has dimensions (year), not exactly (year, location)")))
    expect.refusal(sprintf("missing dimensions (full-census-manager-v2026.12.25), %s", k[[1]]),
                   run(k[[1]], c(FULL_CENSUS_RELEASE = "full-census-manager-v2026.12.25")), k[[2]],
                   calls = "load full.census.manager.rdata full-census-manager-v2026.12.25")
expect.refusal("a release whose bytes changed after its digest was published (full-census-manager-v2026.12.24), HIV merge",
               run("merge", c(FULL_CENSUS_RELEASE = "full-census-manager-v2026.12.24")),
               "does not have the identity it was requested with: the loaded file does not have the verified SHA-256 digest",
               calls = "load full.census.manager.rdata full-census-manager-v2026.12.24")
expect.refusal("a release recorded under another repository than its tag's (census-manager-v2026.11.06), syphilis section 3",
               run("section3", c(FULL_CENSUS_RELEASE = "census-manager-v2026.11.06")),
               "repository is CIPHER-Epi/jheem-data, not tfojo1/jheem_analyses", calls = "load census.manager.rdata census-manager-v2026.11.06")
expect.refusal("a missing release (census-manager-v2026.10.01), HIV section 1: no other census is taken",
               run("section1", c(FULL_CENSUS_RELEASE = "census-manager-v2026.10.01")), "Could not resolve GitHub Release tag",
               calls = "load census.manager.rdata census-manager-v2026.10.01")
expect.refusal("FULL_CENSUS_RELEASE=census-manager-latest (the smaller census), HIV merge",
               run("merge", c(FULL_CENSUS_RELEASE = "census-manager-latest")), "census-manager-latest is the smaller census")
# The promoted full census: set, then declared; then a newer census is promoted and nothing else changes.
ALIAS <- "full-census-manager-latest"; alias.call <- paste("load full.census.manager.rdata", ALIAS)
expect.read("HIV section 1, FULL_CENSUS_RELEASE=full-census-manager-latest", run("section1", c(FULL_CENSUS_RELEASE = ALIAS)), "full",
            calls = alias.call, required = HIV.SECTION1.CENSUS.TABLES)
for (promoted in list(list(FULLTAG, "full"), list("full-census-manager-v2026.12.26", "legacy"))) {
    publish(ALIAS, NEW, promoted[[2]], promoted.from = promoted[[1]])
    r <- run("section1", declaration.tag = ALIAS)
    expect.read(sprintf("HIV section 1, the alias declared, promoted from %s", promoted[[1]]), r, promoted[[2]], calls = alias.call,
                required = HIV.SECTION1.CENSUS.TABLES)
    check(any(grepl(paste0("Full census for this step: release ", promoted[[1]], " (SHA-256 "), r$console, fixed = TRUE)),
          "  ... and the step names that dated release")
    expect.read(sprintf("HIV merge, the alias declared, promoted from %s: both reads", promoted[[1]]), run("merge", declaration.tag = ALIAS),
                promoted[[2]], reads = 2L, calls = rep(alias.call, 2), required = HIV.MERGE.CENSUS.TABLES)
    expect.read(sprintf("syphilis section 3, the alias declared, promoted from %s", promoted[[1]]), run("section3", declaration.tag = ALIAS),
                promoted[[2]], calls = alias.call, required = SYPHILIS.SECTION3.CENSUS.TABLES, puts = 19L)
}
publish(ALIAS, NEW, "smaller", promoted.from = "census-manager-latest")
expect.refusal("the alias promoted from something other than a dated full census, HIV section 1", run("section1", declaration.tag = ALIAS),
               "does not say which dated full census it was promoted from", calls = alias.call)
expect.refusal("a declaration naming census-manager-latest, syphilis section 3", run("section3", declaration.tag = "census-manager-latest"),
               "must name exactly one full census release")

# 5. Every table each step reads directly is on that step's list (by exact name) ------
direct.paths <- function(files) {
    code <- unlist(lapply(files, function(f) sub("#.*$", "", readLines(f, warn = FALSE))))
    hits <- unlist(regmatches(code, gregexpr("census[.]manager[$]data([$][A-Za-z0-9_.]+){5}", code)))
    unique(sub("^census[.]manager[$]data[$]", "", hits))
}
listed <- function(tables) unique(paste(tables$outcome, "estimate", tables$source, tables$ontology, tables$stratification, sep = "$"))
check(setequal(direct.paths(ADULT.POPULATION), listed(HIV.SECTION1.CENSUS.TABLES)),
      "every table adult.population.00.25.R reads is on HIV section 1's list, and every listed table is read")
check(all(direct.paths(MERGE) %in% listed(HIV.MERGE.CENSUS.TABLES)), "every table the merge reads directly is on the merge's list")
check(setequal(direct.paths(SYPHILIS3), listed(SYPHILIS.SECTION3.CENSUS.TABLES)),
      "every table syphilis section 3 reads is on its list, and every listed table is read")

unlink(root, recursive = TRUE)
if (length(failures)) { cat(sprintf("%d check(s) failed\n", length(failures))); quit(save = "no", status = 1L) }
cat(sprintf("Full census read checks passed (%d cases run)\n", case.number))
