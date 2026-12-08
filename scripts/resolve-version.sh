#!/bin/bash
# Resolve a package's latest version and print it. The source URL's host
# decides how: github and codeberg have a tag API (nvchecker's github/gitea
# sources), anything else is scraped with its regex source.
#
# Usage: scripts/resolve-version.sh <source> <tag-regex> <nvchecker-url> <nvchecker-regex>
#
#   the nvchecker arguments are only used when the host has no tag API

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

usage="usage: $0 <source> <tag-regex> <nvchecker-url> <nvchecker-regex>"
source="${1:?$usage}"
tag_regex="${2-}"
nvchecker_url="${3-}"
nvchecker_regex="${4-}"

case "$source" in
    https://github.com/*)
        "$SCRIPT_DIR/nvchecker-version.sh" scm github "${source#https://github.com/}" "$tag_regex"
        ;;
    https://codeberg.org/*)
        "$SCRIPT_DIR/nvchecker-version.sh" scm gitea "${source#https://codeberg.org/}" "$tag_regex" codeberg.org
        ;;
    *)
        "$SCRIPT_DIR/nvchecker-version.sh" regex "$nvchecker_url" "$nvchecker_regex"
        ;;
esac
