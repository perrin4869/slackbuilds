# Working in this repository

A copy of the SlackBuilds.org packages this fork tracks, plus the CI that keeps
them current. `README.md` is the user-facing documentation; this file is the
part that matters when changing the pipeline itself: what talks to what, how to
verify a change without GitHub, and the traps that have already caught us.

## Shape

- `packages/<prgnam>.conf` - one per tracked package: how to detect its version
  (`SOURCE`, `TAG_REGEX` or `NVCHECKER_REGEX`), and how to regenerate it.
- `sbo/<category>/<prgnam>/` - this repo's copy of the package, in upstream's
  layout. Written by the pipeline: an update PR mirrors upstream's directory over it,
  deletions included, so a hand fix here lasts until that package's next release -
  land it upstream before then, or the next submission proposes the reversion.
- `scripts/` - the shell the workflows run: `lib.sh` (shared helpers),
  `check-package.sh` (verdicts), `resolve-version.sh`, `nvchecker-version.sh`,
  `regenerate-package.sh`, `check-build.sh`, and vendored `rust-info.sh`, which here
  prints the `DOWNLOAD`/`MD5SUM` block that `regenerate-package.sh` merges.
- `.github/workflows/` - `webhook.yml` and `poll.yml` detect, `update-pr.yml`
  writes the version and opens the PR here, `adopt.yml` mirrors upstream's copy
  when it changed without a release, `submit.yml` pushes it upstream,
  `sync-newreleases.yml` reconciles the newreleases.io projects, `check.yml`
  builds, `lint.yml` lints, `tests.yml` tests.
- `.github/actions/` - `open-pr` (branch, PR, notification comment) and
  `setup-nvchecker`.
- `tests/` - bats-core tests; `README.md` says how to run them.

The data path: a release event or the weekly poll resolves a version, and
`check-package.sh` answers `NEEDS_UPDATE` / `UP_TO_DATE` / `PENDING` / `FROZEN`.
`update-pr.yml` writes the version it is given - poll and webhook send the release's,
a manual run may send any, for a downgrade or a lock - and `adopt.yml` mirrors
upstream's copy for a package that changed without a release, a build this repo is
ahead on staying, since it is a submission in flight. Both record `BASE_COMMIT`, the
upstream commit they were generated from, in the package's conf. Merging either
triggers `submit.yml`, which re-checks that upstream has not touched that directory
since `BASE_COMMIT` and then pushes the reviewed files to `$SBO_FORK` as
`<prgnam>/<version>` and opens the upstream PR; a downgrade is pushed as such, and a
copy that is already upstream's submits nothing and says so instead of failing.

## Verifying a change

Nothing here can be exercised by running a workflow, so:

- `bats tests/` runs the shell each step executes, with stubbed `gh`, `curl`,
  `wget` and `nvchecker`. The harness at `tests/harness/run_step.py` extracts one
  step's `run:` body and runs it with `GITHUB_OUTPUT` and `GITHUB_STEP_SUMMARY`
  pointing at anonymous in-memory files, so the step writes to a path as it would
  under GitHub. It prints those two files as one JSON object, `outputs` and
  `summary`, and exits with the step's status, so `run` leaves that in `$status`. One
  file per subject: `<script>.bats` for a script, `<workflow>-<step>.bats` for a step
  body, which is what `run_step` takes.
- Each stub answers from its own variables: `tests/stubs/gh` from
  `$GH_STUB_INFO` (the upstream body), `$GH_STUB_STATUS` (200, 404 or a 401),
  `$GH_STUB_OPEN_PRS`, `$GH_STUB_OPEN_PR_URL` and `$GH_STUB_PENDING_INFO`;
  `tests/stubs/curl` logs to `$CURL_STUB_LOG` and serves
  `$CURL_STUB_NEWRELEASESIO_PROJECTS`; `tests/stubs/wget` logs to `$WGET_STUB_LOG`,
  serves `$WGET_STUB_PAYLOAD` and fails on `$WGET_STUB_FAIL`; and
  `tests/stubs/nvchecker` writes `$NVCHECKER_STUB_VER` into the config's newver, or
  `$NVCHECKER_STUB_VER_<SOURCE>` when the config's source has one - `_GIT`, `_REGEX`.
- `actionlint`, `shfmt -d .` and `shellcheck --severity=warning` over
  `shfmt -f .` are what `lint.yml` runs; all three are worth running before
  pushing.
- What the tests cannot reach: expressions, `if:` conditions, matrices, `needs`,
  secret scopes, and `create-pull-request`'s handling of deletions. Those need a
  real run.

## Traps that have already bitten

Shell:

- `local v="$(failing)"` and `export v="$(failing)"` take their status from `local` or
  `export`, not from the command, so `set -e` does not fire and the failure slips by
  (shellcheck's SC2155). A plain `v="$(failing)"` does carry it. Every fallible call
  here carries its own `|| die` regardless, which names what failed.
- A variable set inside `$( ... )` is lost; only stdout comes back. `mapfile` in
  a pipeline fills an array in a subshell that dies with it - use `< <( ... )`.
- `${arr[@]}` on an unset array is nothing under `set -u` (bash 4.4+), so a loop
  over an unset array silently does nothing.
- `printf '%s\n' "${arr[@]}"` prints one empty line for an empty array.
- `$( ... )` strips trailing newlines, `sort` adds one, `split` on it yields an
  empty last element. jq's `-s` keeps the newline; `splits("\n")` shows it.
- `GIT_AUTHOR_*` / `GIT_COMMITTER_*` override any `-c user.name`, which is why the
  tests export no identity: submit-submit asserts the author comes from the `.info`.
- `rsync -a` skips a file whose size and mtime match, even when the content
  differs; `--checksum` is what makes it compare. `cp -a` never skips.
- `git` prefers environment over config, and a global config that signs commits asks
  for the key: this machine's is on a YubiKey, so fixture commits would prompt for a
  PIN. The tests move `HOME` and `XDG_CONFIG_HOME` off the real ones, which also hides
  `~/.ssh/config` and `~/.netrc` from the steps.

GitHub Actions:

- An output that is never written reads as `""`, not `"[]"`, and `fromJson("")`
  fails the run at job start-up with no failing job to look at.
- `secrets.GITHUB_TOKEN` is not in the environment unless `env:` puts it there;
  `gh` reads `GH_TOKEN` first, then `GITHUB_TOKEN`. Here the minted token is the
  default and the PAT is prefixed onto calls that write to another repository.
- A job that skips because `needs` failed looks like success in the run list;
  `!cancelled()` is how a dependent job runs anyway.

Data:

- `jq -r` pretty-prints, so counting output lines is not counting objects.
- `info_get` reads a quoted `KEY="value"`, joining a value continued over lines the
  way the shell does - the backslash and newline go, the indentation stays, so the
  value carries runs of spaces. An unquoted or space-padded `VERSION=` reads as
  empty, which must be an error, not "absent".
- `git diff --diff-filter=M` for submissions: an added `.info` is a new baseline,
  not a submission (the first push of `sbo/` adds every package at once).
