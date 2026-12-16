# check_census_input.R on tiny made-up census managers (arbitrary sequences, not data): the
# full layout passes; the smaller census (no 2020-2025 single-year age tables), a census
# missing years the merge reads, and a smaller census whose only single-year age table would
# be returned for year__location__age by a partial-name lookup are refused.
# Dimension names: in the private i.data array of one required table only, a dimension renamed
# (census deaths' year to year_old, which dimnames(x)$year still matches, or location to area,
# which was not checked: both passed the checker as at 7d4050cb, while the merge reads year and
# location by name), an extra, repeated or missing dimension, and a single-year table's year
# renamed are refused; the same dimensions in another order pass.
# Needs jheem2. Run from the repository root with Rscript.
suppressPackageStartupMessages(library(jheem2))
checker <- "data_processing/hiv.surveillance.manager/ci/check_census_input.R"
stopifnot(file.exists(checker))
years <- function(spec) as.character(unlist(lapply(strsplit(strsplit(spec, ",")[[1]], ":"), function(r) {
    r <- as.integer(r); if (length(r) == 1) r else seq(r[[1]], r[[2]]) })))
ONTOLOGIES <- list(census = list(age = c("0-4 years", "5-9 years"), race = c("white", "black"),
                                 ethnicity = c("hispanic", "not hispanic"), sex = c("male", "female")),
                   single.year.age.census = list(age = c("< 1 year", "1 year"), race = c("white", "black"),
                                                 ethnicity = c("hispanic", "not hispanic"), sex = c("male", "female")))
FULL <- utils::read.table(header = TRUE, colClasses = "character", text = "
outcome    source            ontology               stratification                            years
population census.population single.year.age.census year__location__age                       2020:2025
population census.population single.year.age.census year__location__age__sex                  2020:2025
population census.population single.year.age.census year__location__age__race__ethnicity__sex 2005:2017
population census.population census                 year__location__age                       2000:2025
deaths     census.deaths     census                 year__location                            2001:2009,2011:2019,2021:2025
")
make.census <- function(tables) {
    m <- create.data.manager("census.manager", description = "Made-up census for tests")
    for (outcome in c("population", "deaths"))
        m$register.outcome(outcome, metadata = create.outcome.metadata(scale = "non.negative.number", display.name = outcome,
                                                                      axis.name = outcome, units = "people", description = outcome))
    m$register.parent.source("census", full.name = "Census", short.name = "census")
    m$register.parent.source("NCHS", full.name = "NCHS", short.name = "NCHS")
    m$register.source("census.population", parent.source = "census", full.name = "Census Population", short.name = "census.population")
    m$register.source("census.deaths", parent.source = "NCHS", full.name = "Census Deaths", short.name = "census.deaths")
    for (o in names(ONTOLOGIES))
        m$register.ontology(o, ont = do.call(jheem2::ontology, c(list(year = NULL, location = NULL), ONTOLOGIES[[o]])))
    for (i in seq_len(nrow(tables))) {
        t <- tables[i, ]
        dims <- strsplit(t$stratification, "__", fixed = TRUE)[[1]]
        dn <- lapply(stats::setNames(dims, dims), function(d) switch(d, year = years(t$years), location = c("24005", "24510"),
                                                                       ONTOLOGIES[[t$ontology]][[d]]))
        m$put(data = array(seq_len(prod(lengths(dn))), dim = lengths(dn), dimnames = dn), outcome = t$outcome,
              source = t$source, ontology.name = t$ontology, dimension.values = list(),
              url = "https://example.org/census", details = "Made-up")
    }
    m
}
# Change one table's array in the manager's private i.data only, as a malformed file would hold it.
DEATHS <- c("deaths", "estimate", "census.deaths", "census", "year__location")
SINGLE.YEAR <- c("population", "estimate", "census.population", "single.year.age.census", "year__location__age")
alter.table <- function(key, f) function(private) private$i.data[[key]] <- f(private$i.data[[key]])
rename.dim <- function(i, to) function(a) { names(dimnames(a))[i] <- to; a }
add.dim <- function(name, value) function(a) array(a, dim = c(dim(a), 1L), dimnames = c(dimnames(a), stats::setNames(list(value), name)))
keep.first.dim <- function(a) array(a[, 1], dim = dim(a)[1], dimnames = dimnames(a)[1])
dir <- tempfile("check-census-"); dir.create(dir)
run <- function(name, tables, alter = NULL) {
    file <- file.path(dir, name)
    census.manager <- make.census(tables)
    if (!is.null(alter)) alter(census.manager$.__enclos_env__$private)
    save(census.manager, file = file)
    out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c(checker, shQuote(file)), stdout = TRUE, stderr = TRUE))
    list(ok = is.null(attr(out, "status")), out = paste(out, collapse = "\n"))
}
cases <- list(
    list("the full layout", "full.census.manager.rdata", FULL, TRUE,
         "the Full Census Manager, with the 3 required tables, each with exactly its dimensions and years"),
    list("the smaller census (no 2020-2025 single-year ages)", "census.manager.rdata",
         FULL[FULL$ontology != "single.year.age.census" | FULL$years == "2005:2017", ], FALSE, "is not the Full Census Manager"),
    list("the smaller census under the full file name", "full.census.manager.rdata",
         FULL[FULL$ontology != "single.year.age.census" | FULL$years == "2005:2017", ], FALSE, "is not the Full Census Manager"),
    list("single-year ages without 2025", "full.census.manager.rdata",
         transform(FULL, years = ifelse(FULL$years == "2020:2025", "2020:2024", FULL$years)), FALSE, "is missing years 2025"),
    list("census deaths without 2001", "full.census.manager.rdata",
         transform(FULL, years = ifelse(FULL$outcome == "deaths", "2002:2009,2011:2019,2021:2025", FULL$years)), FALSE,
         "does not have the tables the HIV merge reads"),
    list("census deaths' year renamed year_old", "full.census.manager.rdata", FULL, FALSE,
         "census.deaths/census/year__location has dimensions (year_old, location), not exactly (year, location)",
         alter.table(DEATHS, rename.dim(1, "year_old"))),
    list("census deaths' location renamed area", "full.census.manager.rdata", FULL, FALSE,
         "census.deaths/census/year__location has dimensions (year, area), not exactly (year, location)",
         alter.table(DEATHS, rename.dim(2, "area"))),
    list("census deaths with an extra dimension (sex)", "full.census.manager.rdata", FULL, FALSE,
         "has dimensions (year, location, sex), not exactly (year, location)", alter.table(DEATHS, add.dim("sex", "male"))),
    list("census deaths with year twice", "full.census.manager.rdata", FULL, FALSE,
         "has dimensions (year, year), not exactly (year, location)", alter.table(DEATHS, rename.dim(2, "year"))),
    list("census deaths without its location dimension", "full.census.manager.rdata", FULL, FALSE,
         "has dimensions (year), not exactly (year, location)", alter.table(DEATHS, keep.first.dim)),
    list("single-year ages' year renamed year_old", "full.census.manager.rdata", FULL, FALSE,
         "single.year.age.census/year__location__age has dimensions (year_old, location, age), not exactly (year, location, age)",
         alter.table(SINGLE.YEAR, rename.dim(1, "year_old"))),
    list("census deaths with its dimensions in another order", "full.census.manager.rdata", FULL, TRUE,
         "each with exactly its dimensions and years", alter.table(DEATHS, function(a) aperm(a, c(2L, 1L)))))
failures <- 0
for (k in cases) {
    r <- run(k[[2]], k[[3]], if (length(k) >= 6) k[[6]])
    good <- identical(r$ok, k[[4]]) && grepl(k[[5]], r$out, fixed = TRUE)
    cat(sprintf("%s %-56s %s\n", if (good) "ok  " else "FAIL", k[[1]], if (r$ok) "passes" else "refused"))
    if (!good) { failures <- failures + 1; cat(r$out, "\n") }
}
unlink(dir, recursive = TRUE)
if (failures) stop(failures, " census input check case(s) failed")
cat(sprintf("Census input check tests passed (%d cases)\n", length(cases)))
