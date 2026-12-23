#!/bin/bash
# regenerate-package.sh: the two lines it rewrites, and the guards that catch it
# failing to. A wget stub stands in for the source download.

set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

setup() { # <dir> [slackbuild body]
    local dir="$1"
    mkdir -p "$dir/upstream/system/yq" "$dir/out"
    printf 'PRGNAM="yq"\nVERSION="1.0.0"\nHOMEPAGE="https://example.invalid"\nREQUIRES=""\nMAINTAINER="m"\nEMAIL="e"\nDOWNLOAD="x"\nMD5SUM="y"\n' \
        > "$dir/upstream/system/yq/yq.info"
    cat > "$dir/upstream/system/yq/yq.SlackBuild"
    # regenerate downloads the source and hashes it; a wget stub serves a known
    # payload, so the hashing is exercised without a network or a server.
    printf 'tarball payload\n' > "$dir/payload"
    sed -i 's|^DOWNLOAD_URL=.*|DOWNLOAD_URL="https://example.invalid/payload"|' "$dir/packages/yq.conf"
    export WGET_PAYLOAD="$dir/payload"
    export PATH="$STUBS:$PATH"
}

describe "a version bump rewrites VERSION and resets BUILD to 1"
dir="$(repo_copy)"
setup "$dir" << 'SB'
#!/bin/bash
VERSION=${VERSION:-1.0.0}
BUILD=${BUILD:-7}
SB
"$dir/scripts/regenerate-package.sh" yq 2.0.0 "$dir/upstream" "$dir/out" 2> /dev/null
assert_exit "$?" 0
sb="$(cat "$dir/out/yq.SlackBuild")"
info="$(cat "$dir/out/yq.info")"
assert_contains "$sb" 'VERSION=${VERSION:-2.0.0}'
assert_contains "$sb" 'BUILD=${BUILD:-1}'
assert_contains "$info" 'VERSION="2.0.0"'
assert_contains "$info" "MD5SUM=\"$(md5sum "$dir/payload" | cut -d' ' -f1)\""

describe "a SlackBuild that writes BUILD outright is refused"
dir="$(repo_copy)"
setup "$dir" << 'SB'
#!/bin/bash
VERSION=${VERSION:-1.0.0}
BUILD=7
SB
out="$("$dir/scripts/regenerate-package.sh" yq 2.0.0 "$dir/upstream" "$dir/out" 2>&1)"
st=$?
assert_exit "$st" 1
assert_contains "$out" "couldn't reset BUILD to 1"

describe "a SlackBuild without the VERSION line is refused"
dir="$(repo_copy)"
setup "$dir" << 'SB'
#!/bin/bash
VERSION=1.0.0
SB
out="$("$dir/scripts/regenerate-package.sh" yq 2.0.0 "$dir/upstream" "$dir/out" 2>&1)"
st=$?
assert_exit "$st" 1
assert_contains "$out" "couldn't rewrite the VERSION"

describe "a missing upstream package is refused"
dir="$(repo_copy)"
mkdir -p "$dir/upstream" "$dir/out"
out="$("$dir/scripts/regenerate-package.sh" yq 2.0.0 "$dir/upstream" "$dir/out" 2>&1)"
st=$?
assert_exit "$st" 1
assert_contains "$out" "missing yq.info"

summary
