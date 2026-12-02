#!/bin/bash
# Lint, build and lint-check one package of an SBo-style tree with sbolint,
# sbopkg and sbopkglint.
#
# Expects the tree root as the working directory and as sbopkg's active
# repository (REPO_NAME/REPO_BRANCH, see sbopkg.conf), CATEGORY and PRGNAM
# set, and an /output directory, where the built package is copied.
#
# Run it as a login shell (bash -l) so /etc/profile.d is applied; toolchain
# packages such as google-go-lang set up their environment there.

set -euo pipefail

# sbolint and sbopkglint come from sbo-maintainer-tools; install the current
# version from the mounted tree each run, instead of one baked into the image.
sbopkg -B -e stop -i sbo-maintainer-tools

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

# -k skips dependencies that are already installed.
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
