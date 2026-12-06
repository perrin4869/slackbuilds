#!/bin/bash
# Resolve the latest upstream version of a tracked package and print it.
# POLL=1 packages are scraped with nvchecker's regex source; otherwise the
# SOURCE host picks the nvchecker source (github, or gitea for codeberg.org).
#
# Usage: scripts/resolve-version.sh <prgnam>

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

prgnam="${1:?usage: $0 <prgnam>}"
conf="$PACKAGES_DIR/${prgnam}.conf"
[ -f "$conf" ] || die "no such package: $prgnam"
load_package_conf "$conf"

if [ "$POLL" = 1 ]; then
    "$SCRIPT_DIR/nvchecker-version.sh" regex "$NVCHECKER_URL" "$NVCHECKER_REGEX"
    exit 0
fi

case "$SOURCE" in
    https://github.com/*)
        "$SCRIPT_DIR/nvchecker-version.sh" scm github "${SOURCE#https://github.com/}" "$TAG_REGEX"
        ;;
    https://codeberg.org/*)
        "$SCRIPT_DIR/nvchecker-version.sh" scm gitea "${SOURCE#https://codeberg.org/}" "$TAG_REGEX" codeberg.org
        ;;
    *)
        die "$PRGNAM: no resolver for SOURCE=$SOURCE (not github.com/codeberg.org, and POLL isn't set)"
        ;;
esac
