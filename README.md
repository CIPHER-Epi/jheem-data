# JHEEM data managers

Builds, checks and releases for the JHEEM data managers: census, HIV surveillance and
syphilis. The code was imported from `tfojo1/jheem_analyses` on December 9, 2026
([import](import/README.md)).

**The census and the HIV surveillance manager are built and promoted here since December 22,
2026,** and analyses load them from here. Syphilis is still built and promoted in
[`tfojo1/jheem_analyses`](https://github.com/tfojo1/jheem_analyses/releases) until it moves; until
then the HIV build reads the raw data and the syphilis manager from there.
[`.github/publication-hold`](.github/publication-hold) lists what may not be published from
here yet.

## A new census

Keep this checkout next to `jheem_analyses` and `jheem2`
([layout](import/README.md#checkout-layout)), and pull `jheem_analyses` first.

1. **Rebuild the sections** you need, as before, from this checkout's root:
   `data_processing/census.manager/census.processing.for.merging/section.1.processing.R` to
   `section.3.processing.R`. They save to `Q:/data_managers/data.manager.merge/`.
2. **Upload them:** `Rscript scripts/upload_census_sections.R Q:`. Run it with `--dry-run` first
   to check the files without uploading anything.
3. **Build:** Actions → **Build Census Manager** → Run workflow, with the defaults. It takes about
   ten minutes and publishes two dated pre-releases: `full-census-manager-v…` (everything) and
   `census-manager-v…` (the smaller file). Read the full one's notes: what changed compared with the
   promoted census, and whether it **needs review**.
4. **SHIELD check:** it starts by itself after the build and takes 10 to 15 minutes more. Its
   answer (pass, fail or inconclusive) is on the `census-manager-v…` release. If it's
   inconclusive, run **Census SHIELD Check** by hand with that tag.
5. **Promote:** Actions → **Promote Census Manager** → Run workflow, with the dated tag (or blank
   for the newest build). It needs the check's pass, and the review box ticked if the build needs
   review. From then on, every census load that names no release gets the new full census. To go
   back, promote an earlier tag.

More detail, including what each answer means: [`scripts/README.md`](scripts/README.md#census-manager).
A new HIV surveillance manager works the same way, with `scripts/upload_hiv_sections.R` and the
HIV Build and Promote workflows, and no SHIELD check:
[`scripts/README.md`](scripts/README.md#hiv-surveillance-manager).

## Workflows

| In the Actions tab | What it does |
|---|---|
| **Build Census Manager**, **Build HIV Surveillance Manager**, **Build Syphilis Manager** | Build a manager from its uploaded sections, compare it with the promoted one, and publish a dated pre-release (when its hold allows) |
| **Promote Census Manager**, **Promote HIV Surveillance Manager**, **Promote Syphilis Manager** | Make a dated build the one people get (`-latest`) |
| **Census SHIELD Check** | Started by Build Census Manager after each build. Start it by hand only to retry a check that gave no answer |
| **Shared build steps** | The steps the Build workflows share. It can't be started by itself |
| **Test: …** | Run by themselves on pull requests, with made-up data only |

The census build's checks: [`data_processing/census.manager/README.md`](data_processing/census.manager/README.md).
