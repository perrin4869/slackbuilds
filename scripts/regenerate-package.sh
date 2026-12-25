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

if ! grep -qF "VERSION=\${VERSION:-${version}}" "$out_dir/${PRGNAM}.SlackBuild"; then
    die "$PRGNAM: couldn't rewrite the VERSION=\${VERSION:-...} line in ${PRGNAM}.SlackBuild"
fi

# A version bump starts a new build, so the line has to have been reset: a
# SlackBuild writing BUILD=2 outright would otherwise ship the old number.
if ! grep -qF "BUILD=\${BUILD:-1}" "$out_dir/${PRGNAM}.SlackBuild"; then
    die "$PRGNAM: couldn't reset BUILD to 1 in ${PRGNAM}.SlackBuild"
fi

url="${DOWNLOAD_URL//%VERSION%/$version}"

# The keys this script owns, as an .info fragment: VERSION, plus whichever download
# and md5 pairs the strategy produces. Everything else upstream wrote is carried
# over below.
fragment="$(mktemp)"
trap 'rm -f "$fragment"' EXIT
printf 'VERSION="%s"\n' "$version" > "$fragment"

case "$STRATEGY" in
    tarball)
        log "downloading $url"
        md5="$(wget -q -O - "$url" | md5sum | cut -d' ' -f1)" || die "$PRGNAM: failed to download $url"

        if [ "$X86_64_ONLY" = 1 ]; then
            printf 'DOWNLOAD="UNSUPPORTED"\nMD5SUM=""\n' >> "$fragment"
            printf 'DOWNLOAD_x86_64="%s"\nMD5SUM_x86_64="%s"\n' "$url" "$md5" >> "$fragment"
        else
            printf 'DOWNLOAD="%s"\nMD5SUM="%s"\n' "$url" "$md5" >> "$fragment"
            printf 'DOWNLOAD_x86_64=""\nMD5SUM_x86_64=""\n' >> "$fragment"
        fi
        ;;

    rust)
        workdir="$(mktemp -d)"
        trap 'rm -rf "$workdir"; rm -f "$fragment"' EXIT
        (
            cd "$workdir" || die "$PRGNAM: could not enter $workdir"
            PRGNAM="$PRGNAM" VERSION="$version" URL="$url" X86_64_ONLY="$X86_64_ONLY" \
                bash "$SCRIPT_DIR/rust-info.sh"
        ) >> "$fragment"
        ;;

    *)
        die "$PRGNAM: unknown STRATEGY=$STRATEGY"
        ;;
esac

# Upstream's .info verbatim apart from the keys in the fragment - the same treatment
# the SlackBuild gets - so a key SBo adds later is carried over instead of dropped.
# Each owned key's block goes, however many lines its value takes.
awk '
    FNR == NR {
        if (collecting) { value[key] = value[key] "\n" $0; if ($0 !~ /\\$/) collecting = 0; next }
        if (match($0, /^[A-Za-z0-9_]+=/)) {
            key = substr($0, 1, RLENGTH - 1)
            value[key] = $0
            if ($0 ~ /\\$/) collecting = 1
        }
        next
    }
    skipping { if ($0 !~ /\\$/) skipping = 0; next }
    match($0, /^[A-Za-z0-9_]+=/) {
        key = substr($0, 1, RLENGTH - 1)
        if (key in value) {
            print value[key]
            used[key] = 1
            if ($0 ~ /\\$/) skipping = 1
            next
        }
    }
    { print }
    END { for (key in value) if (!(key in used)) { print "missing in .info: " key > "/dev/stderr"; exit 3 } }
' "$fragment" "$src_pkg_dir/${PRGNAM}.info" > "$out_dir/${PRGNAM}.info" ||
    die "$PRGNAM: couldn't rewrite ${PRGNAM}.info from the generated fragment"

grep -qF "VERSION=\"$version\"" "$out_dir/${PRGNAM}.info" ||
    die "$PRGNAM: couldn't rewrite VERSION in ${PRGNAM}.info"

log "generated $out_dir/${PRGNAM}.info and $out_dir/${PRGNAM}.SlackBuild"
