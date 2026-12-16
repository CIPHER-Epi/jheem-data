# A tiny made-up census manager with the same layout as the real full census, for
# the tests next to this file. The values are arbitrary sequences, not data.
# Needs jheem2 and census.manager.products.R.

SYNTHETIC.LOCATIONS <- c("24005", "24510", "US")
SYNTHETIC.ONTOLOGY.VALUES <- list(
    census = list(age = c("0-4 years", "5-9 years"), race = c("white", "black"),
                  ethnicity = c("hispanic", "not hispanic"), sex = c("male", "female")),
    single.year.age.census = list(age = c("< 1 year", "1 year"), race = c("white", "black"),
                                  ethnicity = c("hispanic", "not hispanic"), sex = c("male", "female")))
SYNTHETIC.ONTOLOGY.VALUES$census.cdc.wonder.population <- SYNTHETIC.ONTOLOGY.VALUES$census
SYNTHETIC.ONTOLOGY.VALUES$census.cdc.wonder.births.deaths <- SYNTHETIC.ONTOLOGY.VALUES$census
SYNTHETIC.ONTOLOGY.VALUES$cdc.fertility <- SYNTHETIC.ONTOLOGY.VALUES$census[c("age", "race", "ethnicity")]

SYPHILIS.SECTION3.CENSUS.TABLES <- local({
    source("data_processing/census.manager/full_census_reads.R", local = TRUE)
    SYPHILIS.SECTION3.CENSUS.TABLES
})

# The section 3 tables, plus the tables the smaller manager removes or keeps. (The real CDC
# Wonder population table has only 2018-2019; 2016-2017 here give one table the rules trim.)
SYNTHETIC.CENSUS.TABLES <- rbind(SYPHILIS.SECTION3.CENSUS.TABLES, read.census.tables("
outcome            source            ontology                        stratification                            years
population         census.population single.year.age.census          year__location__age__race__ethnicity__sex 2005:2017
population         cdc_wonder        census.cdc.wonder.population    year__location__age__race__ethnicity__sex 2016:2019
births             cdc_wonder        census.cdc.wonder.births.deaths year__location__race__ethnicity           2007:2009
births.denominator cdc_wonder        census.cdc.wonder.births.deaths year__location__race__ethnicity           2007:2009
"))

#' @param tables Which tables to put (default: all of SYNTHETIC.CENSUS.TABLES)
#' @param births.denominator.is.denominator Register an outcome whose denominator is births.denominator
make.synthetic.full.census <- function(tables = SYNTHETIC.CENSUS.TABLES,
                                       births.denominator.is.denominator = FALSE) {
    m <- create.data.manager("census.manager", description = "Synthetic census for tests")
    register <- function(outcome, scale = "non.negative.number", denominator = NULL)
        m$register.outcome(outcome, denominator.outcome = denominator,
                           metadata = create.outcome.metadata(scale = scale, display.name = outcome,
                                                              axis.name = outcome, units = "people",
                                                              description = outcome))
    for (outcome in c("population", "deaths", "births", "births.denominator", "female.population")) register(outcome)
    register("fertility.rate", "rate", "female.population")
    if (births.denominator.is.denominator) register("birth.rate", "rate", "births.denominator")
    m$register.parent.source("census", full.name = "Census", short.name = "census")
    m$register.parent.source("NCHS", full.name = "NCHS", short.name = "NCHS")
    m$register.source("census.population", parent.source = "census", full.name = "Census Population", short.name = "census.population")
    m$register.source("census.deaths", parent.source = "NCHS", full.name = "Census Deaths", short.name = "census.deaths")
    m$register.source("cdc_wonder", parent.source = "NCHS", full.name = "CDC Wonder", short.name = "cdc_wonder")
    m$register.source("cdc.wonder.natality", parent.source = "NCHS", full.name = "CDC Wonder Natality", short.name = "cdc.wonder.natality")
    for (ont.name in names(SYNTHETIC.ONTOLOGY.VALUES))
        m$register.ontology(ont.name, ont = do.call(jheem2::ontology, c(list(year = NULL, location = NULL),
                                                                SYNTHETIC.ONTOLOGY.VALUES[[ont.name]])))
    offset <- 0
    for (i in seq_len(nrow(tables))) {
        t <- tables[i, ]
        dims <- strsplit(t$stratification, "__", fixed = TRUE)[[1]]
        dim.names <- lapply(stats::setNames(dims, dims), function(d) switch(d,
            year = parse.census.years(t$years), location = SYNTHETIC.LOCATIONS,
            SYNTHETIC.ONTOLOGY.VALUES[[t$ontology]][[d]]))
        n <- prod(lengths(dim.names))
        m$put(data = array(offset + seq_len(n), dim = lengths(dim.names), dimnames = dim.names),
              outcome = t$outcome, source = t$source, ontology.name = t$ontology,
              dimension.values = list(),
              url = paste0("https://example.org/", t$source, "/", t$ontology),
              details = paste("Synthetic", t$outcome))
        offset <- offset + n
    }
    m
}
