# JHEEM data managers

Builds, checks and releases for the JHEEM data managers: census, HIV surveillance and
syphilis. The code was imported from `tfojo1/jheem_analyses` on December 9, 2026
([import](import/README.md)). Until a manager moves here, it is built and promoted in
[`tfojo1/jheem_analyses`](https://github.com/tfojo1/jheem_analyses/releases), and no
analysis loads this repository's releases.

[`.github/publication-hold`](.github/publication-hold) lists what may not be published from
here yet.

## Workflows

| In the Actions tab | What it does |
|---|---|
| **Build Census Manager**, **Build HIV Surveillance Manager**, **Build Syphilis Manager** | Build a manager from its uploaded sections, compare it with the promoted one, and publish a dated pre-release (when its hold allows) |
| **Promote Census Manager**, **Promote HIV Surveillance Manager**, **Promote Syphilis Manager** | Make a dated build the one people get (`-latest`) |
| **Census SHIELD Check** | Started by Build Census Manager after each build. Start it by hand only to retry a check that gave no answer |
| **Shared build steps** | The steps the Build workflows share. It can't be started by itself |
| **Test: …** | Run by themselves on pull requests, with made-up data only |

How to upload sections, build and promote: [`scripts/README.md`](scripts/README.md). The
census build's checks: [`data_processing/census.manager/README.md`](data_processing/census.manager/README.md).
