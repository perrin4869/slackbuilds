#!/bin/bash
# Resolve a package's latest version and print it. Setting NVCHECKER_REGEX
# scrapes a page (nvchecker's regex source); otherwise the source URL's host
# decides how its tags are read: github and codeberg through their API, any
# other host through git ls-remote.
#
# Usage: scripts/resolve-version.sh <source> <tag-regex> <nvchecker-url> <nvchecker-regex>
#
#   nvchecker-url overrides the scraped page, defaulting to <source>

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

usage="usage: $0 <source> <tag-regex> <nvchecker-url> <nvchecker-regex>"
source="${1:?$usage}"
tag_regex="${2-}"
nvchecker_url="${3-}"
nvchecker_regex="${4-}"

if [ -n "$nvchecker_regex" ]; then
    "$SCRIPT_DIR/nvchecker-version.sh" regex "${nvchecker_url:-$source}" "$nvchecker_regex"
elif needs_polling "$source"; then
    "$SCRIPT_DIR/nvchecker-version.sh" git "$source" "$tag_regex"
else
    case "$source" in
        https://github.com/*)
            "$SCRIPT_DIR/nvchecker-version.sh" scm github "${source#https://github.com/}" "$tag_regex"
            ;;
        *)
            "$SCRIPT_DIR/nvchecker-version.sh" scm gitea "${source#https://codeberg.org/}" "$tag_regex" codeberg.org
            ;;
    esac
fi
