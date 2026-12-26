#!/bin/bash
# Run nvchecker for one source and print the version it resolves.
#
# Usage: scripts/nvchecker-version.sh scm <provider> <repo> <regex>
#        scripts/nvchecker-version.sh git <url> <regex>
#        scripts/nvchecker-version.sh regex <url> <regex>
#
# scm takes a provider (github or codeberg) and knows which nvchecker source
# and host that means. git reads the repository's own tags (git ls-remote) for
# hosts with no API.
# nvchecker's include_regex only filters whole tags, so scm and git also
# extract capture group 1 of the matched tag. The github token, if any, is
# read from GH_TOKEN.

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

usage="usage: $0 scm <provider> <repo> <regex> | git <url> <regex> | regex <url> <regex>"
mode="${1:?$usage}"
workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT
config="$workdir/config.toml"

case "$mode" in
    regex)
        url="${2:?url}" regex="${3:?regex}"
        cat > "$config" << EOF
[__config__]
oldver = "$workdir/old.json"
newver = "$workdir/new.json"

[pkg]
source = "regex"
url = '''$url'''
regex = '''$regex'''
EOF
        ;;
    git)
        url="${2:?url}" regex="${3:?regex}"
        cat > "$config" << EOF
[__config__]
oldver = "$workdir/old.json"
newver = "$workdir/new.json"

[pkg]
source = "git"
git = '''$url'''
include_regex = '''$regex'''
EOF
        ;;
    scm)
        provider="${2:?provider}" repo="${3:?repo}" regex="${4:?regex}"
        case "$provider" in
            github) kind=github host="" ;;
            # Codeberg runs gitea, so its tags are read through that source
            # with the host named explicitly.
            codeberg) kind=gitea host=codeberg.org ;;
            *) die "unknown provider: $provider" ;;
        esac
        cat > "$config" << EOF
[__config__]
oldver = "$workdir/old.json"
newver = "$workdir/new.json"

[pkg]
source = "$kind"
$kind = '''$repo'''
use_max_tag = true
include_regex = '''$regex'''
EOF
        [ -z "$host" ] || printf 'host = "%s"\n' "$host" >> "$config"
        [ "$kind" != github ] || [ -z "${GH_TOKEN:-}" ] || printf 'token = "%s"\n' "$GH_TOKEN" >> "$config"
        ;;
    *)
        die "unknown mode: $mode ($usage)"
        ;;
esac

# The oldver/newver keys are load-bearing (nvchecker writes a version file only
# when both are set); the file oldver points at is not - a missing one reads as
# {}, and its only consumer is the verbose old -> new diff, which we never ask
# for. Seeded so the workdir isn't a special case.
echo '{}' > "$workdir/old.json"
nvchecker -l warning -c "$config" >&2 || die "$mode: nvchecker failed"
[ -f "$workdir/new.json" ] || die "$mode: nvchecker wrote no version file"
raw="$(jq -r '.data.pkg.version // empty' "$workdir/new.json")" || die "$mode: unreadable version file"
# Not just empty: whitespace-only would print, survive the caller's own
# emptiness test, and be compared as if it were a version.
[[ "$raw" == *[![:space:]]* ]] || die "$mode: no version resolved"

# include_regex only filters tags, so scm and git need group 1 extracted here;
# the regex source returns it already.
case "$mode" in
    scm | git)
        version="$(extract_version "$raw" "$regex")"
        [ -n "$version" ] || die "$mode: '$raw' gives no capture group of $regex"
        printf '%s\n' "$version"
        ;;
    *) printf '%s\n' "$raw" ;;
esac
