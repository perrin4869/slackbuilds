#!/bin/bash
# Install sbo-maintainer-tools (sbolint, sbopkglint) from the active repo at
# container boot, then run the container command. Not baked into the image
# layers so the lint tools track SBo instead of an image snapshot.

set -euo pipefail

sbopkg -B -e stop -i sbo-maintainer-tools
# sbopkg exits 0 even when the build fails, so check the tool actually landed.
command -v sbolint > /dev/null || {
    printf 'error: sbopkg did not install sbolint\n' >&2
    exit 1
}
exec "$@"
