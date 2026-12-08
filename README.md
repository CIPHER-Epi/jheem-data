# JHEEM data managers

Builds and validation for JHEEM data managers.

## November 5 census build

On December 8, 2026, this repository rebuilt the November 5 census manager from its three published sections on a GitHub-hosted Linux runner. All 31 arrays matched the published manager across 155,371,656 cells. All 12 metadata fields checked also matched. [Build and comparison](https://github.com/CIPHER-Epi/jheem-data/actions/runs/48115327216) · [How to run it](census/README.md)

A second comparison checked whether the rebuild preserved the known changes since November 4. It found the same two missing years (2000 and 2020) in the census deaths table and the same changes to the `details` and `url` metadata. [Original November 5 release](https://github.com/tfojo1/jheem_analyses/releases/tag/census-manager-v2026.11.05)

The workflow checks scientific equivalence with the published release. It keeps the rebuilt file on the runner. Application validation and promotion are separate steps.

## Census reference inputs

The manifest records the three census section files, the November 4 baseline and the published November 5 manager. Each row identifies a SHA-256 digest, the original release tag and the path used for comparison. The input check fetched all five files and verified each digest. [Input manifest](census/reference/2026-11-05.tsv) · [Input verification run](https://github.com/CIPHER-Epi/jheem-data/actions/runs/48111748672)

To fetch or recheck the reference files locally, choose a directory outside your checkout and run:

```sh
bash scripts/fetch-census-reference.sh /path/to/census-reference
```

Historical releases and the current production builds are available in [jheem_analyses](https://github.com/tfojo1/jheem_analyses/releases).
