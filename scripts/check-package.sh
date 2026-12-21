#!/bin/bash
# Decide what the pipeline should do about a candidate version of one package:
# prints NEEDS_UPDATE, UP_TO_DATE, PENDING, FROZEN or IMPORT. Diagnostics go to
# stderr, so stdout is only ever the verdict.
#
# PENDING means the candidate is already proposed on the package's open update
# PR: there is nothing for the pipeline to do, but it is waiting on a merge
# rather than being up to date.
#
# IMPORT means upstream carries a version this repo doesn't, and there is no
# newer release to bump to: the package's upstream copy has to be imported
# rather than regenerated. When a newer release does exist, the update covers
# both, since update-pr generates from upstream to begin with.
#
# Usage: scripts/check-package.sh <category> <prgnam> <tracked> <candidate> <frozen> [repo]
#
#   tracked    VERSION of this repo's copy of the package
#   candidate  resolved version; resolving is the caller's job, so an empty
#              one here is a bug and dies
#   frozen     the conf's FROZEN flag (1 or 0)
#   repo       owner/name holding the update/<prgnam> branches, for the open-PR
#              check; optional, and outside Actions it comes from gh

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

usage="usage: $0 <category> <prgnam> <tracked> <candidate> <frozen> [repo]"
# Missing arguments mean a malformed call, so they reprint the usage line;
# empty values mean the caller handed over nothing useful, which needs saying
# in words (bash's :? would prefix any message with the parameter index).
category="${1:?$usage}"
prgnam="${2:?$usage}"
tracked="${3-}"
latest="${4-}"
frozen="${5:?$usage}"
repo="${6-}"

[ -n "$tracked" ] || die "$prgnam: empty tracked version - check the .info"
[ -n "$latest" ] || die "$prgnam: empty candidate version - resolve it before calling"

if [ "$frozen" = 1 ]; then
    printf 'FROZEN\n'
    exit 0
fi

# No upstream copy is fatal: the package was removed or renamed there, and
# comparing against our own copy would just keep proposing bumps for something
# nobody ships any more.
upstream="$(upstream_version "$category" "$prgnam")"
[ -n "$upstream" ] || die "$prgnam: not at ${category}/${prgnam} upstream (removed or renamed?)"

if version_gt "$latest" "$upstream" && version_gt "$upstream" "$tracked"; then
    # Somebody moved the package upstream, but there is a release beyond it, so
    # the update PR - generated from upstream - carries their change too.
    log "error: $prgnam: upstream is at $upstream, this repo has $tracked; the update picks up both"
elif version_gt "$upstream" "$tracked"; then
    log "error: $prgnam: upstream is at $upstream, this repo has $tracked, and no newer release exists"
    printf 'IMPORT\n'
    exit 0
fi

if ! version_gt "$latest" "$upstream" || ! version_gt "$latest" "$tracked"; then
    printf 'UP_TO_DATE\n'
    exit 0
fi

# VERSION on this package's open update PR, or nothing if there is none. The
# repository comes from the optional argument, or from gh when that is empty;
# without either the check is skipped with a warning.
if [ -z "$repo" ]; then
    repo="$(cd "$REPO_ROOT" && gh repo view --json nameWithOwner -q .nameWithOwner 2> /dev/null || true)"
fi
if [ -n "$repo" ]; then
    branch="update/${prgnam}"
    # Both lookups are fatal on failure: assuming "no open PR" or "no pending
    # version" is how a second PR gets opened for something already proposed.
    open="$(gh pr list --repo "$repo" --state open --head "$branch" --json number --jq length)" ||
        die "$prgnam: could not list open PRs for $branch"
    if [ "$open" -gt 0 ]; then
        pending="$(gh api "repos/${repo}/contents/sbo/${category}/${prgnam}/${prgnam}.info?ref=${branch}" \
            -H 'Accept: application/vnd.github.raw')" ||
            die "$prgnam: could not read $branch's ${prgnam}.info"
        pending="$(printf '%s\n' "$pending" | info_get - VERSION)"
        if [ -n "$pending" ] && ! version_gt "$latest" "$pending"; then
            log "info: $prgnam: $latest is already proposed on $branch, which has $pending"
            printf 'PENDING\n'
            exit 0
        fi
    fi
else
    log "warn: $prgnam: cannot determine the repository, not looking for an open PR"
fi

printf 'NEEDS_UPDATE\n'
