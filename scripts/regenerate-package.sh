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

# The name of the archive format a file starts with, or nothing. A mirror that answers
# 200 with an error page would otherwise have its md5 written into the .info as if it
# were the tarball, and nothing downstream would notice.
archive_magic() { # <file>
    case "$(head -c 6 "$1" | od -An -tx1 | tr -d ' \n')" in
        1f8b*) echo gzip ;;
        fd377a585a*) echo xz ;;
        425a68*) echo bzip2 ;;
        28b52ffd*) echo zstd ;;
        04224d18*) echo lz4 ;;
        4c5a4950*) echo lzip ;;
        504b0304*) echo zip ;;
        377abcaf271c*) echo 7z ;;
        1f9d*) echo compress ;;
        *)
            # Uncompressed tar carries its signature further in.
            if [ "$(dd if="$1" bs=1 skip=257 count=5 2> /dev/null)" = ustar ]; then
                echo tar
            fi
            ;;
    esac
}

conf="$CONFS_DIR/${prgnam}.conf"
[ -f "$conf" ] || die "no such package config: $conf"
load_package_conf "$conf"
[ "$prgnam" = "$PRGNAM" ] || die "$conf declares PRGNAM=$PRGNAM"

src_pkg_dir="${upstream_dir}/${CATEGORY}/${PRGNAM}"
[ -f "$src_pkg_dir/${PRGNAM}.info" ] || die "missing ${PRGNAM}.info in $src_pkg_dir"
[ -f "$src_pkg_dir/${PRGNAM}.SlackBuild" ] || die "missing ${PRGNAM}.SlackBuild in $src_pkg_dir"

# Everything temporary this script makes, gone however it ends.
workdir=""
source=""
trap '[ -z "$workdir" ] || rm -rf "$workdir"; [ -z "$source" ] || rm -f "$source"' EXIT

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

# Which pair the tarball belongs on is upstream's .info to say: DOWNLOAD=UNSUPPORTED
# means x86-64 only, an empty DOWNLOAD_x86_64 means one tarball for both. Two
# different tarballs cannot come from one DOWNLOAD_URL, so that is refused.
plain_download="$(info_get "$src_pkg_dir/${PRGNAM}.info" DOWNLOAD)"
x86_download="$(info_get "$src_pkg_dir/${PRGNAM}.info" DOWNLOAD_x86_64)"
if [ "$plain_download" = UNSUPPORTED ]; then
    x86_64_only=1
elif [ -z "$plain_download" ]; then
    die "$PRGNAM: upstream's .info has no DOWNLOAD"
elif [ -n "$x86_download" ]; then
    die "$PRGNAM: upstream has a separate x86_64 tarball, which one DOWNLOAD_URL cannot keep"
else
    x86_64_only=0
fi

url="${DOWNLOAD_URL//%VERSION%/$version}"
# Without the placeholder every version downloads the same tarball, and the new
# VERSION would be written over the old one's DOWNLOAD and MD5SUM.
[ "$url" != "$DOWNLOAD_URL" ] || die "$PRGNAM: DOWNLOAD_URL has no %VERSION% in it"

# The keys this script owns: VERSION, plus whichever download and md5 pairs the
# strategy works out. Everything else upstream wrote is carried over below.
source="$(mktemp)"
case "$STRATEGY" in
    tarball)
        log "downloading $url"
        wget -q -O "$source" "$url" || die "$PRGNAM: failed to download $url"
        [ -s "$source" ] || die "$PRGNAM: $url downloaded nothing"
        [ -n "$(archive_magic "$source")" ] ||
            die "$PRGNAM: $url did not serve an archive"
        md5="$(md5sum "$source" | cut -d' ' -f1)"

        if [ "$x86_64_only" = 1 ]; then
            downloads="$(printf 'DOWNLOAD="UNSUPPORTED"\nMD5SUM=""\nDOWNLOAD_x86_64="%s"\nMD5SUM_x86_64="%s"' \
                "$url" "$md5")"
        else
            downloads="$(printf 'DOWNLOAD="%s"\nMD5SUM="%s"\nDOWNLOAD_x86_64=""\nMD5SUM_x86_64=""' \
                "$url" "$md5")"
        fi
        ;;

    rust)
        workdir="$(mktemp -d)"
        downloads="$(
            cd "$workdir" || die "$PRGNAM: could not enter $workdir"
            URL="$url" X86_64_ONLY="$x86_64_only" bash "$SCRIPT_DIR/rust-info.sh"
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
