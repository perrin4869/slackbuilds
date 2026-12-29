#!/bin/bash
# Shared helpers, sourced by the workflow steps and the other scripts here.
# "Upstream" always means SlackBuildsOrg/slackbuilds@master, fetched fresh.

set -euo pipefail

UPSTREAM="SlackBuildsOrg/slackbuilds"
UPSTREAM_REF="master"

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
# shellcheck disable=SC2034 # these are read by the scripts that source this file
CONFS_DIR="$REPO_ROOT/packages"
# This repo's copies of the packages, in upstream's layout: the tree an update
# PR changes and submit.yml reads.
# shellcheck disable=SC2034
PKG_TREE="$REPO_ROOT/sbo"

log() { printf '%s\n' "$*" >&2; }
die() {
    log "error: $*"
    exit 1
}

# Mirror one directory over another: every file identical, compared by checksum so a
# same-sized same-dated edit is caught, and files only in the destination deleted. The
# trailing slash makes rsync copy the contents, not the directory itself.
# Usage: mirror <src> <dst>
mirror() {
    rsync -a --checksum --delete "${1:?src required}/" "${2:?dst required}/"
}

# --- package config -----------------------------------------------------

# Reset first so one package's fields don't leak into the next.
load_package_conf() {
    local conf="$1"
    # shellcheck disable=SC2034 # some fields are read by the caller (CHECK_IMAGE)
    CATEGORY='' PRGNAM='' SOURCE='' TAG_REGEX='' NVCHECKER_REGEX='' \
        STRATEGY=tarball DOWNLOAD_URL='' FROZEN=0 FROZEN_REASON='' \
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

# KEY="value", where the value may continue over lines with a trailing backslash -
# upstream does for long REQUIRES lists. The backslash and the newline go and the
# continuation's indentation stays, as the shell does it.
info_get() { # <file> <key>
    local file="$1" key="$2"
    awk -v key="$key" '
        { line = pending $0; pending = "" }
        line ~ /\\$/ { sub(/\\$/, "", line); pending = line; next }
        index(line, key "=\"") == 1 && line ~ /"$/ {
            value = substr(line, length(key) + 3)
            sub(/"$/, "", value)
            print value
            exit
        }
    ' "$file"
}

# The build number a SlackBuild defaults to, from BUILD=${BUILD:-N}; nothing
# if the file does not use that form, since a wrong guess here means submitting
# the wrong build.
# Usage: build_of <slackbuild>
build_of() {
    local build
    # shellcheck disable=SC2016 # the ${BUILD:-} is the literal we look for
    build="$(sed -n 's/^BUILD=\${BUILD:-\([0-9][0-9]*\)}$/\1/p' "$1" | head -1)"
    [ -n "$build" ] || {
        log "no BUILD=\${BUILD:-N} line in $1"
        return 1
    }
    printf '%s\n' "$build"
}

version_gt() {
    [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]
}

# --- upstream fetch -------------------------------------------------

# VERSION of a package upstream, or nothing if it isn't there. Any other
# answer - auth, rate limit, 5xx, or a 200 that isn't a .info - dies rather
# than reading as absent. The HTTP status comes from --include, which puts it
# on stdout whether or not gh treats the response as an error.
# Usage: upstream_version <category> <prgnam>
upstream_version() {
    local category="$1" prgnam="$2" response status version
    response="$(gh api --include -H 'Accept: application/vnd.github.raw' \
        "repos/${UPSTREAM}/contents/${category}/${prgnam}/${prgnam}.info?ref=${UPSTREAM_REF}" 2> /dev/null)" || true
    status="$(printf '%s\n' "$response" | head -1 | awk '{print $2}')"
    case "$status" in
        200)
            # Headers first, then the file itself after the blank line.
            version="$(printf '%s\n' "$response" | awk 'seen; /^\r?$/{seen=1}' | info_get - VERSION)"
            [ -n "$version" ] || die "${category}/${prgnam} upstream: ${prgnam}.info has no VERSION"
            printf '%s\n' "$version"
            ;;
        404) return 0 ;;
        '') die "gh api got no response for ${category}/${prgnam} upstream" ;;
        *) die "gh api got HTTP ${status} for ${category}/${prgnam} upstream" ;;
    esac
}

# --- version resolution ---------------------------------------------

# Capture group 1 of <tag> matched by <regex>; nothing if it doesn't match, and
# nothing if the regex has no group. bash does the matching, so a "/" in the regex
# or a missing group needs no escaping.
extract_version() {
    local tag="$1" regex="$2"
    # A tag the regex does not match is one we do not track, and nothing comes back.
    [[ "$tag" =~ $regex ]] || return 0
    # A regex that matches without a group is a broken conf: returning nothing would
    # leave the package reported and never proposed.
    [ "${#BASH_REMATCH[@]}" -gt 1 ] ||
        die "TAG_REGEX '$regex' has no capture group for '$tag'"
    printf '%s\n' "${BASH_REMATCH[1]}"
}

# --- hosts with a tag API ---------------------------------------------

# The hosts whose versions can be read over an API, and what each is called
# elsewhere: newreleases.io and the webhook payloads say "provider", and
# nvchecker-version.sh turns the provider into its own source and host. Adding
# a host here is what makes it pollable, resolvable and trackable at once.
# Usage: provider_of <source-url>     github, codeberg, or nothing
#        host_of <provider>           https://github.com, ...
provider_of() {
    case "${1:?source url required}" in
        https://github.com/*) echo github ;;
        https://codeberg.org/*) echo codeberg ;;
    esac
}

host_of() {
    case "${1:?provider required}" in
        github) echo https://github.com ;;
        codeberg) echo https://codeberg.org ;;
        *)
            log "unknown provider: $1"
            return 1
            ;;
    esac
}

# --- detection --------------------------------------------------------

# True when the host has no tag API to watch, i.e. the package needs the
# weekly scan.
# Usage: needs_polling <source-url>
needs_polling() {
    [ -z "$(provider_of "$1")" ]
}
