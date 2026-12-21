# Census comparison tools

Used by every manager build that is given a release to reproduce (`reference_release_tag`
in the Build workflows):

- [`compare.R`](compare.R) compares a candidate manager with a published one: the
  structural checks of the reference's outcomes, sources, ontologies, stratifications and
  dimension values; every shared array cell by cell, including missing values; the stored
  data as a whole; and twelve metadata fields (using [`validation/`](../validation)). Only
  counts are printed; the report stays with the build.
- [`assessment.R`](assessment.R) holds the reproduction requirements that
  [`validation/assess_reproduction.R`](../validation/assess_reproduction.R) applies: every
  array compared, no changed cell, identical stored data, every verified metadata field
  equal.
- [`reference/`](reference) records the November 5 census reproduction: the digests of its
  inputs and result (`2026-11-05.tsv`) and the comparisons it recorded
  (`2026-11-05-comparisons.json`). The unit tests in [`tests/`](../tests) use them.

## History

On December 8, 2026, a workflow here rebuilt the November 5 census manager from its three
published sections and matched the published manager in all 31 arrays and 12 metadata
fields ([run](https://github.com/CIPHER-Epi/jheem-data/actions/runs/48115327216)). It was
removed on December 21. Build Census Manager has the same check: given
`reference_release_tag`, it publishes nothing and judges the rebuild with the tools above,
and every build reports the merge's time and peak memory. That reference step has run on
GitHub for the HIV Dec 2 rebuild, not yet for a census. The workflow, its scripts and this
folder's earlier README are in git history before that date.
