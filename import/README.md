# Data manager source imported from tfojo1/jheem_analyses

The data manager code in this repository (`data_processing/`, `scripts/`, the build and
promote workflows in `.github/`) was imported from `tfojo1/jheem_analyses@e4adaa4c` on
December 9, 2026, at the same paths, so the section scripts, NAS (`Q:`) paths, upload
commands and workflow names work as they did. Edits made there since are carried across
(below); the source is now
[`tfojo1/jheem_analyses@2dcbc601`](https://github.com/tfojo1/jheem_analyses/tree/2dcbc6011bd8469aa32c5aaf0e92ddc00b0dc2d2)
(December 21). [`manifest.tsv`](manifest.tsv) lists every file that was edited for the
move or left out, with the reason. Every other imported file is byte-identical to the
source. [`check_source.py`](check_source.py) checks this against the source commit, and
the **Test: imported code, publication holds and build steps** workflow runs it on pull
requests.

The census and the HIV surveillance manager are built and promoted here since 2026-12-22, and
their scripts are edited here. Syphilis is still built, released and promoted in
`tfojo1/jheem_analyses` until it moves, and its code is edited there. A script both use (such
as `data_processing/aggregate_county_to_msa_new.R`) has a copy in each repository until then:
an edit to one must be carried to the other, with the routine below.

## Carrying edits from tfojo1/jheem_analyses

Do this before building a manager here, and before each manager moves. With a checkout of
`tfojo1/jheem_analyses` at `$SRC`, `OLD` the manifest's `source` commit and `NEW` the
commit to carry:

1. **List what changed** in the import scope:
   `git -C $SRC diff --name-status $OLD $NEW -- data_processing scripts .github`, plus the
   manifest's `shared` paths.
2. **Bring each file across.** A file the manifest doesn't list: copy the new version
   (`git -C $SRC show $NEW:<path> > <path>`). A file listed as `edited`: apply the change
   to our edited copy by hand (`git merge-file <path> <old version> <new version>`), and keep
   its reason current. A new file: copy it, or list it as excluded with the reason if this
   repository replaces it or it belongs to an application. A deleted file: delete it.
3. **Point the manifest's `source` line at `NEW`** and run
   `python3 -I import/check_source.py --source-git-dir $SRC`. It passes only if every file
   equals `NEW` except the listed edits.
4. **Check that no listed edit hides a change.** Every `edited` path that changed between
   `OLD` and `NEW` must be one you merged by hand in step 2:
   `awk -F'\t' '$1=="edited"{print $2}' import/manifest.tsv | while read p; do [ "$(git -C $SRC rev-parse -q --verify $OLD:"$p")" = "$(git -C $SRC rev-parse -q --verify $NEW:"$p")" ] || echo "$p"; done`

The December 21 carry (`e4adaa4c` to `2dcbc601`) brought across 10 of the 12 R files Zoe
changed on December 9, 10 and 17, and the syphilis spec, which that build updated four
times. The other two, both census, were left out on purpose. The merge's new last line
sources her smaller-census script, which loads the promoted census rather than the merged
one and writes to `Q:`. The script itself is replaced by `census.manager.products.R` and
`make_census_pair.R`, which apply the same rules to the file the build has just merged and
keep total population for 2000–2007. `.gitignore` also changed there, only for
application files, so nothing of it was carried.

## Checkout layout

Run scripts from the root of this repository, as before from `jheem_analyses`. Some
scripts reach into sibling checkouts by relative path, so keep them side by side:

```
<parent>/
  jheem-data/       this repository
  jheem2/           section and merge scripts source ../jheem2/R/HELPERS_array_helpers.R
  jheem_analyses/   the analysis checkout; its manager loader is used, see below
```

The steps that read the census here (HIV section 1, both census reads of the HIV merge,
and syphilis section 3) read the Full Census Manager, never the ordinary census, which may
be the smaller one ([`full_census_reads.R`](../data_processing/census.manager/full_census_reads.R)).
With no settings they read the release declared in
[`data_processing/census.manager/FULL_CENSUS_RELEASE`](../data_processing/census.manager/FULL_CENSUS_RELEASE)
(`full-census-manager-latest`, the promoted full census), with the analysis checkout's loader,
`../jheem_analyses/commoncode/cache_manager.R` (used only if
`load.data.manager.from.cache()` is not already defined in the session). The loader reads
`../jheem_analyses/commoncode/data_manager_sources.json`, which must configure that
release's asset (`census.manager.rdata`, or `full.census.manager.rdata` for a
`full-census-manager-*` release; pull the analysis checkout if it doesn't), and
records the dated release it verified; the step checks it is the one requested, and names it. The loader keeps downloaded managers in
`../jheem_analyses/cached`, or else in `<parent>/../cached`: the same places as when the
scripts ran from `jheem_analyses`. `FULL_CENSUS_RELEASE` names another full census release, and
`FULL_CENSUS_MANAGER_FILE` a full census file, which needs no analysis checkout; setting
both is an error, and `census-manager-latest`, the smaller census, is refused. Section scripts read and write the NAS
under `Q_ROOT` (default `Q:`), unchanged.

## Publication hold

Publishing section files, raw data, dependency bundles, manager builds and promotions
from this repository has not been cleared. [`.github/publication-hold`](../.github/publication-hold)
lists each kind of release that is held:

- The upload scripts (`scripts/upload_*.R`, `.github/create-releases.sh`) check their
  files as before. `--dry-run` works unchanged. A normal run stops with exit status 3
  just before its first release write, and nothing is created, moved or deleted. Their
  releases go to this repository, `CIPHER-Epi/jheem-data`, once their hold is lifted.
- The build workflows build and check as before, but publish no release, artifact or
  package cache. The merge and the comparison, consumer and quality steps keep their
  output in files on the runner (`scripts/ci/quiet_step.sh`). The run log gets only
  statuses, counts and digests; the run summary is a compact table of fixed labels,
  counts, results and digests (`scripts/ci/compact_summary.sh`; for the syphilis build,
  whose validation report is not a baseline comparison, `scripts/ci/syphilis_summary.sh`);
  and a failure summary
  names the log and a fixed kind of error, quoting no log text
  (`scripts/summarize_build_failure.sh`). `scripts/ci/publication_plan.sh` decides this
  once per build; a rebuild of a release (`reference_release_tag`) is treated the same
  way even once publishing is cleared. The **Test: held builds keep data out of logs** workflows show this on
  GitHub's runner with fabricated output.
- The promote workflows stop before changing any release.

To lift a hold, delete its line in a reviewed commit and keep the file in place: if
the file is missing, empty or unreadable, everything is held. `tests/import/` shows each entry
point stopping at the hold, using a stub `gh` that refuses writes.
A syphilis build run from `main` may also commit an updated structural spec
(`syphilis_manager_spec.json`, structure only). Its release job does that with the release, so
a held build doesn't.

## Not yet usable from this repository

- **Build inputs.** The builds read their input releases from this repository:
  - syphilis: `syphilis-sections-latest`, `data-raw-latest`, `data-managers-latest`
  - HIV: `hiv-sections-latest`, `data-raw-latest`, the
    `hiv-surveillance-manager-latest` baseline, and `syphilis-manager-latest`; its census
    is the declared `census-manager-v2026.11.05`, a historical input (below)
  - census: `census-sections-latest` and the `full-census-manager-latest` baseline (for the
    first build here, name `census-manager-v2026.11.05`, a historical input)

  None of these exist here yet, so a build with its default inputs stops before
  installing anything (step *Resolve the inputs*). A build can instead name historical
  inputs: dated releases in `tfojo1/jheem_analyses` listed in
  [`.github/historical-inputs.tsv`](../.github/historical-inputs.tsv) with the SHA-256
  each asset must have. Those are read from there and nowhere else; every other input,
  and every `*-latest` alias, only from this repository. An input missing from its host
  is an error. Each build records where every input came from in `input_sources.tsv`.
  The list is tracked: if it is missing, empty or unreadable, no input is read at all
  (its tags are never taken for new ones). So far it holds the inputs and results of the
  November 5 census build (with its November 4 baseline), the December 2 HIV build, and
  the December 4 and December 9 syphilis builds (December 9 is the syphilis reference). A
  build that reads every matching asset of a release (the syphilis build's sections and
  raw-data archives) needs the pinned and the published names to be the same, both ways;
  a lookup error is never taken for an absent file.
- **Reproducing a release.** A build that names `reference_release_tag` must reproduce
  that release completely: `census/compare.R` (the comparison the November 5
  reproduction uses) must exit 0, and `validation/assess_reproduction.R` requires a
  complete report about exactly the reference and the candidate, no structural
  difference, every array compared, no changed cell, identical data and every verified
  metadata field equal (`reference_check.json`). The candidate's differences from its
  baseline (for the November 5 census, the known November 4 changes) are reviewed
  separately and only mark the build as needing review. The syphilis build has its own
  workflow; it runs the same check (`scripts/ci/check_reproduction.sh`) with
  `reference_release_tag`, records its validation against the active spec without
  deciding on it, and compares its review findings with the reference's.
- **Private SHIELD check (census).** A private repository can call `manager-build.yml`
  to build from this repository's code at an exact commit (`source_repository`,
  `source_ref`) and keep the candidate as its own private artifact (`retain_candidate`)
  for its application-side check. `scripts/ci/private_retention.sh` refuses unless
  GitHub reports the calling repository private and not this one. This repository's own
  builds keep and publish nothing while their builds kind (`hiv-builds`, `syphilis-builds`) is held.
- **SHIELD check (census).** SHIELD is application source, so it runs in the private analysis
  repository. The census build starts it through a GitHub App and records the answer on the
  release; Promote Census Manager requires a pass (`.github/workflows/census-shield-check.yml`,
  `scripts/ci/promote_census.sh`). Until the App's key is in this repository's `shield-check`
  environment, the answer is always inconclusive.
- **Application files these scripts source**, which are not in this repository:
  - `ryan.white.data.manager.processing.main.R` sources
    `applications/ryan_white/ryan_white_data_ontology_mappings.R` and
    `applications/ryan_white/ryan_white_data_cleanup.R`.
  - `QA/check for mappings.R` sources `commoncode/check_for_needed_mappings.R`.
  - `pa_viral_suppression/verify_pa_integration_final.R` and some archived scripts
    source EHE model files.
- **Serialized inputs left out:** `nsduh_processing_new.R` reads
  `age_regroup_state.RData` and `age_regroup_substate_region.RData` from
  `data_processing/hiv.surveillance.manager/`. Those files are not republished here.
- **The scheduled jheem2 check** (`check-jheem2-dev.yml`) is data-side but not enabled
  here. It runs the HIV build every six hours, so it waits until this repository has
  that build's input releases.

## Shared file from the application

`applications/EHE/ehe_ontology_mappings.R` is copied verbatim (source blob
`0f9f945ae58666381225ce3298664de517e614ec`). The HIV build's consumer check sources it
and records its digest, and so does Ryan White processing. The application owns it:
compare it with the application's copy at the final sync.
