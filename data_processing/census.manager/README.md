# Census manager build

The census manager is built from three sections, each saved by its processing script
in `census.processing.for.merging/`:

| Section | Script | Contents |
|---|---|---|
| `census.manager_section1.rdata` | `section.1.processing.R` | Population, 1970–2020, including single-year ages (Census, CDC Wonder) |
| `census.manager_section2.rdata` | `section.2.processing.R` | County population (total, stratified, single-year ages) and postcensal deaths, with national aggregates |
| `census.manager_section3.rdata` | `section.3.processing.R` | Births, deaths, fertility, metro and state deaths |

`census.processing.for.merging/census.manager.merge.R` merges them. Operator steps
(upload sections, build, promote) are in [`scripts/README.md`](../../scripts/README.md#census-manager).

## The merge

Its default paths keep the interactive workflow: load the sections from
`Q:/data_managers/data.manager.merge/`, then write `../../cached/census.manager.rdata`,
the shared `Q:/data_managers/census.manager.rdata`, and a dated copy in
`Q:/data_managers/Archive/`. Those copies are for local checks only: since 2026-11-04
census loads and builds take the promoted census (`census-manager-latest`), so a
census reaches its users only by being built and promoted in CI.

A CI build sets `WRITE_SHARED_OUTPUT=false` with explicit paths, so it reads the given
sections and writes only the candidate:

| Variable | Purpose |
|---|---|
| `SECTION_DIR` | Directory containing `census.manager_section1.rdata` through `_section3.rdata` (required). |
| `CACHED_DIR` | Output directory for the merged `census.manager.rdata` (required). `ci/merge.sh` renames it `full.census.manager.rdata` and makes the smaller `census.manager.rdata` from it ([below](#the-two-files)). |
| `Q_ROOT`, `SHARED_MANAGER_DIR`, `ARCHIVE_DIR` | Shared-drive locations for interactive runs. |

`Rscript data_processing/census.manager/test_merge_paths.R` checks the path and
shared-write contract without loading real manager files.

## The two files

`make_census_pair.R` makes the smaller Census Manager from the Full Census Manager the merge
has just written, with the rules at the top of `census.manager.products.R`. It stops unless
every table it keeps matches the full one, cell for cell, with the same sources, and every
table it drops is one the rules name. `census.manager.lineage.json` records both files'
SHA-256. `test_census_products.R` tests this on a made-up census.

## What a build checks

- **Structure and values against the promoted census** (`validate_candidate.R` and the
  value-delta and reproduction tools in `../validation/`, shared with the HIV build): removed or added outcomes, sources, ontologies, and dimension values, and
  which arrays' values changed.
- **SHIELD gives the same results with either file** (after the build, in the private analysis
  repository; `.github/workflows/census-shield-check.yml`): in Baltimore and Washington, SHIELD
  runs once with the census it uses now (the control), then with the full file, then with the
  smaller one. The check passes if every census request and every outcome is the same with the
  full and smaller files. If the control doesn't finish, the answer is inconclusive. The answer
  is kept on the `census-manager-v*` release as `shield_check.json`, with both files' SHA-256.
- **Data quality** (`quality_report.R`, informational): missing values and dimension
  sanity, with accepted issues listed in `known_issues.json`.

`summarize_candidate.R` turns these into the release notes and `build_status.json`. A
build **needs review** when it removes structure the promoted census has; promotion then
requires confirming the removals are intended. Promotion always requires the SHIELD check's
pass for the two files being promoted, or a written reason when there is no answer.

## Scope

The build tests section-to-final assembly, not rebuilding sections from raw files; an
edit to a section script is tested once that section is rebuilt and uploaded. The SHIELD
check compares one simulation per file and city: it shows the smaller file loses nothing
SHIELD uses there, not that results are scientifically right. Other applications that use
census are not checked here.

The first sections (`census-sections-v2026.10.23`) were assembled from the files the
census scripts had saved before the October 21 rename, plus the committed national-deaths
step; merged, they reproduce the census published on October 21 exactly.
