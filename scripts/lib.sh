#!/bin/bash
# Shared helpers, sourced by the workflow steps and the other scripts here.
# "Upstream" always means SlackBuildsOrg/slackbuilds@master, fetched fresh.

set -euo pipefail

UPSTREAM_OWNER="SlackBuildsOrg"
UPSTREAM_REPO="slackbuilds"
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
    CATEGORY='' PRGNAM='' SOURCE='' TAG_REGEX='' POLL=0 NVCHECKER_URL='' NVCHECKER_REGEX='' \
        STRATEGY=tarball DOWNLOAD_URL='' X86_64_ONLY=0 FROZEN=0 FROZEN_REASON='' \
        CHECK_IMAGE=''
    # shellcheck disable=SC1090
    source "$conf"
    [ -n "$PRGNAM" ] || die "$conf: PRGNAM not set"
    [ -n "$CATEGORY" ] || die "$conf: CATEGORY not set"
    [ -n "$SOURCE" ] || die "$conf: SOURCE not set"
    if [ "$POLL" = 1 ]; then
        [ -n "$NVCHECKER_URL" ] || die "$conf: POLL=1 but NVCHECKER_URL not set"
        [ -n "$NVCHECKER_REGEX" ] || die "$conf: POLL=1 but NVCHECKER_REGEX not set"
    else
        [ -n "$TAG_REGEX" ] || die "$conf: TAG_REGEX not set"
    fi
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

# VERSION of a package upstream, or nothing if it isn't there.
# Usage: upstream_version <category> <prgnam>
upstream_version() {
    local category="$1" prgnam="$2"
    gh api "repos/${UPSTREAM_OWNER}/${UPSTREAM_REPO}/contents/${category}/${prgnam}/${prgnam}.info?ref=${UPSTREAM_REF}" \
        -H 'Accept: application/vnd.github.raw' 2> /dev/null | info_get - VERSION || true
}

# --- version resolution ---------------------------------------------

# Capture group 1 of <tag> matched by <regex>; nothing if it doesn't match.
extract_version() {
    local tag="$1" regex="$2"
    printf '%s' "$tag" | grep -E "$regex" | sed -E "s/$regex/\\1/" || true
}

# --- detection --------------------------------------------------------

# Start a summary table; rows follow with summary_row.
summary_header() {
    printf '## %s\n\n| status | package | detail |\n|---|---|---|\n' "${1:?title required}"
}

# Append one row to the step summary.
# Usage: summary_row <prgnam> <status> <detail>
summary_row() {
    printf '| %s | %s | %s |\n' "$2" "$1" "$3"
}

# One entry for the open-update-prs matrix.
# Usage: matrix_entry <prgnam> <category> <version>
matrix_entry() {
    jq -nc --arg prgnam "${1:?prgnam required}" --arg category "${2:?category required}" \
        --arg version "${3:?version required}" \
        '{prgnam: $prgnam, category: $category, version: $version}'
}
