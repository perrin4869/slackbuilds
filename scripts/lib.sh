#!/bin/bash
# Shared helpers, sourced by the workflow steps and the other scripts here.
# "Upstream" always means SlackBuildsOrg/slackbuilds@master, fetched fresh.

set -euo pipefail

UPSTREAM="SlackBuildsOrg/slackbuilds"
UPSTREAM_REF="master"

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
# shellcheck disable=SC2034 # these are read by the scripts that source this file
PACKAGES_DIR="$REPO_ROOT/packages"
# shellcheck disable=SC2034
SBO_DIR="$REPO_ROOT/sbo"

log() { printf '%s\n' "$*" >&2; }
die() {
    log "error: $*"
    exit 1
}

# --- package config -----------------------------------------------------

# Reset first so one package's fields don't leak into the next.
load_package_conf() {
    local conf="$1"
    # shellcheck disable=SC2034 # some fields are read by the caller (CHECK_IMAGE)
    CATEGORY='' PRGNAM='' SOURCE='' TAG_REGEX='' NVCHECKER_REGEX='' \
        STRATEGY=tarball DOWNLOAD_URL='' X86_64_ONLY=0 FROZEN=0 FROZEN_REASON='' \
        CHECK_IMAGE='' BASE_COMMIT=''
    # shellcheck disable=SC1090
    source "$conf"
    [ -n "$PRGNAM" ] || die "$conf: PRGNAM not set"
    [ -n "$CATEGORY" ] || die "$conf: CATEGORY not set"
    [ -n "$SOURCE" ] || die "$conf: SOURCE not set"
    # NVCHECKER_REGEX switches the package to scraping a page; without it the
    # version comes from a tag list (a host API, or the repository's own tags),
    # so TAG_REGEX is what is needed.
    [ -n "$TAG_REGEX" ] || [ -n "$NVCHECKER_REGEX" ] || die "$conf: neither TAG_REGEX nor NVCHECKER_REGEX set"
}

check_image() {
    local owner="${1:?owner required}"
    printf '%s' "ghcr.io/${owner}/slackbuilds${CHECK_IMAGE:+-$CHECK_IMAGE}:15.0"
}

# --- .info parsing --------------------------------------------------

# Single-line KEY="value" only; continuation lines of multi-line
# DOWNLOAD/MD5SUM end in a backslash and don't match.
info_get() {
    local file="$1" key="$2"
    sed -n "s/^${key}=\"\\(.*\\)\"\$/\\1/p" "$file" | head -1
}

version_gt() {
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

# --- upstream fetch -------------------------------------------------

# VERSION of a package upstream, or nothing if it isn't there. Any other API
# failure (rate limit, bad token, network) dies instead of reading as absent.
# Usage: upstream_version <category> <prgnam>
upstream_version() {
    local category="$1" prgnam="$2" body
    if body="$(gh api "repos/${UPSTREAM}/contents/${category}/${prgnam}/${prgnam}.info?ref=${UPSTREAM_REF}" \
        -H 'Accept: application/vnd.github.raw' 2>&1)"; then
        printf '%s\n' "$body" | info_get - VERSION
        return 0
    fi
    case "$body" in
        *"Not Found (HTTP 404)"*) return 0 ;;
        *) die "gh api could not read ${category}/${prgnam} upstream: ${body//$'\n'/ }" ;;
    esac
}

# --- version resolution ---------------------------------------------

# Capture group 1 of <tag> matched by <regex>; nothing if it doesn't match,
# and nothing if the regex has no group. bash's own matching, so the regex is
# never re-quoted into a sed expression (where a "/" or no group would break).
extract_version() {
    local tag="$1" regex="$2"
    [[ "$tag" =~ $regex ]] || return 0
    printf '%s\n' "${BASH_REMATCH[1]:-}"
}

# --- detection --------------------------------------------------------

# True when the host has no tag API to watch, i.e. the package needs the
# weekly scan.
# Usage: needs_polling <source-url>
needs_polling() {
    local url="${1:?source url required}"
    case "$url" in
        https://github.com/* | https://codeberg.org/*) return 1 ;;
        *) return 0 ;;
    esac
}
