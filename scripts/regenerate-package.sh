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

case "$STRATEGY" in
    tarball)
        log "downloading $url"
        md5="$(wget -q -O - "$url" | md5sum | cut -d' ' -f1)" || die "$PRGNAM: failed to download $url"

        if [ "$X86_64_ONLY" = 1 ]; then
            plain_download=UNSUPPORTED plain_md5=""
            x86_download="$url" x86_md5="$md5"
        else
            plain_download="$url" plain_md5="$md5"
            x86_download="" x86_md5=""
        fi

        # Upstream's .info verbatim apart from the keys this script owns - the same
        # treatment the SlackBuild gets - so a key SBo adds later is carried over
        # instead of dropped. A value may run over lines with a trailing backslash,
        # and then the whole block goes, not just its first line.
        awk -v version="$version" -v down="$plain_download" -v sums="$plain_md5" \
            -v down_x86="$x86_download" -v sums_x86="$x86_md5" '
            BEGIN {
                new["VERSION"] = version
                new["DOWNLOAD"] = down
                new["MD5SUM"] = sums
                new["DOWNLOAD_x86_64"] = down_x86
                new["MD5SUM_x86_64"] = sums_x86
            }
            skipping { if ($0 !~ /\\$/) skipping = 0; next }
            match($0, /^[A-Za-z0-9_]+=/) {
                key = substr($0, 1, RLENGTH - 1)
                if (key in new) {
                    print key "=\"" new[key] "\""
                    if ($0 ~ /\\$/) skipping = 1
                    next
                }
            }
            { print }
        ' "$src_pkg_dir/${PRGNAM}.info" > "$out_dir/${PRGNAM}.info"

        grep -qF "VERSION=\"$version\"" "$out_dir/${PRGNAM}.info" ||
            die "$PRGNAM: couldn't rewrite VERSION in ${PRGNAM}.info"
        grep -qF "DOWNLOAD=\"$plain_download\"" "$out_dir/${PRGNAM}.info" ||
            die "$PRGNAM: couldn't rewrite DOWNLOAD in ${PRGNAM}.info"
        ;;

    rust)
        homepage="$(info_get "$src_pkg_dir/${PRGNAM}.info" HOMEPAGE)"
        requires="$(info_get "$src_pkg_dir/${PRGNAM}.info" REQUIRES)"
        maintainer="$(info_get "$src_pkg_dir/${PRGNAM}.info" MAINTAINER)"
        email="$(info_get "$src_pkg_dir/${PRGNAM}.info" EMAIL)"
        workdir="$(mktemp -d)"
        trap 'rm -rf "$workdir"' EXIT
        (
            cd "$workdir"
            PRGNAM="$PRGNAM" VERSION="$version" HOMEPAGE="$homepage" REQUIRES="$requires" \
                MAINTAINER="$maintainer" EMAIL="$email" \
                URL="$url" X86_64_ONLY="$X86_64_ONLY" \
                bash "$SCRIPT_DIR/rust-info.sh"
        )
        [ -f "$workdir/${PRGNAM}.info" ] || die "$PRGNAM: rust-info.sh did not produce ${PRGNAM}.info"
        cp "$workdir/${PRGNAM}.info" "$out_dir/${PRGNAM}.info"
        ;;

    *)
        die "$PRGNAM: unknown STRATEGY=$STRATEGY"
        ;;
esac

log "generated $out_dir/${PRGNAM}.info and $out_dir/${PRGNAM}.SlackBuild"
