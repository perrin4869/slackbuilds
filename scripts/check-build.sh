#!/bin/bash
# Lint, build and lint-check one package inside the check image. check.yml
# mounts this file, the upstream tree at /var/lib/sbopkg/local/local (also the
# working directory) and an /output directory, and sets CATEGORY and PRGNAM.
#
# Run it as a login shell (bash -l) so /etc/profile.d is applied; the
# google-go-lang image needs its go.sh.

set -euo pipefail

# Build from the mounted tree (the "local" repo slot, see check.yml).
# sbopkg.conf only sets these as defaults, so exporting them wins.
export REPO_NAME=local REPO_BRANCH=local

sbolint "${CATEGORY}/${PRGNAM}"
sqg -p "${PRGNAM}"

# With both a queue and a package named PRGNAM, sbopkg asks which one is
# meant and hangs without a tty; .sqf disambiguates. sqg only writes a queue
# when REQUIRES is non-empty.
if [ -f "/var/lib/sbopkg/queues/${PRGNAM}.sqf" ]; then
    BUILD_TARGET="${PRGNAM}.sqf"
else
    BUILD_TARGET="${PRGNAM}"
fi

# -k skips the toolchain preinstalled in CHECK_IMAGE variants.
log="$(mktemp)"
sbopkg -B -e stop -k -i "$BUILD_TARGET" 2>&1 | tee "$log"

# sbopkg exits 0 even when the build fails, so go by what it reports: a
# "Built package: <file>" line per package in the queue, dependencies first.
built="$(sed -n 's/^Built package: //p' "$log" | tail -1)"
if [ "${built%-*-*-*}" != "$PRGNAM" ]; then
    echo "error: sbopkg did not build $PRGNAM (last package built: ${built:-none})" >&2
    exit 1
fi
pkg="/tmp/$built"

sbopkglint "$pkg"
cp "$pkg" /output/
