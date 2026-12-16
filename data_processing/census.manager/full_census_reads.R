# Reading the Full Census Manager in this repository ------
#
# The steps here that read the census need the full manager: HIV section 1
# (hiv.surveillance.processing.for.merging/section.1.processing.R), both census reads of the HIV
# merge (hiv.surveillance.processing.for.merging/updated.data.aggregation.jheem.R) and syphilis
# section 3 (syphilis.manager/section3_cached.census.data.R, then section3_cached.fertility.data.R).
# The ordinary census (census-manager-latest, and the copy an ordinary download leaves in
# cached/census.manager.rdata) may be the smaller census manager, which lacks tables they read.
# This file is the read side only: which census a step reads, and checks that it is the full
# manager with the tables, dimensions and years the step reads. It makes no managers.
#
# Which census a step reads (census.selection()), exactly one of:
#   - the step's own file variable: the HIV merge's CENSUS_MANAGER_CACHE_FILE (first read) and
#     CENSUS_MANAGER_SHARED_FILE (second read), as the HIV build sets them to the file it verified;
#   - FULL_CENSUS_MANAGER_FILE, a full census file;
#   - FULL_CENSUS_RELEASE, a census release;
#   - none of these: the release declared in data_processing/census.manager/FULL_CENSUS_RELEASE.
# Two set at once is an error, never a silent choice. A file is read directly: nothing else is
# needed, so the build reads the file it was handed without another checkout. A release is read
# with the analysis checkout's manager loader, ../jheem_analyses/commoncode/cache_manager.R (the
# checkout layout in import/README.md), and must come back with exactly the identity it was
# requested with. Dated releases are census-manager-vYYYY.MM.DD (census.manager.rdata, the full
# manager in releases made before there were two files) or full-census-manager-vYYYY.MM.DD
# (full.census.manager.rdata), with an optional same-day suffix. full-census-manager-latest is the
# promoted full census: the loader reads the dated release it was promoted from, and the step
# reports that release. census-manager-latest is refused: it is the smaller census.
#
# Each table a step reads is found by its exact name ($ would match a partial name and return
# another table), must be an array whose dimension names are exactly those its name lists (each
# once, in any order: the steps read them by name), and must have the years the step uses,
# looked up by the exact name "year".

read.census.tables <- function(text) {
    tables <- utils::read.table(text = text, header = TRUE, colClasses = "character", stringsAsFactors = FALSE)
    stopifnot(identical(names(tables), c("outcome", "source", "ontology", "stratification", "years")))
    tables
}
parse.census.years <- function(years) {
    ranges <- strsplit(strsplit(years, ",", fixed = TRUE)[[1]], ":", fixed = TRUE)
    as.character(unlist(lapply(ranges, function(r) { r <- as.integer(r); if (length(r) == 1) r else seq(r[[1]], r[[2]]) })))
}

# Tables only the full manager has. A manager without them is not the Full Census Manager.
FULL.CENSUS.MARKERS <- read.census.tables("
outcome    source            ontology               stratification           years
population census.population single.year.age.census year__location__age      2020:2025
population census.population single.year.age.census year__location__age__sex 2020:2025
")

# The census tables HIV section 1 reads (adult.population.00.25.R, sourced by section.1.processing.R).
HIV.SECTION1.CENSUS.TABLES <- read.census.tables("
outcome    source            ontology               stratification                            years
population census.population census                 year__location__age                       2000:2025
population census.population census                 year__location__age__sex                  2000:2025
population census.population census                 year__location__age__race                 2000:2025
population census.population census                 year__location__age__ethnicity            2000:2025
population census.population census                 year__location__age__race__ethnicity      2000:2025
population census.population census                 year__location__age__race__ethnicity__sex 2000:2025
population census.population single.year.age.census year__location__age                       2020:2025
population census.population single.year.age.census year__location__age__sex                  2020:2025
")

# The census tables the HIV merge reads (updated.data.aggregation.jheem.R): census deaths by county
# (as.data.frame.table's year and location columns), and single-year ages for the Oakland TGA
# adult share (tga_migration.R, through pull()). Census deaths have no 2010 or 2020.
HIV.MERGE.CENSUS.TABLES <- read.census.tables("
outcome    source            ontology               stratification      years
deaths     census.deaths     census                 year__location      2001:2009,2011:2019,2021:2025
population census.population single.year.age.census year__location__age 2020:2025
")

# The census tables syphilis section 3 reads: section3_cached.census.data.R all but the last two,
# section3_cached.fertility.data.R (sourced next, from the same manager) the last two.
SYPHILIS.SECTION3.CENSUS.TABLES <- read.census.tables("
outcome    source            ontology                        stratification                            years
population census.population single.year.age.census          year__location__age                       2020:2025
population census.population single.year.age.census          year__location__age__sex                  2020:2025
population census.population census                          year__location                            1970:2025
population census.population census                          year__location__age                       2000:2025
population census.population census                          year__location__sex                       2000:2025
population census.population census                          year__location__race                      2000:2025
population census.population census                          year__location__ethnicity                 2000:2025
population census.population census                          year__location__race__ethnicity           2000:2025
population census.population census                          year__location__age__race                 2000:2025
population census.population census                          year__location__age__ethnicity            2000:2025
population census.population census                          year__location__age__sex                  2000:2025
population census.population census                          year__location__age__race__ethnicity      2000:2025
population census.population census                          year__location__race__ethnicity__sex      2000:2025
population census.population census                          year__location__age__race__ethnicity__sex 2000:2025
deaths     census.deaths     census                          year__location                            2001:2009,2011:2019,2021:2025
deaths     cdc_wonder        census.cdc.wonder.births.deaths year__location__age__race__ethnicity__sex 2001:2020
fertility.rate    cdc.wonder.natality cdc.fertility          year__location__age__race__ethnicity      2007:2023
female.population cdc.wonder.natality cdc.fertility          year__location__age__race__ethnicity      2007:2023
")

# Exact table checks ------

census.table.path <- function(t) paste(t$outcome, "estimate", t$source, t$ontology, t$stratification, sep = "/")

# One table, found by its exact name ($ would match partial names), or NULL if it is absent.
find.census.table <- function(manager, t) {
    x <- manager$data
    for (level in c(t$outcome, "estimate", t$source, t$ontology, t$stratification)) {
        if (!is.list(x) || is.array(x) || !(level %in% names(x))) return(NULL)
        x <- x[[level, exact = TRUE]]
    }
    x
}

# What is wrong with a table's dimensions, or NULL: it must be an array whose dimension names
# are exactly `expected`, each once (none missing, extra, repeated, blank or NA), in any order.
census.dimension.problem <- function(x, expected) {
    dims <- names(dimnames(x))
    if (is.array(x) && !is.null(dims) && !anyNA(dims) && !anyDuplicated(dims) &&
        length(dims) == length(expected) && setequal(dims, expected)) return(NULL)
    sprintf("has dimensions (%s), not exactly (%s)",
            if (!is.array(x)) "not an array" else if (is.null(dims)) "unnamed" else paste(dims, collapse = ", "),
            paste(expected, collapse = ", "))
}

# The problem with one table, or NULL: absent, dimensions not exactly those its name lists, or
# missing years (looked up by the exact name "year").
census.table.problem <- function(manager, t) {
    path <- census.table.path(t)
    x <- find.census.table(manager, t)
    if (is.null(x)) return(paste("not found:", path))
    dp <- census.dimension.problem(x, strsplit(t$stratification, "__", fixed = TRUE)[[1]])
    if (!is.null(dp)) return(paste(path, dp))
    missing <- setdiff(parse.census.years(t$years), dimnames(x)[["year", exact = TRUE]])
    if (length(missing)) paste(path, "is missing years", paste(missing, collapse = ", ")) else NULL
}
census.table.problems <- function(manager, tables)
    unlist(lapply(seq_len(nrow(tables)), function(i) census.table.problem(manager, tables[i, ])))

#' @title Stop unless the manager is the Full Census Manager (has both single-year marker tables)
require.full.census.manager <- function(manager, label = "The census manager") {
    absent <- Filter(function(i) is.null(find.census.table(manager, FULL.CENSUS.MARKERS[i, ])), seq_len(nrow(FULL.CENSUS.MARKERS)))
    if (length(absent))
        stop(label, " is not the Full Census Manager: it lacks the 2020-2025 single-year age tables, as the ",
             "smaller census manager does. Use a dated full-census-manager release, or a dated census-manager ",
             "release published before the switch.\n  ",
             paste("not found:", vapply(absent, function(i) census.table.path(FULL.CENSUS.MARKERS[i, ]), ""), collapse = "\n  "),
             call. = FALSE)
    invisible(TRUE)
}

#' @title Stop unless the manager has every listed table with exactly its dimensions and years
#' @param purpose Names the tables in the message
require.census.tables <- function(manager, tables, label = "The census manager", purpose = "the tables this step reads") {
    problems <- census.table.problems(manager, tables)
    if (length(problems))
        stop(label, " does not have ", purpose, " (each with exactly its dimensions and years):\n  ",
             paste(problems, collapse = "\n  "), call. = FALSE)
    invisible(TRUE)
}

# Which census ------

FULL.CENSUS.RELEASE.FILE <- "data_processing/census.manager/FULL_CENSUS_RELEASE"
# As DATED_CENSUS_TAG in scripts/ci/manager_build.sh
DATED.CENSUS.TAG <- "^(full-)?census-manager-v[0-9]{4}[.][0-9]{2}[.][0-9]{2}([.][0-9]+)?$"
FULL.CENSUS.ALIAS <- "full-census-manager-latest"
CENSUS.LOADER.FILE <- "../jheem_analyses/commoncode/cache_manager.R"

#' @title The census release declared in FULL_CENSUS_RELEASE (one tag; '#' lines ignored)
full.census.release <- function(path = FULL.CENSUS.RELEASE.FILE) {
    if (!file.exists(path))
        stop("The declared full census release is missing: ", path, call. = FALSE)
    lines <- trimws(gsub("\r", "", readLines(path, warn = FALSE)))
    tags <- lines[nzchar(lines) & !startsWith(lines, "#")]
    if (length(tags) != 1 || !(tags == FULL.CENSUS.ALIAS || grepl(DATED.CENSUS.TAG, tags)))
        stop(path, " must name exactly one full census release (", FULL.CENSUS.ALIAS, ", ",
             "full-census-manager-vYYYY.MM.DD or census-manager-vYYYY.MM.DD), not: ", paste(tags, collapse = ", "), call. = FALSE)
    tags
}

#' @title Which census a step reads: list(file, release, origin)
census.selection <- function(step.variable = NULL) {
    variables <- c(step.variable, "FULL_CENSUS_MANAGER_FILE", "FULL_CENSUS_RELEASE")
    values <- Sys.getenv(variables)
    set <- variables[nzchar(values)]
    if (length(set) > 1)
        stop("Census selection conflict: ", paste(set, collapse = " and "), " are all set. Set one, ",
             "or none to use the declared release in ", FULL.CENSUS.RELEASE.FILE, ".", call. = FALSE)
    if (!length(set)) return(list(file = "", release = full.census.release(), origin = FULL.CENSUS.RELEASE.FILE))
    if (set == "FULL_CENSUS_RELEASE") return(list(file = "", release = values[[set]], origin = set))
    list(file = values[[set]], release = "", origin = set)
}

census.asset <- function(tag) if (startsWith(tag, "full-")) "full.census.manager.rdata" else "census.manager.rdata"

census.file.sha256 <- function(path) digest::digest(path, algo = "sha256", file = TRUE)

# Loading ------

#' @title The verified release identity of a census the release loader returned
#' @description The analysis checkout's loader attaches the release it resolved and verified
#'   (get.data.manager.resolution()). Stop unless it is exactly the requested release: the same
#'   dated tag (for full-census-manager-latest, the dated full census it was promoted from) and
#'   asset, the repository the loader's configuration gives for that tag (a release
#'   published before a repository move stays on its original repository, if the loader routes
#'   such releases: legacy_releases), a SHA-256 digest, and loaded bytes with that digest. Every
#'   field is read by its exact name.
#' @return list(release, sha256): the dated release, and the SHA-256 digest of the loaded file
census.release.identity <- function(manager, tag, asset) {
    resolution <- if (exists("get.data.manager.resolution", mode = "function")) get.data.manager.resolution(manager)
    source <- if (exists("get.github.release.source", mode = "function")) get.github.release.source(asset)
    label <- paste0("The census from release ", tag)
    exactly <- function(x, name) if (is.list(x)) x[[name, exact = TRUE]]
    one <- function(x) if (is.character(x) && length(x) == 1 && !is.na(x)) x else NA_character_
    if (tag == FULL.CENSUS.ALIAS) {
        resolved <- one(exactly(resolution, "resolved_tag"))
        if (is.na(resolved) || !startsWith(resolved, "full-") || !grepl(DATED.CENSUS.TAG, resolved))
            stop(label, " does not say which dated full census it was promoted from: ", resolved, call. = FALSE)
        tag <- resolved
    }
    if (is.list(source) && !is.null(exactly(source, "legacy_releases"))) {
        if (!exists("github.release.source.for.tag", mode = "function"))
            stop(label, " cannot be checked: the loader configuration lists releases on another repository, ",
                 "and this loader cannot route them", call. = FALSE)
        source <- github.release.source.for.tag(source, tag, paste0(label, ": "))
    }
    repo <- one(exactly(source, "repo"))
    if (is.na(repo))
        stop(label, " cannot be checked: the loader configuration has no repository for ", asset, call. = FALSE)
    if (!is.list(resolution))
        stop(label, " has no verified release identity (tag, repository and SHA-256)", call. = FALSE)
    field <- function(name) one(exactly(resolution, name))
    sha256 <- field("sha256")
    problems <- c(
        if (!identical(field("resolved_tag"), tag)) paste0("resolved tag is ", field("resolved_tag")),
        if (!identical(field("asset"), asset)) paste0("asset is ", field("asset")),
        if (!identical(field("repository"), repo)) paste0("repository is ", field("repository"), ", not ", repo),
        if (is.na(sha256) || !grepl("^[0-9a-f]{64}$", sha256)) "SHA-256 digest is missing or malformed")
    if (!length(problems)) {
        path <- field("local_path")
        if (is.na(path) || !file.exists(path)) problems <- "the verified file is missing"
        else if (!identical(census.file.sha256(path), sha256))
            problems <- "the loaded file does not have the verified SHA-256 digest"
    }
    if (length(problems))
        stop(label, " does not have the identity it was requested with: ", paste(problems, collapse = "; "), call. = FALSE)
    list(release = tag, sha256 = sha256)
}

#' @title Load a census release with the analysis checkout's loader
load.census.release <- function(tag, origin) {
    if (tag != FULL.CENSUS.ALIAS && !grepl(DATED.CENSUS.TAG, tag))
        stop("'", tag, "' (", origin, ") is not a full census release (", FULL.CENSUS.ALIAS, ", ",
             "full-census-manager-vYYYY.MM.DD or census-manager-vYYYY.MM.DD). ",
             "census-manager-latest is the smaller census.", call. = FALSE)
    if (!exists("load.data.manager.from.cache", mode = "function")) {
        if (!file.exists(CENSUS.LOADER.FILE))
            stop("The census release ", tag, " (", origin, ") is read with the analysis checkout's manager loader, ",
                 CENSUS.LOADER.FILE, ", which is not there. Keep jheem_analyses next to this checkout ",
                 "(import/README.md), or set FULL_CENSUS_MANAGER_FILE to a full census file.", call. = FALSE)
        source(CENSUS.LOADER.FILE)
    }
    asset <- census.asset(tag)
    manager <- load.data.manager.from.cache(asset, set.as.default = FALSE, release.tag = tag)
    c(list(manager = manager), census.release.identity(manager, tag, asset))
}

#' @title Load the Full Census Manager for a step that reads it
#' @param required The tables the step reads (read.census.tables()), checked by exact name,
#'   dimensions and years
#' @param step.variable The step's own file variable, if it has one
#' @return The manager, with attributes "census.sha256" (the SHA-256 of the bytes loaded),
#'   "census.source" and "census.selection"
load.full.census.manager <- function(required = FULL.CENSUS.MARKERS, step.variable = NULL) {
    selection <- census.selection(step.variable)
    if (nzchar(selection$file)) {
        file <- selection$file
        if (!file.exists(file)) stop(selection$origin, " does not exist: ", file, call. = FALSE)
        sha256 <- census.file.sha256(file)
        described <- paste0("file ", file, " (SHA-256 ", sha256, ", from ", selection$origin, ")")
        manager <- load.data.manager(file = file, name = "census.manager", set.as.default = FALSE)
        hint <- paste0(" Set ", selection$origin, " to a full.census.manager.rdata, or to the census.manager.rdata ",
                       "of a census-manager release made before the switch (e.g. census-manager-v2026.11.05).")
    } else {
        loaded <- load.census.release(selection$release, selection$origin)
        manager <- loaded$manager; sha256 <- loaded$sha256
        described <- paste0("release ", loaded$release, " (SHA-256 ", sha256, ", from ", selection$origin,
                            if (loaded$release != selection$release) paste0(", ", selection$release), ")")
        hint <- ""
    }
    label <- paste("The census from", described)
    tryCatch({
        require.full.census.manager(manager, label)
        require.census.tables(manager, required, label)
    }, error = function(e) stop(conditionMessage(e), hint, call. = FALSE))
    cat("Full census for this step:", described, "\n")
    attr(manager, "census.source") <- described
    attr(manager, "census.sha256") <- sha256
    attr(manager, "census.selection") <- selection$origin
    invisible(manager)
}

#' @title The SHA-256 digest load.full.census.manager() recorded on a census (exact name), or NULL
census.digest <- function(manager) attr(manager, "census.sha256", exact = TRUE)

#' @title Stop if a second census read in one step is not the same bytes as the first
#' @description Both reads must carry a SHA-256 digest (set by load.full.census.manager()), and
#'   the digests must be equal. A missing digest is a refusal, not a match.
require.same.census <- function(first.sha256, manager, what) {
    valid <- function(x) is.character(x) && length(x) == 1 && !is.na(x) && grepl("^[0-9a-f]{64}$", x)
    second.sha256 <- census.digest(manager)
    if (!valid(first.sha256) || !valid(second.sha256))
        stop(what, " cannot be compared: ", if (!valid(first.sha256)) "the first" else "the second",
             " has no SHA-256 digest. Load each with load.full.census.manager().", call. = FALSE)
    if (!identical(first.sha256, second.sha256))
        stop(what, " give different census files (SHA-256 ", first.sha256, " and ",
             second.sha256, "). Use one census for the whole step.", call. = FALSE)
    invisible(TRUE)
}
