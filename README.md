# slackbuilds

Maintainer pipeline for Julian Grinblat's (`julian@dotcore.co.il`) packages on
[SlackBuilds.org](https://slackbuilds.org/). It detects upstream releases,
opens an update PR here, builds and lints it, and after merge opens the PR
against `SlackBuildsOrg/slackbuilds` from `<owner>/sbo`, a fork of it under the
same account as this repo.

```
upstream release ──▶ webhook.yml / poll.yml open a PR here
                          │
                          ▼
                    check.yml: sbolint + sbopkg -B -i + sbopkglint
                          │
                     review + merge
                          │
                          ▼
                    submit.yml: opens the PR upstream
```

## Layout

- `sbo/<category>/<prgnam>/` - this repo's copy of each package, laid out as in
  `SlackBuildsOrg/slackbuilds`. An update PR's **Files changed** is what
  `submit.yml` submits, and it refuses when upstream moved the package since.
  A newer `VERSION`, or a higher `BUILD` for the same version, is submitted. New
  SlackBuilds go through the form on the slackbuilds.org website.
- `packages/<prgnam>.conf` - how to detect and regenerate each package.
- `image/` - the check image: `Dockerfile`, its two toolchain variants, the
  boot entrypoint, and `sbopkg.conf`, which `check.yml` mounts as sbopkg's
  per-user conf to select the `local` repository slot for the mounted tree.
- `scripts/lib.sh` - shared functions for the workflows.
- `scripts/nvchecker-version.sh scm <provider> <repo> <regex> | git <url> <regex> | regex <url> <regex>` -
  runs nvchecker for one source and prints the version it resolves. `scripts/lib.sh`
  holds the one place that says which hosts count as providers (`provider_of`,
  `host_of`): adding one there makes it pollable, resolvable and trackable.
- `scripts/regenerate-package.sh <prgnam> <version> <upstream-checkout> <out-dir>` -
  writes the `.info` and `.SlackBuild` for one package at a version: upstream's two
  files with `VERSION`, `BUILD` and the download keys rewritten, and everything else
  carried over.
- `scripts/rust-info.sh` - prints the `DOWNLOAD`/`MD5SUM` block for a Rust package,
  crate list and checksums included.
- `scripts/info.awk` - the one definition of an `.info` entry, with continuations
  joined: `-v get=KEY` prints a value, `-v rewrite=1` replaces the entries named in
  `$INFO_FRAGMENT` in place.
- `scripts/check-build.sh` - what `check.yml` runs inside the check image:
  sbolint, build, sbopkglint.
- `tests/` - [bats-core](https://github.com/bats-core/bats-core) tests, run by
  `tests.yml` on changes to `scripts/`, `tests/` or `.github/`: the helpers'
  behaviour, `check-package.sh`'s verdicts, `regenerate-package.sh`'s guards,
  and the step bodies themselves, extracted from the workflows by
  `tests/harness/run_step.py` and run against stubs of `gh`, `curl`, `wget` and
  `nvchecker`. Expressions, matrices and job dependencies still need a real run.

## Tests

Three dependencies: bats-core and PyYAML from SBo, plus jq, which `-current` ships in
its base system (before that, `d/jq` comes from SBo):

```sh
sbopkg -i bats-core          # SBo's development/bats-core
slackpkg install python-PyYAML
sbopkg -i jq                 # base as d/jq since -current
bats tests/                  # from the repository root
```

PyYAML is how the harness reads a workflow; jq is how the tests read back what a
step wrote.

`AGENTS.md` is the same material from the other side: what talks to what, how to
verify a change without GitHub, and the traps already hit.

Elsewhere: `brew install bats-core jq` or `npm install -g bats` (that publication
lags the tags), and `python3 -m pip install --user pyyaml`.

No venv is needed for one library. If you would rather not touch the system
interpreter at all, `uv run --with pyyaml bats tests/` installs PyYAML into a
throwaway environment and runs the suite from there - uv is the one that makes
that a single command rather than a venv to create, activate and clean up.

In CI, `tests.yml` uses `bats-core/bats-action` and installs PyYAML from
`tests/requirements.txt`.

bats 1.5.0 is the floor (`run` with flags, `--separate-stderr`); SBo packages
exactly that. `tests/test_helper.bash` asks for the minimum where bats is new enough
to be asked (1.7.0+), which is what silences bats' warning about flags.

## Adding a package

Copy `sbo/<category>/<prgnam>/` from upstream, then add
`packages/<prgnam>.conf`:

| Field | |
|---|---|
| `CATEGORY`, `PRGNAM` | As upstream. |
| `SOURCE` | Repository URL. For `github.com`/`codeberg.org` it also selects the version check. |
| `TAG_REGEX` | Anchored ERE matched against each tag; capture group 1 is the version. Filters out test tags, backports and the like. |
| `DOWNLOAD_URL` | Source URL with `%VERSION%`. |
| `STRATEGY` | `tarball` (default) or `rust` (regenerates the crate list). |
| `X86_64_ONLY=1` | Writes `DOWNLOAD_x86_64` instead of `DOWNLOAD`. |
| `CHECK_IMAGE` | Image variant for `check.yml` (`rust-opt`, `google-go-lang`). |
| `NVCHECKER_REGEX` | Set when the host has no tag list to read - `wofi`'s hg.sr.ht serves no `/json-tags`. The page below is scraped and this regex's capture group is the version. |
| `FROZEN=1`, `FROZEN_REASON` | Never opens a PR; the run summary still reports how far behind it is. |

## Detection

- `webhook.yml` handles `repository_dispatch: upstream-release` events from a
  [newreleases.io](https://newreleases.io/) webhook. The package is the one
  whose `SOURCE` is the payload's `project` on its `provider` (`github` or
  `codeberg`), and the payload's `version` is the candidate version.
- `poll.yml` checks the packages whose host has no tag API weekly with
  [nvchecker](https://github.com/lilydjwg/nvchecker), or any single package
  by hand. A package that cannot be checked fails the run, but the packages
  that were checked still get their update PRs. A host with a tag API is resolved through it (`github`/`gitea`
  sources), another git host through its own tags (`git` source), and a host
  with neither by scraping (`regex` source).
- `sync-newreleases.yml` reconciles newreleases.io with `packages/*.conf` when
  it changes on master: a GitHub or Codeberg package that is not `FROZEN` is
  added (and its webhook attached), and a project for a package that is
  `FROZEN` or hosted somewhere newreleases.io has no provider for is removed.

Each package has one update branch, `update/<prgnam>`. A newer release
updates the open PR instead of opening another one.

A release that is already proposed on the package's open update PR is reported
`PENDING` rather than `UP_TO_DATE`: nothing is left for the pipeline to do, but
it is waiting on a merge rather than being current.

Nothing but `submit.yml` should move a package upstream, so upstream being
ahead of this repo's `VERSION` is reported and acted on: the version to reach
is whichever of upstream's and the release is newer, and `update-pr.yml`
generates from upstream, so the PR carries the other person's changes. The PR
gets a comment naming both versions, because that notification is how you find
out.

newreleases.io webhook payload template:

```json
{
  "event_type": "upstream-release",
  "client_payload": {
    "provider": "{provider}",
    "project": "{project}",
    "version": "{version}"
  }
}
```

## Secrets

| Secret | Used by | Purpose |
|---|---|---|
| `SUBMIT_TOKEN` | `submit.yml` | Classic PAT with `repo` and `workflow` scopes. A fine-grained PAT can't open PRs on a repo you don't own. `workflow` is needed to sync the `sbo` fork and push to it once upstream has changed its workflow files. |
| `UPDATE_PR_TOKEN` | `update-pr.yml`, `bump-sbopkg.yml` | Fine-grained PAT for this repo, Contents and Pull requests read/write. Workflows on PRs opened by `github-actions[bot]` need manual approval. |
| `NEWRELEASES_API_KEY` | `sync-newreleases.yml` | newreleases.io API key. |
| `NEWRELEASES_WEBHOOK_ID` | `sync-newreleases.yml` | Id of the newreleases.io webhook pointing at `https://api.github.com/repos/perrin4869/slackbuilds/dispatches`, with `Authorization: Bearer <PAT>`, `Accept: application/vnd.github+json` and the payload template above. |

Submission branches are pushed to a fork of `SlackBuildsOrg/slackbuilds`,
named by the required `SBO_FORK` **variable** (not a secret — it is just a
name), in `owner/name` form. Without it `submit.yml` and `update-pr.yml` stop
with an error rather than guess which fork to push to.

## Security

Webhook payloads, PR diff paths and upstream tags are untrusted. Pass them to
`run:` steps through `env:` and read them as `"$VAR"`. Never write
`${{ }}` inside a script, since GitHub substitutes it as text before the shell
parses it ([script injection](https://docs.github.com/en/actions/reference/security/secure-use#good-practices-for-mitigating-script-injection-attacks)).

## Images

`build-images.yml` builds `ghcr.io/<owner>/slackbuilds:15.0` on Dockerfile
changes and monthly. It also builds `slackbuilds-rust-opt` and
`slackbuilds-google-go-lang`, which preinstall that toolchain for packages
that set `CHECK_IMAGE`.

`sbo-maintainer-tools` (sbolint/sbopkglint) is not baked into the image: it
updates often, so the image entrypoint installs the current version from the
mounted tree every time a container starts.

`bump-sbopkg.yml` runs weekly: sbopkg is pinned by `SBOPKG_VERSION` in the
Dockerfile, so a new release opens a PR to bump it.
