# The smaller census manager made from a full one, on a tiny made-up census
# (synthetic_census.R): what is removed, what is kept exactly, the checks that
# catch a bad pair, the lineage record, and the build's merge step.
# Run from the repository root with Rscript (needs jheem2; run by the build's CHECKS).

suppressPackageStartupMessages(library(jheem2))
source("data_processing/census.manager/census.manager.products.R")
source("data_processing/census.manager/synthetic_census.R")

expect.error <- function(expr, pattern) {
    message <- tryCatch({ force(expr); NULL }, error = function(e) conditionMessage(e))
    if (is.null(message) || !grepl(pattern, message, fixed = TRUE))
        stop("Expected an error containing '", pattern, "', got: ", if (is.null(message)) "no error" else message)
    invisible(message)
}
quietly <- function(expr) { utils::capture.output(value <- force(expr)); value }

root <- tempfile("census-products-")
dir.create(root)
full <- make.synthetic.full.census()
full.file <- file.path(root, "full.census.manager.rdata")
save.census.manager(full, full.file)
full <- load.data.manager(file = full.file, name = "census.manager")

# 1. Zoe's rules on the made-up census
smaller <- quietly(make.smaller.census.manager(full, full.sha256 = census.file.sha256(full.file)))
report <- verify.smaller.census.manager(full, smaller)
arrays <- report$arrays
status.of <- function(source, ontology, stratification, outcome = "population")
    arrays$status[arrays$outcome == outcome & arrays$source == source & arrays$ontology == ontology &
                  arrays$stratification == stratification]
stopifnot(
    report$arrays.full == 22L, report$arrays.smaller == 8L, report$arrays.trimmed == 1L,
    length(report$problems) == 0L,
    # rule 1: partial stratifications go, total and fully stratified stay
    status.of("census.population", "census", "year__location__age") == "removed",
    status.of("census.population", "census", "year__location__age__race__ethnicity__sex") == "kept",
    status.of("census.population", "single.year.age.census", "year__location__age") == "removed",
    status.of("census.population", "single.year.age.census", "year__location__age__sex") == "removed",
    # kept on purpose: single-year age 2005-2017
    status.of("census.population", "single.year.age.census", "year__location__age__race__ethnicity__sex") == "kept",
    # kept on purpose: every year of total population
    status.of("census.population", "census", "year__location") == "kept",
    # rule 3: CDC Wonder population loses exactly 2018-2019
    status.of("cdc_wonder", "census.cdc.wonder.population", "year__location__age__race__ethnicity__sex") == "trimmed",
    identical(dimnames(census.table(smaller, "population", "cdc_wonder", "census.cdc.wonder.population",
                                    "year__location__age__race__ethnicity__sex"))$year, c("2016", "2017")),
    # births.denominator removed and un-registered; census.deaths removed; other deaths kept
    status.of("cdc_wonder", "census.cdc.wonder.births.deaths", "year__location__race__ethnicity", "births.denominator") == "removed",
    status.of("cdc_wonder", "census.cdc.wonder.births.deaths", "year__location__race__ethnicity", "births") == "kept",
    is.null(smaller$data$births.denominator),
    !("births.denominator" %in% names(smaller$outcome.info)),
    status.of("census.deaths", "census", "year__location", "deaths") == "removed",
    status.of("cdc_wonder", "census.cdc.wonder.births.deaths", "year__location__age__race__ethnicity__sex", "deaths") == "kept",
    # source records stay listed; two (census.deaths, births.denominator) are now used only by removed arrays
    report$source.records == length(full$metadata.records),
    length(report$source.records.no.longer.used) == 2L,
    # the copy says it was changed, and names the full file it came from
    isTRUE(get.data.manager.provenance(smaller)$modified),
    grepl(census.file.sha256(full.file), smaller$description, fixed = TRUE),
    # the full manager is untouched
    length(census.flatten(full$data)) == 22L, "births.denominator" %in% names(full$outcome.info)
)
stopifnot(identical(census.table(smaller, "population", "census.population", "census", "year__location"),
                    census.table(full, "population", "census.population", "census", "year__location")))

# 1b. SHIELD's request for total population by decade (2001-2010 and 2011-2020, as in
# get.general.mortality.rates) gets all 20 years from both managers. The original trim,
# which removed total population for 2000-2007, is the negative control: pull() then
# drops the whole first decade, and the checks say so.
decades <- census.decade.totals(smaller)
stopifnot(identical(dimnames(decades)$year, as.character(2001:2020)),
          identical(decades, census.decade.totals(full)),
          length(census.decade.problems(full, smaller)) == 0L)
original.trim <- copy.data.manager(smaller, name = "census.manager", description = "the original trim")
for (type in CENSUS.ARRAY.TYPES) {
    pe <- census.private(original.trim)
    pe[[type]]$population$estimate$census.population$census$year__location <-
        drop.years.from.array(pe[[type]]$population$estimate$census.population$census$year__location,
                              as.character(2000:2007))
}
stopifnot(length(census.alignment.problems(original.trim)) == 0L,
          identical(dimnames(census.decade.totals(original.trim))$year, as.character(2011:2020)))
trim.problems <- verify.smaller.census.manager(full, original.trim, stop.on.problem = FALSE)$problems
stopifnot(any(grepl("year__location: trimmed, expected kept", trim.problems, fixed = TRUE)),
          any(grepl("requested for 2001-2010 and 2011-2020 covers 2011-2020 (10 years), not 2001-2020 (20 years)",
                    trim.problems, fixed = TRUE)))
expect.error(verify.smaller.census.manager(full, original.trim), "does not match the full manager")

# 2. The checks catch a bad pair
tamper <- function(edit) {
    bad <- copy.data.manager(smaller, name = "census.manager", description = "tampered")
    edit(census.private(bad))
    verify.smaller.census.manager(full, bad, stop.on.problem = FALSE)$problems
}
key <- c("population", "estimate", "census.population", "census", "year__location__age__race__ethnicity__sex")
changed.value <- tamper(function(pe) pe$i.data[[key]][1] <- pe$i.data[[key]][1] + 1)
stopifnot(any(grepl("i.data differs from the full manager", changed.value, fixed = TRUE)))
# Zoe's first version trimmed values, url and details but not the source-record IDs
untrimmed.ids <- tamper(function(pe) pe$i.metadata <- census.private(full)$i.metadata)
# (the trimmed CDC Wonder table keeps 2018-2019 in its IDs)
stopifnot(any(grepl("i.metadata has", untrimmed.ids, fixed = TRUE)),
          any(grepl("i.metadata dimensions differ from the values", untrimmed.ids, fixed = TRUE)))
missing.array <- tamper(function(pe) for (type in CENSUS.ARRAY.TYPES) pe[[type]][[key]] <- NULL)
stopifnot(any(grepl("removed, expected kept", missing.array, fixed = TRUE)))
extra.array <- tamper(function(pe) for (type in CENSUS.ARRAY.TYPES)
    pe[[type]]$deaths$estimate$census.deaths <- census.private(full)[[type]]$deaths$estimate$census.deaths)
stopifnot(any(grepl("kept, expected removed", extra.array, fixed = TRUE)))
expect.error(verify.smaller.census.manager(full, copy.data.manager(full, name = "census.manager", description = "x")),
             "does not match the full manager")

# 3. A smaller manager is not accepted as the full one
expect.error(make.smaller.census.manager(smaller, verbose = FALSE), "is not the Full Census Manager")
stopifnot(is.full.census.manager(full), !is.full.census.manager(smaller))

# 4. births.denominator stays registered while another outcome uses it
with.rate <- make.synthetic.full.census(births.denominator.is.denominator = TRUE)
rate.smaller <- quietly(make.smaller.census.manager(with.rate))
stopifnot("births.denominator" %in% names(rate.smaller$outcome.info),
          is.null(rate.smaller$data$births.denominator),
          length(verify.smaller.census.manager(with.rate, rate.smaller)$problems) == 0L)

# 5. Files: the smaller file names the full file it came from, and reloads to the same manager
smaller.file <- file.path(root, "census.manager.rdata")
lineage <- quietly(save.smaller.census.manager(full, full.file, smaller.file))
written <- jsonlite::read_json(file.path(root, "census.manager.lineage.json"))
reloaded <- load.data.manager(file = smaller.file, name = "census.manager")
stopifnot(identical(written$full$sha256, census.file.sha256(full.file)),
          identical(written$smaller$sha256, census.file.sha256(smaller.file)),
          identical(written$full$file, "full.census.manager.rdata"),
          written$full$arrays == 22L, written$smaller$arrays == 8L,
          nchar(written$transformation$sha256) == 64L,
          identical(written$transformation$sha256, census.file.sha256(CENSUS.PRODUCTS.FILE)),
          grepl(written$full$sha256, reloaded$description, fixed = TRUE),
          length(verify.smaller.census.manager(full, reloaded)$problems) == 0L)
expect.error(save.smaller.census.manager(full, full.file, full.file), "would replace the full one")
expect.error(save.smaller.census.manager(full, file.path(root, "absent.rdata"), smaller.file), "does not exist")

# 5b. Output names: the lineage record never takes the place of the full or smaller file.
# Each refused case must change no file and create none.
names.dir <- file.path(root, "names")
dir.create(names.dir)
names.full <- file.path(names.dir, "full.census.manager.rdata")
stopifnot(file.copy(full.file, names.full))
names.smaller <- file.path(names.dir, "census.manager.rdata")
quietly(save.smaller.census.manager(full, names.full, names.smaller))
stopifnot(file.symlink(names.full, file.path(names.dir, "link-to-full.rdata")),
          file.symlink(names.full, file.path(names.dir, "link-to-full.json")),
          file.symlink(names.smaller, file.path(names.dir, "link-to-smaller.json")))
snapshot <- function() {
    files <- sort(list.files(names.dir, full.names = TRUE, all.files = TRUE, no.. = TRUE))
    stats::setNames(vapply(files, census.file.sha256, character(1)), basename(files))
}
before <- snapshot()
expect.untouched <- function(expr, pattern) {
    expect.error(expr, pattern)
    if (!identical(snapshot(), before)) stop("A refused output name changed or created a file")
}
in.names <- function(name) file.path(names.dir, name)
# Smaller-file names the default record cannot be derived from (master: the record overwrote the manager)
expect.untouched(save.smaller.census.manager(full, names.full, in.names("c")), "must end in .rdata")
expect.untouched(save.smaller.census.manager(full, names.full, in.names("d.rda")), "must end in .rdata")
expect.untouched(save.smaller.census.manager(full, names.full, in.names("e.rdata.json")), "must end in .rdata")
# Explicit lineage names that are the full or smaller file, directly or by another name
expect.untouched(save.smaller.census.manager(full, names.full, in.names("f.rdata"), lineage.file = names.full),
                 "must end in .json")
expect.untouched(save.smaller.census.manager(full, names.full, in.names("g.rdata"), lineage.file = in.names("g.rdata")),
                 "must end in .json")
expect.untouched(save.smaller.census.manager(full, names.full, names.smaller,
                                             lineage.file = in.names("link-to-smaller.json")),
                 "would replace the smaller census manager")
expect.untouched(save.smaller.census.manager(full, names.full, in.names("h.rdata"),
                                             lineage.file = in.names("link-to-full.json")),
                 "would replace the full census manager")
# (by another case too, where the disk ignores case: macOS and Windows, not GitHub's Linux)
if (file.exists(in.names("LINK-TO-SMALLER.JSON")))
    expect.untouched(save.smaller.census.manager(full, names.full, names.smaller,
                                                 lineage.file = file.path(names.dir, "..", "names", "LINK-TO-SMALLER.JSON")),
                     "would replace the smaller census manager")
# A link to some other file is refused too, or writing through it would replace that file
expect.untouched(save.smaller.census.manager(full, names.full, in.names("i.rdata"),
                                             lineage.file = in.names("link-to-smaller.json")),
                 "is a symbolic link")
expect.untouched(save.smaller.census.manager(full, in.names("link-to-full.rdata"), names.full),
                 "would replace the full one")
# Smaller-file names that are the full file by another name
expect.untouched(save.smaller.census.manager(full, names.full, in.names("FULL.Census.Manager.RData")),
                 "would replace the full one")
expect.untouched(save.smaller.census.manager(full, names.full, in.names("link-to-full.rdata")),
                 "would replace the full one")
expect.untouched(save.smaller.census.manager(full, names.full, file.path(names.dir, ".", "..", "names", "full.census.manager.rdata")),
                 "would replace the full one")
# Accepted: .RData and .RDATA get their own .lineage.json; nothing else changes
for (name in c("b.RData", "B2.RDATA")) {
    quietly(save.smaller.census.manager(full, names.full, in.names(name)))
    record <- in.names(sub("\\.rdata$", ".lineage.json", name, ignore.case = TRUE))
    written <- jsonlite::read_json(record)
    stopifnot(file.exists(record), identical(written$smaller$sha256, census.file.sha256(in.names(name))),
              identical(written$smaller$file, name),
              length(verify.smaller.census.manager(full, load.data.manager(file = in.names(name)))$problems) == 0L,
              identical(snapshot()[names(before)], before))
}
stopifnot(identical(census.lineage.file("x/Census.Manager.RData"), "x/Census.Manager.lineage.json"))

# 6. The build's merge step (ci/merge.sh), on made-up sections: the merge, then the smaller
#    file made from it in a process of its own, with the record linking the two
sections <- file.path(root, "sections")
workspace <- file.path(root, "workspace")
dir.create(sections)
dir.create(file.path(workspace, "_ci_outputs"), recursive = TRUE)
stopifnot(file.symlink(normalizePath("data_processing"), file.path(workspace, "data_processing")))
save.census.manager(full, file.path(sections, "census.manager_section1.rdata"))
for (i in 2:3) {
    empty <- create.data.manager(paste0("census.manager_section", i), description = "empty section")
    save(empty, file = file.path(sections, paste0("census.manager_section", i, ".rdata")))
}
run.merge <- function() {
    old <- setwd(workspace)
    on.exit(setwd(old))
    out <- suppressWarnings(system2("bash", "data_processing/census.manager/ci/merge.sh", stdout = TRUE, stderr = TRUE,
                                    env = c(paste0("SECTION_DIR=", sections), "WRITE_SHARED_OUTPUT=false",
                                            paste0("CACHED_DIR=", file.path(workspace, "_ci_outputs")))))
    if (is.null(attr(out, "status"))) 0L else attr(out, "status")
}
stopifnot(run.merge() == 0L)
pair.dir <- file.path(workspace, "_ci_outputs")
stopifnot(identical(sort(list.files(pair.dir)),
                    c("census.manager.lineage.json", "census.manager.rdata", "full.census.manager.rdata", "session_info.txt")))
pair.lineage <- jsonlite::read_json(file.path(pair.dir, "census.manager.lineage.json"))
pair.full <- load.data.manager(file = file.path(pair.dir, "full.census.manager.rdata"))
pair.smaller <- load.data.manager(file = file.path(pair.dir, "census.manager.rdata"))
stopifnot(identical(pair.lineage$full$sha256, census.file.sha256(file.path(pair.dir, "full.census.manager.rdata"))),
          identical(pair.lineage$smaller$sha256, census.file.sha256(file.path(pair.dir, "census.manager.rdata"))),
          is.full.census.manager(pair.full), !is.full.census.manager(pair.smaller),
          length(verify.smaller.census.manager(pair.full, pair.smaller)$problems) == 0L,
          length(verify.smaller.census.manager(full, pair.smaller)$problems) == 0L)
# Sections that merge to something other than a full census: no smaller file, and the step fails
save.census.manager(smaller, file.path(sections, "census.manager_section1.rdata"))
unlink(list.files(pair.dir, full.names = TRUE))
stopifnot(run.merge() != 0L, !file.exists(file.path(pair.dir, "census.manager.rdata")))

unlink(root, recursive = TRUE)
message("Full and smaller census manager checks passed")
