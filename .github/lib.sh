#!/bin/bash
# Helpers for the workflow steps: everything here exists because of how GitHub
# Actions works (the step summary, the strategy matrix handed to
# update-pr.yml). scripts/lib.sh stays free of that.

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/../scripts/lib.sh"

# The fork submissions are pushed to: the SBO_FORK repository variable. Not a
# secret, so a variable keeps it visible in the settings; there is no default,
# since guessing which fork to push to is worse than saying it is not set.
sbo_fork() {
    [ -n "${SBO_FORK:-}" ] || die "SBO_FORK is not set - see the Secrets section in README"
    printf '%s\n' "$SBO_FORK"
}

# Start a summary table; rows follow with summary_row.
summary_header() {
    printf '## %s\n\n| status | package | detail |\n|---|---|---|\n' "${1:?title required}"
}

# Append one row to the step summary.
# Usage: summary_row <prgnam> <status> <detail>
summary_row() {
    printf '| %s | %s | %s |\n' "$2" "$1" "$3"
}

# One entry for the update-pr matrix.
# Usage: matrix_entry <prgnam> <category> <version>
matrix_entry() {
    jq -nc --arg prgnam "${1:?prgnam required}" --arg category "${2:?category required}" \
        --arg version "${3:?version required}" \
        '{prgnam: $prgnam, category: $category, version: $version}'
}

# Record the upstream commit a package was generated from, in its conf, so
# submit.yml can tell whether upstream touched it since. Replaces an existing
# BASE_COMMIT or appends one.
# Usage: record_base_commit <prgnam>
record_base_commit() {
    local base conf
    base="$(git -C upstream rev-parse HEAD)"
    conf="packages/${1:?prgnam required}.conf"
    if grep -q '^BASE_COMMIT=' "$conf"; then
        sed -i "s|^BASE_COMMIT=.*|BASE_COMMIT=${base}|" "$conf"
    else
        printf '%s\n' "# Upstream commit this package was last generated from." \
            "BASE_COMMIT=${base}" >> "$conf"
    fi
}
