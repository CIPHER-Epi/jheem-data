# JHEEM data managers

Builds, checks and releases for the JHEEM data managers: census, HIV surveillance and
syphilis. The code was imported from `tfojo1/jheem_analyses` on December 9, 2026
([import](import/README.md)).

**All three are built and promoted here,** and analyses load them from here: the census and HIV
since December 22, 2026, syphilis since December 23. Releases made before that stay in
[`tfojo1/jheem_analyses`](https://github.com/tfojo1/jheem_analyses/releases) and still load by tag.
To stop something from being published from here, add it to
[`.github/publication-hold`](.github/publication-hold).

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

## A new HIV surveillance or syphilis manager

The same steps, with no SHIELD check:

| | Upload | Build and promote | Detail |
|---|---|---|---|
| **HIV** | `Rscript scripts/upload_hiv_sections.R Q:` | the **HIV Surveillance Manager** workflows | [guide](scripts/README.md#hiv-surveillance-manager) |
| **Syphilis** | `Rscript scripts/upload_sections.R Q:` | the **Syphilis Manager** workflows | [guide](scripts/README.md#syphilis-manager) |

**What the build checks.** An HIV build is compared with the promoted HIV manager, and its notes list
what was removed, added or changed. A syphilis build is checked against its spec (the outcomes, years
and strata it should have), not against the promoted data. Its notes show anything missing or new,
but not changed numbers.

**After promoting an HIV manager, or going back to an earlier one, refresh the copy on `Q:`.** The
syphilis sections and merge read the HIV manager from there, and nothing updates it for you:

```bash
gh release download hiv-surveillance-manager-latest --repo CIPHER-Epi/jheem-data --pattern surveillance.manager.rdata --dir Q:/data_managers --clobber
```

If the syphilis build here should use it too, run `Rscript scripts/upload_manager_deps.R Q:`
afterwards.

**SHIELD v2 doesn't get a new syphilis manager yet.** Promoting one reaches everyone on `master` of
`jheem_analyses`. The `shield-v2` branch keeps loading the last syphilis manager published in
`tfojo1/jheem_analyses` (December 17), with no warning, until `master` has been merged into it. The
same goes for a new census.

## Workflows

| In the Actions tab | What it does |
|---|---|
| **Build Census Manager**, **Build HIV Surveillance Manager**, **Build Syphilis Manager** | Build a manager from its uploaded sections, check it (census and HIV against the promoted manager, syphilis against its spec), and publish it as a dated release (when its hold allows) |
| **Promote Census Manager**, **Promote HIV Surveillance Manager**, **Promote Syphilis Manager** | Make a dated build the one people get (`-latest`) |
| **Census SHIELD Check** | Started by Build Census Manager after each build. Start it by hand only to retry a check that gave no answer |
| **Check jheem2 dev** | Runs by itself when jheem2's `dev` branch changes: builds the HIV manager with it, to catch a change that would break a build. Publishes no release |
| **Shared build steps** | The steps the Build workflows share. It can't be started by itself |
| **Test: …** | Run by themselves on pull requests, with made-up data only |

The census build's checks: [`data_processing/census.manager/README.md`](data_processing/census.manager/README.md).
