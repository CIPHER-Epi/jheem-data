# CI Pipeline — Quick Reference

Scripts and workflows for building, validating, and publishing data managers.

> **In this repository (CIPHER-Epi/jheem-data).** This code was imported from
> `tfojo1/jheem_analyses`; see [`import/README.md`](../import/README.md). **All three managers are
> built and promoted here:** the census and HIV since 2026-12-22, syphilis since 2026-12-23.
> `.github/publication-hold` can hold any of them again. Checkouts of `jheem_analyses` that haven't
> pulled since then, and its `shield-v2` branch until `master` is merged into it, still load the
> last managers published in `tfojo1/jheem_analyses`, with no warning.

## How It Works

1. **Sections** are built (locally or via CI) and uploaded to a GitHub Release
2. The **merge workflow** downloads sections + dependencies, merges them, runs validation, and publishes a versioned release
3. After reviewing the quality report, a **promotion workflow** marks a build as `latest`

Each manager has its own upload script and workflows. Both upload scripts read the
same NAS folder (`data_managers/data.manager.merge/`) but take only their own files:

| | Syphilis manager | HIV surveillance manager | Census manager |
|---|---|---|---|
| Section files | `syphilis.manager_section1–4.rdata` | `surveillance.manager_section1–5.rdata` | `census.manager_section1–3.rdata` |
| Upload | `scripts/upload_sections.R` | `scripts/upload_hiv_sections.R` | `scripts/upload_census_sections.R` |
| Build workflow | Build Syphilis Manager | Build HIV Surveillance Manager | Build Census Manager |
| Promote workflow | Promote Syphilis Manager | Promote HIV Surveillance Manager | Promote Census Manager |
| Steps | [Syphilis manager](#syphilis-manager) | [HIV surveillance manager](#hiv-surveillance-manager) | [Census manager](#census-manager) |

Build Census Manager and Build HIV Surveillance Manager run the shared **Manager Build**
(`.github/workflows/manager-build.yml`).
What differs by manager is in `data_processing/<manager>/ci/`: `config.sh` (names, section
files, packages), `inputs.sh` (inputs beyond the sections and the baseline), `merge.sh`, and
`consumers.sh`. Each release it publishes records its exact inputs in `input_identity.txt`
and, for scripts, `release.json`.

## Syphilis Manager

### Uploading Syphilis Sections After a Local Rebuild

After rebuilding one or more sections locally and saving to the Q: drive:

```bash
# From the repo root. Point to wherever the NAS is mounted.
Rscript scripts/upload_sections.R Q:                       # Windows
Rscript scripts/upload_sections.R /mnt/jheem_nas_share     # Linux (shield1)
Rscript scripts/upload_sections.R /Volumes/jheem$          # macOS
```

This uploads the 4 syphilis section files from `{nas}/data_managers/data.manager.merge/`
as a dated, immutable release (`syphilis-sections-vYYYY.MM.DD`) with a `SHA256SUMS.txt`
manifest, and points `syphilis-sections-latest` at it. The merge workflow will pick them up
and record which dated release it used. Add `--dry-run` to check the files first.

**Requires:** `gh` CLI installed and authenticated (`gh auth login`); the `digest` and `jsonlite` R packages.

### Triggering a Syphilis Build

Go to **Actions > Build Syphilis Manager > Run workflow** on GitHub, or:

```bash
gh workflow run "Build Syphilis Manager" --repo CIPHER-Epi/jheem-data
```

Leave the inputs as they are: they take the latest sections, raw data and dependencies uploaded
here, and the release notes record which dated releases those were.

Additive structure changes (new outcomes, years, or stratifications) regenerate the spec
automatically. If the validation reports a regression (something removed or changed) and
the change is intentional, re-run with `force_update_spec=true`. Either way, the updated
spec is committed and the release notes include a summary of what changed. Only builds
run from `main` publish a release or change the spec; a build from another branch is a
check.

While `.github/publication-hold` holds `syphilis-builds`, the build still merges and
validates, but publishes no release, artifact or package cache and leaves the spec alone. Its log and run summary show counts and results only; the validation
report stays on the runner. A failed build's summary names the log and the kind of error.

#### Rebuilding an existing release

To check that this repository reproduces a published syphilis manager, name that build's
exact inputs and the release to reproduce. The reference for this repository's syphilis
build is the December 9 release (built at `14965bf1`, whose merge code this repository has):

```bash
gh workflow run "Build Syphilis Manager" \
  --repo CIPHER-Epi/jheem-data \
  -f sections_release_tag=syphilis-sections-v2026.12.09 \
  -f raw_data_release_tag=data-raw-v2026.11.05 \
  -f deps_release_tag=data-managers-v2026.12.03 \
  -f jheem2_ref=ed710747637538213a386817939a0c371b8f1756 \
  -f r_version=4.6.2 \
  -f cran_snapshot_date=2026-12-03 \
  -f reference_release_tag=syphilis-manager-v2026.12.09
```

The December 9 build restored a package library saved on December 3 (with jheem2 built from
`ed710747`), so its CRAN packages are those Posit served on December 3; the six it
reinstalled on December 9 had the same versions. The December 4 release
(`syphilis-manager-v2026.12.04`) is listed too, for history: it was built before Zoe's
`7ea9c9b7` changed the metadata of three merge-time `put` calls, so this repository's code is
expected to reproduce its data but not its `url`/`details` metadata.

Those dated releases are in `tfojo1/jheem_analyses`; they are read from there only because
[`.github/historical-inputs.tsv`](../.github/historical-inputs.tsv) lists them with the
SHA-256 each file must have. A rebuild installs its R packages into an empty library and
must reproduce the reference completely (`reference_check.json`: same data, all metadata,
every array). Its validation against the active spec, and how its review findings compare
with the reference's own validation report (the counts, and each structural failure,
warning and notice matched by its digest, without the text), are recorded but don't decide
it: a difference is reported, never accepted. It never changes the spec and never
publishes, even once publishing is cleared.

### Reading the Build Results

Each successful build creates a release like `syphilis-manager-v2026.03.11`.

**The build checks the syphilis manager against its spec, not against the promoted manager.** The
spec lists the outcomes, sources, years and strata it should have. So the notes tell you if
something is missing or new, but not if numbers changed. (The HIV and census builds do list
changed values.)

The release notes contain:

- **Build Info** — which inputs were used: the release each input was taken from and the
  exact version it resolved to (the dated raw-data and dependency releases, the section
  files' digest, the jheem2 and locations commits, the R version). Every input file's
  SHA-256 is in the `input_identity.txt` asset.
- **Spec Changes** (if spec was updated) — what structural changes occurred vs the previous spec
- **Validation Report** — structural check results + data quality summary

#### Structural Validation (pass/fail)

Checks that the built manager matches the expected spec. Failures mean
something is missing or changed unexpectedly. Warnings are informational
(e.g., new years of data added).

#### Data Quality Report (informational)

- **NA Analysis** — percentage of empty cells per stratification
- **Component Consistency** — totals >= sum of components
- **Marginal Consistency** — demographic breakdowns sum to aggregates

### Promoting a Syphilis Build

After reviewing the quality report, promote the build you reviewed, by its tag:

```bash
gh workflow run "Promote Syphilis Manager" \
  --repo CIPHER-Epi/jheem-data \
  -f release_tag=syphilis-manager-vYYYY.MM.DD
```

This copies the manager to `syphilis-manager-latest`, which provides a
stable download URL for the team. If you leave out `release_tag`, it promotes the newest
build, which may not be the one you read; the run's title and summary name the release.

## HIV Surveillance Manager

The HIV surveillance manager uses the same steps, with its own script and
workflows. The merge step (aggregation, outliers, Oakland additions) runs in CI,
so there's no need to run `hiv.surveillance.manager.merge.R` locally.

1. **Rebuild sections locally** as usual (they save to `Q:/data_managers/data.manager.merge/`).
2. **Upload them:**

   ```bash
   Rscript scripts/upload_hiv_sections.R Q:                       # Windows
   Rscript scripts/upload_hiv_sections.R /mnt/jheem_nas_share     # Linux (shield1)
   Rscript scripts/upload_hiv_sections.R /Volumes/jheem$          # macOS
   ```

   This uploads all 5 section files as a dated release (e.g. `hiv-sections-v2026.09.25`)
   and points `hiv-sections-latest` at it. Add `--dry-run` to check the files first.

3. **Build:** go to **Actions > Build HIV Surveillance Manager > Run workflow**, or:

   ```bash
   gh workflow run "Build HIV Surveillance Manager" --repo CIPHER-Epi/jheem-data
   ```

   The inputs work like the syphilis build: sections (default `hiv-sections-latest`),
   raw data (`data-raw-latest`), the census (blank: the release declared in
   `data_processing/census.manager/FULL_CENSUS_RELEASE`; or `full-census-manager-latest` or a
   dated full census, never `census-manager-latest`, the smaller one), the manager to compare against
   (`hiv-surveillance-manager-latest`), the syphilis manager for the consumer check
   (`syphilis-manager-latest`), and the jheem2 ref (`dev`). Change any of them to build
   from a specific release or branch. Whatever you choose, the release notes record the
   exact version and SHA-256 of every input.

   To rebuild an existing release, give each of its recorded inputs by its dated tag and
   the release as `reference_release_tag`: the build must then reproduce it exactly, and
   publishes nothing: no release, no evidence artifact and no package cache, even once
   publishing is cleared. Dated tags from `tfojo1/jheem_analyses` are read from there only
   if `.github/historical-inputs.tsv` lists them (the December 2 build's inputs are listed).

   The merge and the checks can print data values, so their output stays in files on the
   runner, which is discarded after the run. The run log shows only each step's status and
   counts. While builds are held, and for every rebuild of a release, the run summary is a
   compact table of counts, results and digests, and a failure summary names the failing
   log and a kind of error (a missing package, file, function or object; memory; an
   argument; another error) without quoting the log. The review detail (`CANDIDATE.md`)
   stays with the candidate. A routine build once publishing is cleared shows the full
   review summary and the detailed failure summary, and uploads its evidence, as before.

   A successful build publishes a release like `hiv-surveillance-manager-v2026.09.25`.
   Its notes compare the new manager with the current `latest`:

   - **Structural changes**: every removed and added outcome, source, ontology,
     stratification, or dimension value, listed by path.
   - **Value changes**: a table of each array whose values changed, with the number
     of changed cells and which locations, years, and strata changed.
   - **Data quality report**: the same missing-value and dimension checks as the
     syphilis build. Accepted issues can be listed in
     `data_processing/hiv.surveillance.manager/known_issues.json` to hide them.
   - Whether common queries (Ryan White, EHE, the syphilis adult-population import)
     still work.

   Expected changes, such as a fix you just made, show up in these lists. If the build *removes* something the current
   manager has (an outcome, source, or stratification), the release is marked
   **Needs review** and listed as a pre-release. The build fails only if the merge
   itself errors or a common query stops working. Runs from branches other than
   `main` check everything but don't publish.

4. **Promote:** after reviewing the notes, promote the build you reviewed, by its tag:

   ```bash
   gh workflow run "Promote HIV Surveillance Manager" \
     --repo CIPHER-Epi/jheem-data \
     -f release_tag=hiv-surveillance-manager-vYYYY.MM.DD
   ```

   This copies the build to `hiv-surveillance-manager-latest`. The next time anyone
   sources `source_code.R`, their `SURVEILLANCE.MANAGER` updates automatically,
   the same way the syphilis manager does. For a **Needs review** build, tick the
   review box (or add `-f reviewed_removals=true`) once you've confirmed the
   removals are intended; that needs the tag of the build you reviewed. Without the
   box, leaving out `release_tag` promotes the newest build; the run's title and
   summary name the release it promoted.

5. **Refresh the shared copy,** after every promotion, including one that goes back to an
   earlier release. Syphilis section builds and the syphilis merge read
   the HIV manager from `Q:/data_managers/`, and CI doesn't write there:

   ```bash
   gh release download hiv-surveillance-manager-latest --repo CIPHER-Epi/jheem-data \
     --pattern surveillance.manager.rdata --dir Q:/data_managers --clobber
   ```

   If syphilis CI builds should use this version too, re-run `upload_manager_deps.R`.
   `data_processing/QA/sync cached data manager.R` is no longer needed for HIV.

To load a specific earlier version (for example, to roll back one analysis):

```r
SURVEILLANCE.MANAGER <- load.data.manager.from.cache(
  "surveillance.manager.rdata", set.as.default = TRUE,
  release.tag = "hiv-surveillance-manager-v2026.09.25")
```

More detail on the HIV checks: `data_processing/hiv.surveillance.manager/README.md`.

## Census Manager

The census manager uses the same steps, with its own script and workflows. The
merge runs in CI, so there's no need to run `census.manager.merge.R` locally.

1. **Rebuild sections locally** with
   `data_processing/census.manager/census.processing.for.merging/section.1.processing.R`
   through `section.3.processing.R`. They save to
   `Q:/data_managers/data.manager.merge/census.manager_section1.rdata` through `_section3.rdata`.
2. **Upload them:**

   ```bash
   Rscript scripts/upload_census_sections.R Q:                       # Windows
   Rscript scripts/upload_census_sections.R /mnt/jheem_nas_share     # Linux (shield1)
   Rscript scripts/upload_census_sections.R /Volumes/jheem$          # macOS
   ```

   This uploads the three section files as a dated release (e.g. `census-sections-v2026.10.23`)
   and points `census-sections-latest` at it. Add `--dry-run` to check the files first.

3. **Build:** go to **Actions > Build Census Manager > Run workflow**, or:

   ```bash
   gh workflow run "Build Census Manager" --repo CIPHER-Epi/jheem-data
   ```

   The inputs are the sections (default `census-sections-latest`), the full census to compare
   against (default `full-census-manager-latest`, the promoted one), and the jheem2 ref (`dev`).
   A successful build makes both census files and publishes two pre-releases with the same date:

   | Release | File | For |
   |---|---|---|
   | `full-census-manager-v2027.01.05` | `full.census.manager.rdata` | Preparing the HIV and syphilis data, and anyone who needs a table the smaller file leaves out |
   | `census-manager-v2027.01.05` | `census.manager.rdata` | The models |

   The smaller file is made from the full one in the same build. What it leaves out is listed at
   the top of `data_processing/census.manager/census.manager.products.R`. The full release's
   notes show:

   - **Structural changes** compared with the promoted census: every removed or added
     outcome, source, ontology, stratification, or dimension value. If the build removes
     something, the release is marked **Needs review**.
   - **Value changes**: each array whose values changed, with the number of changed cells.
   - **Data quality report**: the same missing-value and dimension checks as the other
     builds. Accepted issues can be listed in `data_processing/census.manager/known_issues.json`.

   Runs from branches other than `main` check everything but don't publish.

4. **Wait for the SHIELD check.** The build starts it by itself. It runs SHIELD with both files
   in the private analysis repository (about 15 minutes) and writes the answer on the
   `census-manager-v*` release:

   - **pass**: SHIELD read the same census data and gave the same results with either file.
   - **fail**: it didn't. Don't promote this build.
   - **inconclusive**: no answer, for example because SHIELD didn't run with the current census
     either. Start the check again:

     ```bash
     gh workflow run "Census SHIELD Check" --repo CIPHER-Epi/jheem-data \
       -f release_tag=census-manager-v2027.01.05
     ```

5. **Promote:** after reading both releases' notes,

   ```bash
   gh workflow run "Promote Census Manager" --repo CIPHER-Epi/jheem-data \
     -f release_tag=census-manager-v2027.01.05
   ```

   This copies both files to `full-census-manager-latest` and `census-manager-latest`. Leave out
   `release_tag` to promote the newest build (not with the review box or a reason: those need the
   tag of the build you read). Promote refuses, and changes nothing, unless the
   SHIELD check passed for exactly these two files.

   - For a **Needs review** build, tick the review box (or add `-f reviewed_changes=true`) once
     you've confirmed the removals are intended.
   - If the check can't give an answer (for example, the private repository's minutes are used
     up), write why in `no_check_reason`. The reason is kept in the release notes. It isn't
     accepted after a **fail**, and a later check that gives no answer doesn't undo a fail (or a
     pass): only a new pass or fail replaces one.
   - To go back to an earlier census, promote its tag.

**Promoting publishes the census.** Every census load that names no release gets the promoted full
census, `full-census-manager-latest`, verified against its SHA-256: ordinary sessions through
`load.data.manager.from.cache("census.manager.rdata")`, and SHIELD and the HIV models when their
`data_managers.csv` follows latest. Which file that is, is set in the analysis repository's
`commoncode/data_manager_sources.json`. The HIV build and the
syphilis and HIV section scripts read it too (`data_processing/census.manager/FULL_CENSUS_RELEASE`).
Checkouts of the analysis repository that haven't pulled since 2026-12-22, including `shield-v2`
until `master` is merged into it, still load the census from `tfojo1/jheem_analyses`, which no longer
changes.

More detail on the census build: `data_processing/census.manager/README.md`.

## Copies of OneDrive Managers

*The Snapshot OneDrive Managers workflow and `scripts/snapshot_onedrive_managers.R` stay
with the analysis repository, which holds the cache metadata they read; they are not in
this repository.*

Managers published through the OneDrive cache (Ryan White, Medicaid) are replaced
in place by each update. The **Snapshot OneDrive Managers** workflow keeps a copy of each
version: whenever `commoncode/data_manager_cache_metadata.Rdata` changes on master, it
downloads each manager the metadata names, checks it is the version the metadata describes,
and publishes it as an immutable release named after the file and its last-modified date,
e.g. `census-manager-onedrive-v2026.10.26`. Versions already kept are skipped. Nothing
changes in how managers are published or loaded.

Census was published this way until 2026-11-04; it is now published by promotion
([above](#census-manager)). Its kept OneDrive versions still load by tag:

```r
CENSUS.MANAGER <- load.data.manager.from.cache(
  "census.manager.rdata", release.tag = "census-manager-onedrive-v2026.10.26")
```

The workflow can also be run by hand (**Actions > Snapshot OneDrive Managers**), and the
script directly: `Rscript scripts/snapshot_onedrive_managers.R [--dry-run] [file ...]`.

## Uploading New Raw Data

When new data files are added to the NAS:

```bash
# Best run from shield1 for fast upload speeds
Rscript scripts/upload_raw_data.R /mnt/jheem_nas_share
```

Creates one archive per `data_raw/` subdirectory, uploaded as a new
immutable release (e.g., `data-raw-v2026.03.11`). Update the merge
workflow's default `raw_data_release_tag` to use the new version.

## Uploading Manager Dependencies

When surveillance.manager is rebuilt:

```bash
Rscript scripts/upload_manager_deps.R /mnt/jheem_nas_share
```

## Upload Scripts Reference

| Script | What it uploads | Release tag |
|--------|----------------|-------------|
| `upload_sections.R` | 4 syphilis section .rdata files + `SHA256SUMS.txt`, `provenance.json` | `syphilis-sections-v{date}` (immutable) and `syphilis-sections-latest` (mutable) |
| `upload_raw_data.R` | All of `data_raw/` (per-subdir archives) | `data-raw-v{date}` (immutable) |
| `upload_hiv_sections.R` | 5 HIV section .rdata files + `SHA256SUMS.txt`, `provenance.json` | `hiv-sections-v{date}` (immutable) and `hiv-sections-latest` (mutable) |
| `upload_census_sections.R` | 3 census section .rdata files + `SHA256SUMS.txt`, `provenance.json` | `census-sections-v{date}` (immutable) and `census-sections-latest` (mutable) |
| `upload_manager_deps.R` | surveillance manager + strat results | `data-managers-v{date}` (immutable) |
| `snapshot_onedrive_managers.R` | each OneDrive manager version (run by its workflow) | `{file}-onedrive-v{date}` (immutable) |

The upload scripts take the NAS root as their first argument. All of these scripts require the `gh` CLI.

Each section upload also attaches `provenance.json`, recording where the upload ran from:
the commit and branch of the jheem-data checkout, its uncommitted changes under
`data_processing/` and `commoncode/`, and the R, jheem2, locations, and distributions
versions installed. Run the upload from the checkout that built the sections. The record
describes the upload; a section built earlier, with other code, shows that only in its
modified time. Nothing is enforced.
