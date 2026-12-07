#!/bin/bash
# Resolve a package's latest version and print it. A POLL=1 package is scraped
# with nvchecker's regex source on the given url/regex; otherwise the source
# URL's host picks the nvchecker source (github, or gitea for codeberg.org).
#
# Usage: scripts/resolve-version.sh <poll> <source> <tag-regex> <nvchecker-url> <nvchecker-regex>
#
#   poll             the package conf's POLL flag (1 or 0); when 0 the two
#                    nvchecker arguments are unused and may be empty

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

usage="usage: $0 <poll> <source> <tag-regex> <nvchecker-url> <nvchecker-regex>"
poll="${1:?$usage}"
source="${2:?$usage}"
tag_regex="${3-}"
nvchecker_url="${4-}"
nvchecker_regex="${5-}"

if [ "$poll" = 1 ]; then
    "$SCRIPT_DIR/nvchecker-version.sh" regex "$nvchecker_url" "$nvchecker_regex"
    exit 0
fi

case "$source" in
    https://github.com/*)
        "$SCRIPT_DIR/nvchecker-version.sh" scm github "${source#https://github.com/}" "$tag_regex"
        ;;
    https://codeberg.org/*)
        "$SCRIPT_DIR/nvchecker-version.sh" scm gitea "${source#https://codeberg.org/}" "$tag_regex" codeberg.org
        ;;
    *)
        die "no resolver for SOURCE=$source (not github.com/codeberg.org, and POLL isn't set)"
        ;;
esac
