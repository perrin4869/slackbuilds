#!/bin/bash
# Lint, build and lint-check one package inside the check image. check.yml
# mounts this file, the upstream tree at /var/lib/sbopkg/local/local and an
# /output directory, and sets CATEGORY and PRGNAM.
#
# Run it as a login shell (bash -l) so /etc/profile.d is applied; the
# google-go-lang image needs its go.sh.

set -euo pipefail

# Build from the mounted tree (the "local" repo slot, see check.yml).
sed -i 's/^REPO_BRANCH=.*/REPO_BRANCH=local/;s/^REPO_NAME=.*/REPO_NAME=local/' /etc/sbopkg/sbopkg.conf
cd /var/lib/sbopkg/local/local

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
sbopkg -B -e stop -k -i "$BUILD_TARGET"

pkg="$(ls "/tmp/${PRGNAM}"-*.tgz | head -1)"
sbopkglint "$pkg"
cp "$pkg" /output/
