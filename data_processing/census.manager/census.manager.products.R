# The Full Census Manager and the smaller Census Manager ------
#
# Zoe's request (December 2026): a smaller census manager is the ordinary "Census Manager"
# and the complete merge is the "Full Census Manager". Each build makes both, and releases
# them as two dated releases with the same date:
#   full-census-manager-v*  full.census.manager.rdata   everything the merge builds
#   census-manager-v*       census.manager.rdata        the full manager with the data
#                                                       listed below removed
# The smaller manager is always made from a full manager the caller passes in
# (make_census_pair.R: the file the build has just merged). Nothing here reads the shared
# drive, a cache or a release. Which census a data preparation step reads is decided in
# full_census_reads.R, not here; don't source both files in one session (both define
# require.full.census.manager()). Needs jheem2, openssl and jsonlite.
#
# What make.smaller.census.manager() removes (Zoe's rules):
#  'population' outcome:
#   1. Any stratification that is not total (year__location) or fully
#      stratified (year__location + age, race, ethnicity, sex). This also removes
#      the 2020-2025 single-year age-alone data.
#   2. Single-year age * sex (single.year.age.census) for 2020-2025.
#   3. 2018-2019 data from CDC Wonder (source 'cdc_wonder').
#  'births.denominator' outcome: removed entirely.
#  'deaths' outcome: the county-level 'census.deaths' source.
# Kept on purpose:
#  - Single-year age population for 2005-2017 (Census SAS files). It is fully
#    stratified in 'single.year.age.census', so rule 1 keeps it; a check stops if
#    it went missing.
#  - Every year of total population (year__location). SHIELD weights state
#    mortality by county population over the decades 2001-2010 and 2011-2020, and
#    jheem2 returns a decade only if every one of its years is present; without
#    2000-2007 the first decade disappears and Washington's results change.
#    verify.smaller.census.manager() requests both decades on each manager.
#
# Why not remove.data(): it only overwrites values with NA, so the arrays (and the
# file) stay the same size. Here the arrays themselves are subset, which is what
# makes the manager smaller.

# Settings ------
SINGLE.YEAR.AGE.SEX.YEARS.TO.REMOVE <- as.character(2020:2025)
CDC.WONDER.YEARS.TO.REMOVE <- as.character(2018:2019)
SINGLE.YEAR.AGE.YEARS.TO.KEEP <- as.character(2005:2017)

FULL.STRATIFICATION.DIMENSIONS <- c("age", "race", "ethnicity", "sex")

# A data manager keeps four parallel nested lists, indexed
# [[outcome]][[metric]][[source]][[ontology]][[stratification]]: the values (i.data),
# their url and details (i.url, i.details) and their source-record IDs (i.metadata,
# which pull() uses). All four must be trimmed alike, or the source records stop
# lining up with the values.
CENSUS.ARRAY.TYPES <- c("i.data", "i.url", "i.details", "i.metadata")

# Lists of census tables, one per row, for read.census.tables(). 'years' is a
# comma-separated list of years or first:last ranges.
read.census.tables <- function(text) {
    tables <- utils::read.table(text = text, header = TRUE, colClasses = "character",
                                stringsAsFactors = FALSE)
    stopifnot(identical(names(tables), c("outcome", "source", "ontology", "stratification", "years")))
    tables
}

# Tables only the full manager has. A manager without them is not the Full Census Manager.
FULL.CENSUS.MARKERS <- read.census.tables("
outcome    source            ontology               stratification           years
population census.population single.year.age.census year__location__age      2020:2025
population census.population single.year.age.census year__location__age__sex 2020:2025
")

# The decades SHIELD requests when it weights state mortality by county population
# (DEFAULT.MORTALITY.RATE.YEARS in applications/SHIELD/shield_source_code.R).
SHIELD.MORTALITY.DECADES <- c("2001-2010", "2011-2020")

parse.census.years <- function(years) {
    ranges <- strsplit(strsplit(years, ",", fixed = TRUE)[[1]], ":", fixed = TRUE)
    as.character(unlist(lapply(ranges, function(r) {
        r <- as.integer(r)
        if (length(r) == 1) r else seq(r[[1]], r[[2]])
    })))
}

census.table.path <- function(outcome, source, ontology, stratification, metric = "estimate")
    paste(outcome, metric, source, ontology, stratification, sep = "/")

# Exact table lookups ------

#' @title One census table, found by its exact name
#' @description `$` matches partial names. On the smaller manager,
#'   census.manager$data$population$estimate$census.population$single.year.age.census$year__location__age
#'   silently returns year__location__age__race__ethnicity__sex (2005-2017). This
#'   stops instead, and also stops if any of `years` is missing.
census.table <- function(manager, outcome, source, ontology, stratification,
                         years = NULL, metric = "estimate") {
    path <- census.table.path(outcome, source, ontology, stratification, metric)
    x <- manager$data
    for (level in c(outcome, metric, source, ontology, stratification)) {
        if (!is.list(x) || is.array(x) || !(level %in% names(x)))
            stop("Census table not found: ", path, call. = FALSE)
        x <- x[[level]]
    }
    missing.years <- setdiff(years, dimnames(x)$year)
    if (length(missing.years))
        stop("Census table ", path, " is missing years ", paste(missing.years, collapse = ", "),
             call. = FALSE)
    x
}

#' @title Stop unless the manager has every listed table with its years
#' @param tables A data frame from read.census.tables()
#' @param label Names the manager in the error message
require.census.tables <- function(manager, tables, label = "The census manager") {
    problems <- character()
    for (i in seq_len(nrow(tables))) {
        t <- tables[i, ]
        problem <- tryCatch({
            census.table(manager, t$outcome, t$source, t$ontology, t$stratification,
                         years = parse.census.years(t$years))
            NULL
        }, error = function(e) conditionMessage(e))
        problems <- c(problems, problem)
    }
    if (length(problems))
        stop(label, " does not have the tables this step needs:\n  ",
             paste(problems, collapse = "\n  "), call. = FALSE)
    invisible(TRUE)
}

#' @title Stop unless the manager is the Full Census Manager
require.full.census.manager <- function(manager, label = "The census manager") {
    if (!is.full.census.manager(manager))
        stop(label, " is not the Full Census Manager: it lacks the 2020-2025 single-year age tables ",
             "(", paste(FULL.CENSUS.MARKERS$stratification, collapse = ", "), "), as the smaller ",
             "census manager does. Use full.census.manager.rdata, or a dated census-manager release ",
             "published before the switch.", call. = FALSE)
    invisible(TRUE)
}

is.full.census.manager <- function(manager)
    isTRUE(tryCatch(require.census.tables(manager, FULL.CENSUS.MARKERS), error = function(e) FALSE))

# Array helpers ------

census.private <- function(manager) manager$.__enclos_env__$private

#' @title Flatten one nested data manager list into a list of arrays named by path
census.flatten <- function(x) {
    out <- list()
    for (o in names(x)) for (m in names(x[[o]])) for (s in names(x[[o]][[m]]))
        for (on in names(x[[o]][[m]][[s]])) for (st in names(x[[o]][[m]][[s]][[on]]))
            out[[paste(o, m, s, on, st, sep = "/")]] <- x[[o]][[m]][[s]][[on]][[st]]
    out
}

# The array types this version of jheem2 keeps (older versions have no i.metadata)
census.array.types <- function(manager) {
    pe <- census.private(manager)
    CENSUS.ARRAY.TYPES[vapply(CENSUS.ARRAY.TYPES, function(type) exists(type, envir = pe, inherits = FALSE) &&
                                  !is.null(pe[[type]]), logical(1))]
}

#' @title Where url, details or source-record IDs do not line up with the values
#' @return Character vector of problems; empty if aligned
census.alignment.problems <- function(manager) {
    pe <- census.private(manager)
    values <- census.flatten(pe$i.data)
    problems <- character()
    for (type in setdiff(census.array.types(manager), "i.data")) {
        other <- census.flatten(pe[[type]])
        missing <- setdiff(names(values), names(other))
        extra <- setdiff(names(other), names(values))
        if (length(missing))
            problems <- c(problems, paste0(type, " lacks ", length(missing), " array(s), e.g. ", missing[[1]]))
        if (length(extra))
            problems <- c(problems, paste0(type, " has ", length(extra), " array(s) with no values, e.g. ", extra[[1]]))
        for (key in intersect(names(values), names(other)))
            if (!identical(dimnames(values[[key]]), dimnames(other[[key]])))
                problems <- c(problems, paste0(type, " dimensions differ from the values for ", key))
    }
    problems
}

stop.on.census.problems <- function(label, problems) {
    if (length(problems))
        stop(label, ":\n  ", paste(problems, collapse = "\n  "), call. = FALSE)
    invisible(TRUE)
}

#' @title Drop years from one stratification array
#' @param arr An array from the data manager (values, url, details or IDs) with a 'year' dimension
#' @param years.to.remove Character vector of years to drop
#' @return The subset array, or NULL if no years remain
drop.years.from.array <- function(arr, years.to.remove) {
    dim.names <- dimnames(arr)
    if (is.null(arr) || !("year" %in% names(dim.names))) return(arr)

    keep <- !(dim.names$year %in% years.to.remove)
    if (all(keep)) return(arr)
    if (!any(keep)) return(NULL)

    indices <- lapply(dim(arr), seq_len)
    indices[[which(names(dim.names) == "year")]] <- which(keep)
    do.call(`[`, c(list(arr), indices, list(drop = FALSE)))
}

#' @title Apply a function to every stratification array of one outcome
#' @param private.env The data manager's private environment
#' @param fn function(arr, metric, source, ontology, stratification) returning the new array or NULL
#' @return Nothing; updates every array type in place
modify.outcome.arrays <- function(private.env, outcome, fn) {
    for (data.type in CENSUS.ARRAY.TYPES) {
        outcome.list <- private.env[[data.type]][[outcome]]
        if (is.null(outcome.list)) next

        for (metric in names(outcome.list))
            for (source in names(outcome.list[[metric]]))
                for (ontology in names(outcome.list[[metric]][[source]]))
                    for (strat in names(outcome.list[[metric]][[source]][[ontology]])) {
                        arr <- outcome.list[[metric]][[source]][[ontology]][[strat]]
                        # Assigning NULL to a list element deletes it
                        outcome.list[[metric]][[source]][[ontology]][[strat]] <-
                            fn(arr, metric, source, ontology, strat)
                    }

        private.env[[data.type]][[outcome]] <- prune.empty(outcome.list)
    }
}

#' @title Drop empty elements from a nested list, bottom up
prune.empty <- function(x) {
    if (!is.list(x) || is.array(x)) return(x)
    x <- lapply(x, prune.empty)
    x[!vapply(x, function(el) is.null(el) || (is.list(el) && !is.array(el) && length(el) == 0), logical(1))]
}

#' @title List each stratification array of one outcome with its years
#' @return A data frame: metric, source, ontology, stratification, years, n.values
summarize.outcome <- function(private.env, outcome) {
    outcome.list <- private.env$i.data[[outcome]]
    rows <- list()
    for (metric in names(outcome.list))
        for (source in names(outcome.list[[metric]]))
            for (ontology in names(outcome.list[[metric]][[source]]))
                for (strat in names(outcome.list[[metric]][[source]][[ontology]])) {
                    arr <- outcome.list[[metric]][[source]][[ontology]][[strat]]
                    years <- dimnames(arr)$year
                    rows[[length(rows) + 1]] <- data.frame(
                        metric = metric, source = source, ontology = ontology,
                        stratification = strat,
                        years = if (is.null(years)) NA else paste(range(years), collapse = "-"),
                        n.values = length(arr))
                }
    do.call(rbind, rows)
}

is.total.or.fully.stratified <- function(arr) {
    other.dims <- setdiff(names(dimnames(arr)), c("year", "location"))
    length(other.dims) == 0 || setequal(other.dims, FULL.STRATIFICATION.DIMENSIONS)
}

# The transformation ------

#' @title Make the smaller census manager from a full census manager
#' @param full.manager The Full Census Manager, already in memory. It is not changed.
#' @param full.sha256 Optional SHA-256 of the file full.manager was saved to or
#'   loaded from; recorded in the smaller manager's description.
#' @return The smaller manager, named 'census.manager' by default
make.smaller.census.manager <- function(full.manager, full.sha256 = NULL,
                                        name = "census.manager", description = NULL,
                                        verbose = TRUE) {
    require.full.census.manager(full.manager, "The input to make.smaller.census.manager()")
    stop.on.census.problems("The input census manager is not internally consistent",
                            census.alignment.problems(full.manager))
    if (is.null(description))
        description <- paste0("Census manager trimmed to the population, births and deaths data used by the models",
                              if (!is.null(full.sha256))
                                  paste0("; made from the full census manager with SHA-256 ", full.sha256))

    # Work on a copy so the full manager is left as it was
    smaller <- copy.data.manager(full.manager, name = name, description = description)
    private.env <- census.private(smaller)

    if (verbose) {
        cat("=== Population BEFORE ===\n")
        print(summarize.outcome(private.env, "population"))
    }

    # Population: keep only total and fully stratified
    modify.outcome.arrays(private.env, "population", function(arr, metric, source, ontology, strat) {
        if (is.total.or.fully.stratified(arr)) arr else NULL
    })

    # Population: single-year age * sex for 2020-2025
    # (rule 1 already drops a year__location__age__sex array; this also catches the
    # 2020-2025 years if they sit in a fully stratified single-year array)
    modify.outcome.arrays(private.env, "population", function(arr, metric, source, ontology, strat) {
        dims <- names(dimnames(arr))
        if (ontology == "single.year.age.census" && all(c("age", "sex") %in% dims))
            drop.years.from.array(arr, SINGLE.YEAR.AGE.SEX.YEARS.TO.REMOVE)
        else arr
    })

    # Population: CDC Wonder 2018-2019
    modify.outcome.arrays(private.env, "population", function(arr, metric, source, ontology, strat) {
        if (source == "cdc_wonder") drop.years.from.array(arr, CDC.WONDER.YEARS.TO.REMOVE) else arr
    })

    # births.denominator: remove entirely
    for (data.type in CENSUS.ARRAY.TYPES)
        if (!is.null(private.env[[data.type]]))
            private.env[[data.type]][["births.denominator"]] <- NULL

    # Also un-register it, unless another outcome uses it as a denominator
    uses.births.denominator <- vapply(private.env$i.outcome.info, function(info) {
        identical(info$denominator.outcome, "births.denominator")
    }, logical(1))
    if (!any(uses.births.denominator)) {
        private.env$i.outcome.info[["births.denominator"]] <- NULL
    } else {
        cat("Note: births.denominator data removed but kept registered; it is the denominator for:",
            paste(names(uses.births.denominator)[uses.births.denominator], collapse = ", "), "\n")
    }

    # deaths: remove county-level census.deaths
    modify.outcome.arrays(private.env, "deaths", function(arr, metric, source, ontology, strat) {
        if (source == "census.deaths") NULL else arr
    })

    # A copy keeps the full manager's load record; the contents have now changed
    if (!is.null(private.env$i.provenance)) private.env$i.provenance$modified <- TRUE

    # Checks
    population.after <- summarize.outcome(private.env, "population")
    if (verbose) {
        cat("\n=== Population AFTER ===\n")
        print(population.after)
    }

    # Single-year age population for 2005-2017 must still be there
    single.year.full <- population.after[population.after$ontology == "single.year.age.census", ]
    single.year.years <- unique(unlist(lapply(seq_len(nrow(single.year.full)), function(i) {
        r <- single.year.full[i, ]
        arr <- private.env$i.data$population[[r$metric]][[r$source]][[r$ontology]][[r$stratification]]
        if ("age" %in% names(dimnames(arr))) dimnames(arr)$year
    })))
    missing.years <- setdiff(SINGLE.YEAR.AGE.YEARS.TO.KEEP, single.year.years)
    if (length(missing.years) > 0)
        stop("Single-year age population is missing for: ", paste(missing.years, collapse = ", "))

    stopifnot(is.null(private.env$i.data[["births.denominator"]]))
    stopifnot(!("census.deaths" %in% unlist(lapply(private.env$i.data$deaths, names))))
    stop.on.census.problems("The smaller census manager is not internally consistent",
                            census.alignment.problems(smaller))

    invisible(smaller)
}

# Checking a full/smaller pair ------

#' @title Zoe's rules restated per array, to check the transformation
#' @return list(years = the years the smaller manager should keep, or character(0)
#'   if the array goes; reason = why anything was removed)
smaller.census.expectation <- function(outcome, source, ontology, dims, years) {
    gone <- function(reason) list(years = character(), reason = reason)
    if (outcome == "births.denominator") return(gone("births.denominator removed"))
    if (outcome == "deaths" && source == "census.deaths") return(gone("census.deaths removed"))
    if (outcome != "population" || is.null(years)) return(list(years = years, reason = ""))
    strata <- setdiff(dims, c("year", "location"))
    if (length(strata) && !setequal(strata, FULL.STRATIFICATION.DIMENSIONS))
        return(gone("partial stratification removed"))
    keep <- years
    reasons <- character()
    drop <- function(remove, reason) {
        if (any(keep %in% remove)) {
            keep <<- keep[!(keep %in% remove)]
            reasons <<- c(reasons, reason)
        }
    }
    if (ontology == "single.year.age.census" && all(c("age", "sex") %in% dims))
        drop(SINGLE.YEAR.AGE.SEX.YEARS.TO.REMOVE, "single-year age x sex 2020-2025 removed")
    if (source == "cdc_wonder") drop(CDC.WONDER.YEARS.TO.REMOVE, "CDC Wonder 2018-2019 removed")
    list(years = keep, reason = paste(reasons, collapse = "; "))
}

keep.years.of.array <- function(arr, years) {
    indices <- lapply(dim(arr), seq_len)
    indices[[which(names(dimnames(arr)) == "year")]] <- match(years, dimnames(arr)$year)
    do.call(`[`, c(list(arr), indices, list(drop = FALSE)))
}

metadata.ids <- function(id.arrays)
    sort(unique(as.integer(stats::na.omit(unlist(lapply(id.arrays, as.vector), use.names = FALSE)))))

#' @title Total population for whole decades, requested as SHIELD requests it
#' @description get.general.mortality.rates() asks pull() for county population with
#'   year = c("2001-2010", "2011-2020") from the 'census' ontology. pull() returns a
#'   decade only if every one of its years is present.
#' @return The pulled array, or NULL if pull() returns nothing
census.decade.totals <- function(manager, decades = SHIELD.MORTALITY.DECADES, locations = NULL) {
    if (is.null(locations)) {
        totals <- manager$data[["population"]][["estimate"]][["census.population"]][["census"]][["year__location"]]
        if (is.null(totals)) return(NULL)
        locations <- dimnames(totals)$location
    }
    manager$pull(outcome = "population", dimension.values = list(location = locations, year = decades),
                 from.ontology.names = "census")
}

#' @title Where the smaller manager answers SHIELD's decade request differently from the full one
census.decade.problems <- function(full, smaller, decades = SHIELD.MORTALITY.DECADES) {
    asked <- paste(decades, collapse = " and ")
    pulled <- function(manager) tryCatch(census.decade.totals(manager, decades),
                                         error = function(e) structure(conditionMessage(e), class = "census.pull.error"))
    a <- pulled(full)
    if (is.null(a)) return(character())  # the full manager has no total population to request
    if (inherits(a, "census.pull.error")) return(paste0("the full manager's total population for ", asked, " cannot be pulled: ", a))
    b <- pulled(smaller)
    if (inherits(b, "census.pull.error")) return(paste0("total population for ", asked, " cannot be pulled: ", b))
    if (is.null(b)) return(paste0("total population for ", asked, " is missing"))
    years <- function(x) paste0(min(dimnames(x)$year), "-", max(dimnames(x)$year), " (", length(dimnames(x)$year), " years)")
    if (!identical(dimnames(a)$year, dimnames(b)$year))
        return(paste0("total population requested for ", asked, " covers ", years(b), ", not ", years(a)))
    if (!identical(a, b)) return(paste0("total population for ", asked, " differs from the full manager"))
    character()
}

#' @title Check that a smaller manager is exactly the full manager with Zoe's removals
#' @description For every array of the full manager: removed if and only if the
#'   rules remove it; otherwise the same dimensions apart from the removed years,
#'   and values, url, details and source-record IDs identical to the full
#'   manager's at the kept years. Registrations and source records must be the
#'   same, except that births.denominator is un-registered. Both managers must
#'   also answer SHIELD's request for total population by decade identically.
#' @return A list: arrays (one row per full array), problems, source-record counts
verify.smaller.census.manager <- function(full, smaller, stop.on.problem = TRUE) {
    problems <- c(if (length(p <- census.alignment.problems(full))) paste("full:", p),
                  if (length(p <- census.alignment.problems(smaller))) paste("smaller:", p))
    fp <- census.private(full)
    sp <- census.private(smaller)
    types <- census.array.types(full)
    if (!identical(types, census.array.types(smaller)))
        problems <- c(problems, "the two managers keep different array types")
    f <- lapply(stats::setNames(types, types), function(type) census.flatten(fp[[type]]))
    s <- lapply(stats::setNames(types, types), function(type) census.flatten(sp[[type]]))

    year.label <- function(y) if (length(y)) paste0(min(y), "-", max(y), " (", length(y), ")") else ""
    rows <- list()
    for (key in names(f$i.data)) {
        parts <- strsplit(key, "/", fixed = TRUE)[[1]]
        arr <- f$i.data[[key]]
        years <- dimnames(arr)$year
        expected <- smaller.census.expectation(parts[[1]], parts[[3]], parts[[4]], names(dimnames(arr)), years)
        expected.status <- if (!is.null(years) && !length(expected$years)) "removed" else
            if (identical(expected$years, years)) "kept" else "trimmed"
        kept <- s$i.data[[key]]
        status <- if (is.null(kept)) "removed" else if (identical(dimnames(kept), dimnames(arr))) "kept" else "trimmed"
        if (status != expected.status)
            problems <- c(problems, paste0(key, ": ", status, ", expected ", expected.status))
        else if (status != "removed") {
            want <- dimnames(arr)
            if (!is.null(years)) want$year <- expected$years
            if (!identical(dimnames(kept), want))
                problems <- c(problems, paste0(key, ": dimensions differ from the expected subset"))
            else for (type in types) {
                expected.arr <- if (status == "kept") f[[type]][[key]] else keep.years.of.array(f[[type]][[key]], want$year)
                if (!identical(s[[type]][[key]], expected.arr))
                    problems <- c(problems, paste0(key, ": ", type, " differs from the full manager"))
            }
        }
        rows[[length(rows) + 1]] <- data.frame(
            outcome = parts[[1]], metric = parts[[2]], source = parts[[3]], ontology = parts[[4]],
            stratification = parts[[5]], status = status, reason = expected$reason,
            years.full = year.label(years), years.smaller = year.label(dimnames(kept)$year),
            cells.full = length(arr), cells.smaller = length(kept), stringsAsFactors = FALSE)
    }
    extra <- setdiff(names(s$i.data), names(f$i.data))
    if (length(extra)) problems <- c(problems, paste0("arrays not in the full manager: ", paste(extra, collapse = ", ")))
    problems <- c(problems, census.decade.problems(full, smaller))

    # Registrations: only births.denominator may go, and only if nothing uses it as a denominator
    used.as.denominator <- any(vapply(fp$i.outcome.info, function(info)
        identical(info$denominator.outcome, "births.denominator"), logical(1)))
    expected.unregistered <- if ("births.denominator" %in% names(fp$i.outcome.info) && !used.as.denominator)
        "births.denominator" else character()
    if (!setequal(setdiff(names(fp$i.outcome.info), names(sp$i.outcome.info)), expected.unregistered) ||
        length(setdiff(names(sp$i.outcome.info), names(fp$i.outcome.info))))
        problems <- c(problems, "registered outcomes differ beyond births.denominator")
    same <- function(a, b) isTRUE(all.equal(a, b))
    for (o in intersect(names(fp$i.outcome.info), names(sp$i.outcome.info)))
        if (!same(fp$i.outcome.info[[o]], sp$i.outcome.info[[o]]))
            problems <- c(problems, paste0("outcome registration differs: ", o))
    for (field in c("i.ontologies", "i.source.info", "i.parent.source.info"))
        if (!same(fp[[field]], sp[[field]])) problems <- c(problems, paste0(field, " differs"))
    for (field in c("i.url.list", "i.details.list", "i.metadata.fields", "i.metadata.records", "i.metadata.keys"))
        if (!identical(fp[[field]], sp[[field]])) problems <- c(problems, paste0(field, " differs"))

    # Source records: every ID the smaller manager uses is a record the full manager uses
    ids.full <- if ("i.metadata" %in% types) metadata.ids(f$i.metadata) else integer()
    ids.smaller <- if ("i.metadata" %in% types) metadata.ids(s$i.metadata) else integer()
    if (length(setdiff(ids.smaller, ids.full)) || any(ids.smaller > length(sp$i.metadata.records)))
        problems <- c(problems, "the smaller manager uses source records the full manager does not")

    arrays <- do.call(rbind, rows)
    report <- list(arrays = arrays, problems = problems,
                   arrays.full = nrow(arrays), arrays.smaller = sum(arrays$status != "removed"),
                   arrays.removed = sum(arrays$status == "removed"), arrays.trimmed = sum(arrays$status == "trimmed"),
                   cells.full = sum(arrays$cells.full), cells.smaller = sum(arrays$cells.smaller),
                   source.records = length(sp$i.metadata.records),
                   source.records.used.full = length(ids.full),
                   source.records.used.smaller = length(ids.smaller),
                   source.records.no.longer.used = setdiff(ids.full, ids.smaller))
    if (stop.on.problem)
        stop.on.census.problems("The smaller census manager does not match the full manager", problems)
    invisible(report)
}

# Files and lineage ------

census.file.sha256 <- function(path) {
    connection <- file(path, open = "rb")
    on.exit(close(connection), add = TRUE)
    as.vector(as.character(openssl::sha256(connection)))
}

CENSUS.PRODUCTS.FILE <- "data_processing/census.manager/census.manager.products.R"

census.code.revision <- function(path = CENSUS.PRODUCTS.FILE) {
    git <- function(...) tryCatch(suppressWarnings(system2("git", c("-C", dirname(path), ...),
                                                            stdout = TRUE, stderr = FALSE)),
                                  error = function(e) character())
    commit <- git("rev-parse", "HEAD")
    status <- git("status", "--porcelain", "--", basename(path))
    list(file = path,
         sha256 = if (file.exists(path)) census.file.sha256(path) else NA_character_,
         git_commit = if (length(commit) == 1 && grepl("^[0-9a-f]{40}$", commit)) commit else NA_character_,
         git_status = if (length(commit) != 1) "unknown" else if (length(status)) "modified" else "clean")
}

#' @title Save a census manager as a one-object file (object name 'census.manager')
save.census.manager <- function(manager, file) {
    census.manager <- manager
    save(census.manager, file = file)
    invisible(file)
}

#' @title The lineage record's default name: the smaller file's name with .lineage.json
#'   in place of .rdata (any case, e.g. .RData). Other names are refused, so the record
#'   can never be given the smaller file's own name.
census.lineage.file <- function(smaller.file) {
    if (!grepl("\\.rdata$", smaller.file, ignore.case = TRUE))
        stop("The smaller census file must end in .rdata (any case): ", smaller.file, call. = FALSE)
    sub("\\.rdata$", ".lineage.json", smaller.file, ignore.case = TRUE)
}

# Where a path actually points: the real directory, the target of a symbolic link, and
# lower case, because the file systems we use (macOS, Windows) ignore case.
# (Hard links are not detected.)
census.path.identity <- function(path) {
    for (i in 1:10) {
        link <- Sys.readlink(path)
        if (is.na(link) || !nzchar(link)) break
        path <- if (startsWith(link, "/")) link else file.path(dirname(path), link)
    }
    directory <- normalizePath(dirname(path), mustWork = FALSE)
    tolower(file.path(directory, basename(path)))
}

#' @title Stop, before anything is written, unless the three files are distinct and named as expected
#' @description The full file must exist; the smaller file must end in .rdata and the
#'   lineage record in .json; no two of them may be the same file, whether named by a
#'   different relative path, a symbolic link or a different case; and neither output
#'   may itself be a symbolic link.
check.census.output.paths <- function(full.file, smaller.file, lineage.file) {
    if (!file.exists(full.file)) stop("The full census file does not exist: ", full.file, call. = FALSE)
    census.lineage.file(smaller.file)
    if (!grepl("\\.json$", lineage.file, ignore.case = TRUE))
        stop("The lineage record must end in .json: ", lineage.file, call. = FALSE)
    ids <- vapply(c(full = full.file, smaller = smaller.file, lineage = lineage.file),
                  census.path.identity, character(1))
    if (ids[["smaller"]] == ids[["full"]])
        stop("The smaller census manager would replace the full one: ", smaller.file, call. = FALSE)
    if (ids[["lineage"]] == ids[["full"]])
        stop("The lineage record would replace the full census manager: ", lineage.file, call. = FALSE)
    if (ids[["lineage"]] == ids[["smaller"]])
        stop("The lineage record would replace the smaller census manager: ", lineage.file, call. = FALSE)
    # Writing through a link would replace whatever it points to
    for (output in c(smaller.file, lineage.file)) {
        link <- Sys.readlink(output)
        if (!is.na(link) && nzchar(link))
            stop("An output is a symbolic link; name the file itself: ", output, call. = FALSE)
    }
    invisible(TRUE)
}

#' @title Make, check and save the smaller manager from a full manager and its file
#' @param full.manager The full manager in memory
#' @param full.file The file full.manager was just saved to or loaded from
#' @param smaller.file Where to save the smaller manager
#' @param lineage.file Where to record both digests and the code revision
#' @return The lineage record (also written to lineage.file)
save.smaller.census.manager <- function(full.manager, full.file, smaller.file,
                                        lineage.file = census.lineage.file(smaller.file)) {
    check.census.output.paths(full.file, smaller.file, lineage.file)
    full.sha256 <- census.file.sha256(full.file)
    smaller <- make.smaller.census.manager(full.manager, full.sha256 = full.sha256)
    report <- verify.smaller.census.manager(full.manager, smaller)
    save.census.manager(smaller, smaller.file)
    lineage <- list(
        format = "census-manager-lineage-1",
        full = list(file = basename(full.file), sha256 = full.sha256, bytes = file.size(full.file),
                    arrays = report$arrays.full, cells = report$cells.full),
        smaller = list(file = basename(smaller.file), sha256 = census.file.sha256(smaller.file),
                       bytes = file.size(smaller.file), arrays = report$arrays.smaller, cells = report$cells.smaller),
        arrays_removed = report$arrays.removed,
        arrays_trimmed = report$arrays.trimmed,
        source_records = list(total = report$source.records, used_full = report$source.records.used.full,
                              used_smaller = report$source.records.used.smaller),
        transformation = census.code.revision(),
        jheem2 = as.character(utils::packageVersion("jheem2")),
        r = paste(R.version$major, R.version$minor, sep = "."),
        created_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"))
    jsonlite::write_json(lineage, lineage.file, auto_unbox = TRUE, pretty = TRUE, digits = NA)
    cat(sprintf("Saved %s (%.1f MB, SHA-256 %s)\n  from %s (%.1f MB, SHA-256 %s)\n  lineage %s\n",
                smaller.file, lineage$smaller$bytes / 1024^2, lineage$smaller$sha256,
                full.file, lineage$full$bytes / 1024^2, full.sha256, lineage.file))
    invisible(lineage)
}
