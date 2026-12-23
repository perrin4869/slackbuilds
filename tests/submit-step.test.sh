#!/bin/bash
# submit.yml's submit step: a submission needs a newer version or a higher build
# than upstream's, and anything else must say so rather than push.

set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# Builds a repo whose copy of yq has <our_version>/<our_build>, against an
# upstream at <up_version>/<up_build>, then runs the step. The push always fails
# at the end (no real fork); reaching it is what "would submit" means.
run_submit() { # <our_version> <our_build> <up_version> <up_build>
    local dir
    dir="$(repo_copy_full)"
    mkdir -p "$dir/upstream/system/yq"
    printf 'PRGNAM="yq"\nVERSION="%s"\nHOMEPAGE="h"\nREQUIRES=""\nMAINTAINER="m"\nEMAIL="e"\nDOWNLOAD="u"\nMD5SUM="d"\n' \
        "$3" > "$dir/upstream/system/yq/yq.info"
    printf '#!/bin/bash\nVERSION=${VERSION:-%s}\nBUILD=${BUILD:-%s}\n' "$3" "$4" \
        > "$dir/upstream/system/yq/yq.SlackBuild"
    sed -i "s/^VERSION=.*/VERSION=\"$1\"/" "$dir/sbo/system/yq/yq.info"
    sed -i "s/^VERSION=.*/VERSION=\${VERSION:-$1}/;s/^BUILD=.*/BUILD=\${BUILD:-$2}/" \
        "$dir/sbo/system/yq/yq.SlackBuild"
    git -C "$dir/upstream" init -q .
    git -C "$dir/upstream" add -A
    git -C "$dir/upstream" -c user.email=t@t -c user.name=t commit -qm base
    git -C "$dir/upstream" remote add origin "$dir/upstream"
    local base
    base="$(git -C "$dir/upstream" rev-parse HEAD)"
    sed -i "/^BASE_COMMIT=/d" "$dir/packages/yq.conf"
    printf 'BASE_COMMIT=%s\n' "$base" >> "$dir/packages/yq.conf"

    mkdir -p "$dir/stub"
    cat > "$dir/stub/gh" << STUB
#!/bin/bash
case "\$*" in
    *--include*) printf 'HTTP/2.0 200 OK\r\n\r\nPRGNAM="yq"\nVERSION="$3"\n' ;;
    *) exit 0 ;;
esac
STUB
    chmod +x "$dir/stub/gh"

    env PATH="$dir/stub:$STUBS:/usr/bin:/bin" GITHUB_REPOSITORY=owner/repo RUN_CWD="$dir" \
        python3 "$RUN_STEP" "$dir/.github/workflows/submit.yml" submit submit \
        SUBMIT_TOKEN=x GH_TOKEN=x DISPATCH_TOKEN=x SBO_FORK=owner/sbo \
        MATRIX_PACKAGE=sbo/system/yq 2> /dev/null
}

run_submit_for_missing() { # <our_version> <our_build>
    local dir
    dir="$(repo_copy_full)"
    mkdir -p "$dir/upstream/system/yq"
    printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' > "$dir/upstream/system/yq/yq.SlackBuild"
    printf 'PRGNAM="yq"\nVERSION="1.0.0"\nHOMEPAGE="h"\nREQUIRES=""\nMAINTAINER="m"\nEMAIL="e"\nDOWNLOAD="u"\nMD5SUM="d"\n' \
        > "$dir/upstream/system/yq/yq.info"
    git -C "$dir/upstream" init -q .
    git -C "$dir/upstream" add -A
    git -C "$dir/upstream" -c user.email=t@t -c user.name=t commit -qm base
    git -C "$dir/upstream" remote add origin "$dir/upstream"
    sed -i "/^BASE_COMMIT=/d" "$dir/packages/yq.conf"
    printf 'BASE_COMMIT=%s\n' "$(git -C "$dir/upstream" rev-parse HEAD)" >> "$dir/packages/yq.conf"
    mkdir -p "$dir/stub"
    {
        echo '#!/bin/bash'
        echo 'case "$*" in'
        echo '    *--include*) printf "HTTP/2.0 404 Not Found\r\n"; exit 1 ;;'
        echo '    *) exit 0 ;;'
        echo 'esac'
    } > "$dir/stub/gh"
    chmod +x "$dir/stub/gh"
    env PATH="$dir/stub:$STUBS:/usr/bin:/bin" GITHUB_REPOSITORY=owner/repo RUN_CWD="$dir" \
        python3 "$RUN_STEP" "$dir/.github/workflows/submit.yml" submit submit \
        SUBMIT_TOKEN=x GH_TOKEN=x DISPATCH_TOKEN=x SBO_FORK=owner/sbo \
        MATRIX_PACKAGE=sbo/system/yq 2> /dev/null
}

describe "a newer version is submitted"
out="$(run_submit 4.54.3 1 4.53.6 1)"
assert_eq "$(printf '%s\n' "$out" | sed -n 's/^exit=//p')" 1
assert_contains "$(printf '%s\n' "$out" | section stderr)" "Authentication failed"

describe "a rebuild - same version, higher build - is submitted"
out="$(run_submit 4.53.6 2 4.53.6 1)"
assert_eq "$(printf '%s\n' "$out" | sed -n 's/^exit=//p')" 1
assert_contains "$(printf '%s\n' "$out" | section stderr)" "Authentication failed"

describe "the same version and build has nothing to submit"
out="$(run_submit 4.53.6 1 4.53.6 1)"
assert_eq "$(printf '%s\n' "$out" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$out" | section stderr)" "nothing to submit"
assert_contains "$(printf '%s\n' "$out" | section summary)" "SKIPPED"

describe "a package upstream does not have is not submitted - the form is"
out="$(run_submit_for_missing 4.53.6 1)"
assert_eq "$(printf '%s\n' "$out" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$out" | section stderr)" "a new package goes through the form"
assert_contains "$(printf '%s\n' "$out" | section summary)" "SKIPPED"

describe "a build behind upstream's has nothing to submit"
out="$(run_submit 4.53.6 1 4.53.6 3)"
assert_eq "$(printf '%s\n' "$out" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$out" | section summary)" "SKIPPED"

summary
