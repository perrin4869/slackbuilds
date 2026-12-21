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

- `sbo/<category>/<prgnam>/` - each package's `.info`/`.SlackBuild`, as in
  `SlackBuildsOrg/slackbuilds`. An update PR's **Files changed** tab is the
  diff that gets submitted. `submit.yml` regenerates against fresh upstream
  at merge time and notes it on the upstream PR if the result differs.
- `packages/<prgnam>.conf` - how to detect and regenerate each package.
- `image/` - the check image: `Dockerfile`, its two toolchain variants, the
  boot entrypoint, and `sbopkg.conf`, which `check.yml` mounts as sbopkg's
  per-user conf to select the `local` repository slot for the mounted tree.
- `scripts/lib.sh` - shared functions for the workflows.
- `scripts/nvchecker-version.sh scm <kind> <repo> <regex> [host] | regex <url> <regex>` -
  runs nvchecker for one source and prints the version it resolves.
- `scripts/regenerate-package.sh <prgnam> <version> <upstream-checkout> <out-dir>` -
  writes the `.info` and `.SlackBuild` for one package at a version.
- `scripts/rust-info.sh` - crate list generator for Rust packages.
- `scripts/check-build.sh` - what `check.yml` runs inside the check image:
  sbolint, build, sbopkglint.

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
  by hand. A host with a tag API is resolved through it (`github`/`gitea`
  sources), another git host through its own tags (`git` source), and a host
  with neither by scraping (`regex` source).
- `sync-newreleases.yml` reconciles newreleases.io with `packages/*.conf` when
  it changes on master: a GitHub package that is not `FROZEN` is added (and its
  webhook attached), and a project for a package that is `FROZEN` or no longer
  GitHub-hosted is removed.

Each package has one update branch, `update/<prgnam>`. A newer release
updates the open PR instead of opening another one.

A release that is already proposed on the package's open update PR is reported
`PENDING` rather than `UP_TO_DATE`: nothing is left for the pipeline to do, but
it is waiting on a merge rather than being current.

Nothing but `submit.yml` should move a package upstream, so upstream being
ahead of this repo's `VERSION` is reported and acted on. If a newer release
exists the update PR is generated from upstream anyway, so it carries the
change; if not, there is nothing to bump to, the package is reported `IMPORT`
and `update-pr.yml` runs in `mode: sync`, copying upstream's whole package
directory into `sbo/<category>/<prgnam>/`. Either way the PR gets a comment
naming both versions, because that notification is how you find out.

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
| `SBO_SUBMIT_TOKEN` | `submit.yml` | Classic PAT with `repo` and `workflow` scopes. A fine-grained PAT can't open PRs on a repo you don't own. `workflow` is needed to sync the `sbo` fork and push to it once upstream has changed its workflow files. |
| `SBO_UPDATE_PR_TOKEN` | `update-pr.yml`, `bump-sbopkg.yml` | Fine-grained PAT for this repo, Contents and Pull requests read/write. Workflows on PRs opened by `github-actions[bot]` need manual approval. |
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
