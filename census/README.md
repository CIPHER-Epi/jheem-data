# Census build

The [Census build workflow](../.github/workflows/census-build.yml) rebuilds the census
manager from its published sections on a GitHub-hosted runner and checks the result
against published releases. Its first job is to reproduce the hosted build of
`census-manager-v2026.11.05` (tfojo1/jheem_analyses, commit `e843a223`) from the same
inputs and environment.

It runs on pull requests that touch the build, and by hand (`workflow_dispatch`). Its
token can only read this repository. It does not upload, cache, release or promote
anything: the candidate is discarded with the runner, and the job summary holds the
result as aggregate facts (digests, counts, array paths and dimension values, never data
values).

## Steps

1. Check out jheem2, locations and distributions at the commits the hosted Nov 5 build
   recorded, set up R 4.4.2, and install CRAN packages from the Posit Package Manager
   snapshot of 2026-10-27 ([`scripts/install-r-packages.R`](../scripts/install-r-packages.R)).
2. Run the unit tests ([`tests/`](../tests)): synthetic managers, no data, no jheem2.
3. Download the inputs from their dated public releases and verify their SHA-256
   ([`scripts/fetch-census-reference.sh`](../scripts/fetch-census-reference.sh), manifest
   [`reference/2026-11-05.tsv`](reference/2026-11-05.tsv)):
   `census-sections-v2026.11.05` (three sections), `census-manager-v2026.11.04` (the
   baseline) and `census-manager-v2026.11.05` (the expected result).
   [`check_inputs.R`](check_inputs.R) records the digests and fails on any missing,
   extra or different file.
4. Merge the sections ([`merge.R`](merge.R)): the same loads, imports and save as the
   merge script that built the Nov 5 release, without its shared-drive paths. Time and
   peak memory are measured.
5. Compare the candidate with each published manager ([`compare.R`](compare.R), using
   [`validation/`](../validation)): the structural checks of the reference's outcomes,
   sources, ontologies, stratifications and dimension values; every shared array cell by
   cell, including missing values; the stored data as a whole; and twelve metadata
   fields.
6. Assess both comparisons ([`assess.R`](assess.R), [`assessment.R`](assessment.R))
   against [`reference/2026-11-05-comparisons.json`](reference/2026-11-05-comparisons.json),
   and write the job summary.

## What passes

The build passes only if all of these hold:

- **Inputs**: the five files match the manifest.
- **Reproduction of `census-manager-v2026.11.05`**, each requirement checked on its own
  (not through the structural comparison's pass/fail field): every array in either
  manager is compared (31 in each); no cell changed; the stored data are identical; and
  all 12 verified metadata fields are equal. Every other fact the comparison states must
  also be as recorded (69 structural checks, no failures, warnings or notices).
- **Known changes from `census-manager-v2026.11.04`**: the differences are exactly those
  the hosted Nov 5 build recorded against the same baseline: in one of 31 arrays
  (`deaths > estimate > census.deaths > census > year__location`) the years 2000 and 2020
  are gone and no cell changed, and the metadata fields `details` and `url` differ.
  Anything more, or less, fails.

The summary distinguishes these outcomes: *reproduced*; *not reproduced* (the candidate
differs from Nov 5); *the known-changes record does not match* (the candidate matches
Nov 5, but not the record of how Nov 5 differs from Nov 4); and *inputs differ*.

The lost years are listed as a separate **review item**: the hosted Nov 5 build recorded
the same structural difference and was published as a prerelease needing review. It is
expected here, not a failure of reproduction, and this build does not decide whether the
change was intended.

## Not covered

- **SHIELD**: pending. This repository holds no application source. The hosted Nov 5
  build started SHIELD with the published Nov 5 manager; a candidate built here has not
  been checked with SHIELD or any other application.
- File bytes: each build's file differs (a manager records when it was built), so the
  candidate's digest never matches the published one. Reproduction is judged on the
  stored data and metadata; `creation.date`, `last.modified.date` and runtime methods
  are excluded.
- Sections are taken as published; rebuilding them from raw data is not tested.

## Running it locally

From the repository root, with R 4.4.2 and the pinned jheem2, locations and
distributions installed:

```sh
Rscript tests/run.R
work=/path/outside/the/checkout
bash scripts/fetch-census-reference.sh "$work/inputs"
Rscript census/check_inputs.R census/reference/2026-11-05.tsv "$work/inputs" "$work/inputs.tsv"
mkdir -p "$work/candidate"
Rscript census/merge.R "$work/inputs/sections" "$work/candidate/census.manager.rdata"
for role in expected baseline; do
  Rscript census/compare.R "$work/inputs/$role/census.manager.rdata" \
    "$work/candidate/census.manager.rdata" "$work/report-$role.json"
done
Rscript census/assess.R census/reference/2026-11-05-comparisons.json \
  census/reference/2026-11-05.tsv "$work" "$work/summary.md"
```

The merge takes about 1.5 minutes and 10 GiB of memory on the hosted runner.
