#!/bin/bash
# Write <prgnam>.info and <prgnam>.SlackBuild for <version> into <out_dir>,
# derived from <upstream_checkout_dir> (a SlackBuildsOrg/slackbuilds
# checkout), never from this repo's copy.
#
# Usage: scripts/regenerate-package.sh <prgnam> <version> <upstream_checkout_dir> <out_dir>

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

usage="usage: $0 <prgnam> <version> <upstream_checkout_dir> <out_dir>"
prgnam="${1:?$usage}"
version="${2:?$usage}"
upstream_dir="${3:?$usage}"
out_dir="${4:?$usage}"

conf="$CONFS_DIR/${prgnam}.conf"
[ -f "$conf" ] || die "no such package config: $conf"
load_package_conf "$conf"
[ "$prgnam" = "$PRGNAM" ] || die "$conf declares PRGNAM=$PRGNAM"

src_pkg_dir="${upstream_dir}/${CATEGORY}/${PRGNAM}"
[ -f "$src_pkg_dir/${PRGNAM}.info" ] || die "missing ${PRGNAM}.info in $src_pkg_dir"
[ -f "$src_pkg_dir/${PRGNAM}.SlackBuild" ] || die "missing ${PRGNAM}.SlackBuild in $src_pkg_dir"

mkdir -p "$out_dir"

# Upstream's SlackBuild verbatim apart from VERSION and BUILD.
sed -E \
    -e "s/^(VERSION=\\\$\\{VERSION:-)[^}]*(\\})/\\1${version}\\2/" \
    -e 's/^(BUILD=\$\{BUILD:-)[^}]*(\})/\11\2/' \
    "$src_pkg_dir/${PRGNAM}.SlackBuild" > "$out_dir/${PRGNAM}.SlackBuild"

if ! grep -qxF "VERSION=\${VERSION:-${version}}" "$out_dir/${PRGNAM}.SlackBuild"; then
    die "$PRGNAM: couldn't rewrite the VERSION=\${VERSION:-...} line in ${PRGNAM}.SlackBuild"
fi

# A version bump starts a new build, so the line has to have been reset: a
# SlackBuild writing BUILD=2 outright would otherwise ship the old number.
if ! grep -qxF "BUILD=\${BUILD:-1}" "$out_dir/${PRGNAM}.SlackBuild"; then
    die "$PRGNAM: couldn't reset BUILD to 1 in ${PRGNAM}.SlackBuild"
fi

url="${DOWNLOAD_URL//%VERSION%/$version}"
# Without the placeholder every version downloads the same tarball, and the new
# VERSION would be written over the old one's DOWNLOAD and MD5SUM.
[ "$url" != "$DOWNLOAD_URL" ] || die "$PRGNAM: DOWNLOAD_URL has no %VERSION% in it"

# The keys this script owns: VERSION, plus whichever download and md5 pairs the
# strategy works out. Everything else upstream wrote is carried over below.
case "$STRATEGY" in
    tarball)
        log "downloading $url"
        md5="$(wget -q -O - "$url" | md5sum | cut -d' ' -f1)" || die "$PRGNAM: failed to download $url"

        if [ "$X86_64_ONLY" = 1 ]; then
            downloads="$(printf 'DOWNLOAD="UNSUPPORTED"\nMD5SUM=""\nDOWNLOAD_x86_64="%s"\nMD5SUM_x86_64="%s"' \
                "$url" "$md5")"
        else
            downloads="$(printf 'DOWNLOAD="%s"\nMD5SUM="%s"\nDOWNLOAD_x86_64=""\nMD5SUM_x86_64=""' \
                "$url" "$md5")"
        fi
        ;;

    rust)
        workdir="$(mktemp -d)"
        trap 'rm -rf "$workdir"' EXIT
        downloads="$(
            cd "$workdir" || die "$PRGNAM: could not enter $workdir"
            URL="$url" X86_64_ONLY="$X86_64_ONLY" bash "$SCRIPT_DIR/rust-info.sh"
        )"
        ;;

    *)
        die "$PRGNAM: unknown STRATEGY=$STRATEGY"
        ;;
esac

# Upstream's .info verbatim apart from the keys above, the same treatment the
# SlackBuild gets, so a key SBo adds later is carried over.
# The fragment goes in through the environment, which does not eat backslashes.
INFO_FRAGMENT="VERSION=\"$version\"
$downloads" awk '
    BEGIN {
        count = split(ENVIRON["INFO_FRAGMENT"], lines, "\n")
        for (i = 1; i <= count; i++) {
            if (open != "") {
                new[open] = new[open] "\n" lines[i]
                if (lines[i] !~ /\\$/) open = ""
                continue
            }
            if (match(lines[i], /^[A-Za-z0-9_]+="/)) {
                wanted[++wanted_count] = substr(lines[i], 1, RLENGTH - 2)
                new[wanted[wanted_count]] = lines[i]
                if (lines[i] ~ /\\$/) open = wanted[wanted_count]
            }
        }
    }
    skipping != "" { if ($0 !~ /\\$/) skipping = ""; next }
    match($0, /^[A-Za-z0-9_]+="/) {
        key = substr($0, 1, RLENGTH - 2)
        if (key in new) {
            print new[key]
            used[key] = 1
            if ($0 ~ /\\$/) skipping = key
            next
        }
    }
    { print }
    END {
        for (i = 1; i <= wanted_count; i++)
            if (!(wanted[i] in used)) { print "missing in .info: " wanted[i] > "/dev/stderr"; exit 3 }
    }
' "$src_pkg_dir/${PRGNAM}.info" > "$out_dir/${PRGNAM}.info" ||
    die "$PRGNAM: couldn't rewrite ${PRGNAM}.info from the generated fragment"

grep -qF "VERSION=\"$version\"" "$out_dir/${PRGNAM}.info" ||
    die "$PRGNAM: couldn't rewrite VERSION in ${PRGNAM}.info"

log "generated $out_dir/${PRGNAM}.info and $out_dir/${PRGNAM}.SlackBuild"
