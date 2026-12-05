#!/bin/bash
# Shared helpers, sourced by the workflow steps and the other scripts here.
# "Upstream" always means SlackBuildsOrg/slackbuilds@master, fetched fresh.

set -euo pipefail

UPSTREAM_OWNER="SlackBuildsOrg"
UPSTREAM_REPO="slackbuilds"
UPSTREAM_REF="master"

SCRIPT_DIR="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
# shellcheck disable=SC2034 # read by the scripts that source this file
PACKAGES_DIR="$REPO_ROOT/packages"
SBO_DIR="$REPO_ROOT/sbo"
# Where a run records its verdicts for the summary step.
RUN_DIR="${RUNNER_TEMP:-/tmp}/slackbuilds-run"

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

# Decide what to do about a candidate version for the loaded package and print
# the verdict: NEEDS_UPDATE, UP_TO_DATE, FROZEN or UNRESOLVED. Diagnostics go
# to stderr; caller state is recorded with record_result.
check_result() {
    local latest="$1" tracked upstream pending repo branch open
    tracked="$(info_get "$SBO_DIR/${CATEGORY}/${PRGNAM}/${PRGNAM}.info" VERSION 2> /dev/null || true)"

    if [ "$FROZEN" = 1 ]; then
        if [ -n "$latest" ] && version_gt "$latest" "$tracked"; then
            log "info: $PRGNAM: frozen, $latest is out (${FROZEN_REASON:-frozen})"
        fi
        printf 'FROZEN\n'
        return
    fi

    if [ -z "$latest" ]; then
        printf 'UNRESOLVED\n'
        return
    fi

    upstream="$(upstream_version "$CATEGORY" "$PRGNAM")"
    if [ -z "$upstream" ]; then
        log "warn: $PRGNAM: not found at ${CATEGORY}/${PRGNAM} upstream (moved/renamed?)"
        upstream="$tracked"
    fi

    if ! version_gt "$latest" "$upstream" || ! version_gt "$latest" "$tracked"; then
        printf 'UP_TO_DATE\n'
        return
    fi

    # VERSION on this package's open update PR, or nothing if there is none.
    repo="${GITHUB_REPOSITORY:-$(cd "$REPO_ROOT" && gh repo view --json nameWithOwner -q .nameWithOwner)}"
    branch="update/${PRGNAM}"
    open="$(gh pr list --repo "$repo" --state open --head "$branch" --json number --jq length 2> /dev/null || echo 0)"
    if [ "$open" -gt 0 ]; then
        pending="$(gh api "repos/${repo}/contents/sbo/${CATEGORY}/${PRGNAM}/${PRGNAM}.info?ref=${branch}" \
            -H 'Accept: application/vnd.github.raw' 2> /dev/null | info_get - VERSION || true)"
        if [ -n "$pending" ] && ! version_gt "$latest" "$pending"; then
            log "info: $PRGNAM: open PR already has $pending"
            printf 'UP_TO_DATE\n'
            return
        fi
    fi

    printf 'NEEDS_UPDATE\n'
}

# What check_result decided, for the summary step to read back:
# $RUN_DIR/<prgnam>.json = {status, version (the candidate, if any)}.
record_result() {
    local prgnam="${1:?prgnam required}" status="${2:?status required}" version="${3:-}"
    mkdir -p "$RUN_DIR"
    jq -nc --arg status "$status" --arg version "$version" \
        '{status: $status, version: $version}' > "$RUN_DIR/${prgnam}.json"
}

reset_run() {
    rm -rf "$RUN_DIR"
    mkdir -p "$RUN_DIR"
}

# Markdown table of this run's verdicts. Only the status and the candidate
# version come from the run; the category, the tracked version and a frozen
# reason are read from the package conf and its .info here. A package whose
# conf does not load (an UNRESOLVED one) still gets a row.
render_summary() {
    local title="${1:?title required}" f prgnam status candidate detail
    printf '## %s\n\n| status | package | detail |\n|---|---|---|\n' "$title"
    for f in "$RUN_DIR"/*.json; do
        [ -e "$f" ] || continue
        prgnam="$(basename "$f" .json)"
        status="$(jq -r .status "$f")"
        candidate="$(jq -r '.version // ""' "$f")"
        detail="$(
            load_package_conf "$PACKAGES_DIR/${prgnam}.conf"
            tracked="$(info_get "$SBO_DIR/${CATEGORY}/${PRGNAM}/${PRGNAM}.info" VERSION 2> /dev/null || true)"
            case "$status" in
                NEEDS_UPDATE) printf '%s → %s' "$CATEGORY" "$candidate" ;;
                FROZEN) printf '%s %s - %s' "$CATEGORY" "$tracked" "${FROZEN_REASON:-frozen}" ;;
                *) printf '%s %s' "$CATEGORY" "$tracked" ;;
            esac
        )" 2> /dev/null || detail="(no package conf)"
        printf '| %s | %s | %s |\n' "$status" "$prgnam" "$detail"
    done
}

# Matrix JSON for the packages this run marked NEEDS_UPDATE.
needs_update_matrix() {
    local f prgnam obj out=""
    for f in "$RUN_DIR"/*.json; do
        [ -e "$f" ] || continue
        prgnam="$(basename "$f" .json)"
        [ "$(jq -r .status "$f")" = NEEDS_UPDATE ] || continue
        obj="$(
            load_package_conf "$PACKAGES_DIR/${prgnam}.conf"
            jq -nc --arg prgnam "$prgnam" --arg category "$CATEGORY" \
                --arg version "$(jq -r '.version // ""' "$f")" \
                '{prgnam: $prgnam, category: $category, version: $version}'
        )" || {
            log "warn: $prgnam: cannot read its conf, left out of the matrix"
            continue
        }
        out+="$obj"$'\n'
    done
    printf '%s' "$out" | jq -sc .
}
