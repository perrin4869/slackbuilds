#!/bin/bash
# Materialize a checkout of SlackBuildsOrg/slackbuilds at <dir>: a shallow
# clone if nothing is there, otherwise fetch and check out the current tip, so
# a directory kept between runs (update-package.sh's cache) is reused.
#
# Usage: scripts/upstream-checkout.sh <dir>

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

dir="${1:?usage: $0 <dir>}"

if [ -d "$dir/.git" ]; then
    log "updating ${UPSTREAM_OWNER}/${UPSTREAM_REPO} in $dir"
    git -C "$dir" fetch --quiet --depth 1 origin "$UPSTREAM_REF"
    git -C "$dir" checkout --quiet --detach FETCH_HEAD
else
    log "cloning ${UPSTREAM_OWNER}/${UPSTREAM_REPO}@${UPSTREAM_REF} into $dir"
    mkdir -p "$(dirname "$dir")"
    git clone --quiet --depth 1 --branch "$UPSTREAM_REF" \
        "https://github.com/${UPSTREAM_OWNER}/${UPSTREAM_REPO}.git" "$dir"
fi
