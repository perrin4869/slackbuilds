#!/bin/bash
# Resolve a package's latest version and print it. Setting NVCHECKER_REGEX
# scrapes a page (nvchecker's regex source); otherwise the source URL's host
# decides how its tags are read: github and codeberg through their API, any
# other host through git ls-remote.
#
# Usage: scripts/resolve-version.sh <source> <tag-regex> <nvchecker-regex>

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

usage="usage: $0 <source> <tag-regex> <nvchecker-regex>"
source="${1:?$usage}"
tag_regex="${2-}"
nvchecker_regex="${3-}"

if [ -n "$nvchecker_regex" ]; then
    "$SCRIPT_DIR/nvchecker-version.sh" regex "$source" "$nvchecker_regex"
elif needs_polling "$source"; then
    "$SCRIPT_DIR/nvchecker-version.sh" git "$source" "$tag_regex"
else
    provider="$(provider_of "$source")"
    [ -n "$provider" ] || die "no tag API resolver for SOURCE=$source"
    "$SCRIPT_DIR/nvchecker-version.sh" scm "$provider" "${source#"$(host_of "$provider")"/}" "$tag_regex"
fi
