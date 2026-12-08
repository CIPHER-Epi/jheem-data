# JHEEM data managers

Builds and validation for JHEEM data managers. The census migration starts with the published November 5, 2026 build as a reproducibility check.

## Census reference inputs

The [input manifest](census/reference/2026-11-05.tsv) records the three census section files, the November 4 baseline and the published November 5 manager. Each row identifies a SHA-256 digest, the original release tag and the path used for comparison. The [release-input workflow](../../actions/workflows/verify-census-inputs.yml) fetches the five files from their dated releases and verifies their contents.

To fetch or recheck the reference files locally, choose a directory outside your checkout and run:

```sh
bash scripts/fetch-census-reference.sh /path/to/census-reference
```

Historical releases and the current production builds are available in [jheem_analyses](https://github.com/tfojo1/jheem_analyses/releases).
