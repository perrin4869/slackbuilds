#!/bin/bash
# check-package.sh: every verdict, and the failures that must not read as
# verdicts. gh is stubbed by scenarios written per case.

set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# A gh that answers from environment variables. 200 is the upstream .info body,
# 404 and 401 make it fail the way the real gh does.
scenario() {
    local file
    file="$(mktemp)"
    cat > "$file" << 'STUB'
gh_stub() {
    case "$*" in
        *--include*)
            case "${UPSTREAM_STATUS:-200}" in
                200) printf 'HTTP/2.0 200 OK\r\n\r\n%s\n' "${UPSTREAM_INFO:-}" ;;
                404) printf 'HTTP/2.0 404 Not Found\r\n\r\n'; return 1 ;;
                *) printf 'HTTP/2.0 401 Unauthorized\r\n\r\n'; return 1 ;;
            esac
            ;;
        *"pr list"*)
            printf '%s\n' "${OPEN_PRS:-0}"
            ;;
        *ref=update*)
            printf '%s\n' "${PENDING_INFO:-}"
            ;;
    esac
    return 0
}
STUB
    printf '%s\n' "$file"
}

gh_scenario="$(scenario)"
upstream_info='PRGNAM="yq"
VERSION="4.53.6"'

# The verdict comes on stdout; diagnostics on stderr. run_check keeps them
# apart and sets $rc, check_only prints the verdict.
run_check() { # <tracked> <candidate> <frozen> [KEY=VALUE ...]
    local tracked="$1" candidate="$2" frozen="$3"
    shift 3
    out="$(env "$@" PATH="$STUBS:$PATH" GH_STUB="$gh_scenario" UPSTREAM_INFO="$upstream_info" \
        "$REPO_ROOT/scripts/check-package.sh" system yq "$tracked" "$candidate" "$frozen" \
        perrin4869/slackbuilds 2> /tmp/check-package.stderr)"
    rc=$?
    err="$(cat /tmp/check-package.stderr)"
}

check_only() { # <tracked> <candidate> <frozen> [KEY=VALUE ...]
    run_check "$@"
    printf '%s' "$out"
}

describe "a newer release needs an update"
assert_eq "$(check_only 4.53.6 4.54.3 0)" "NEEDS_UPDATE"

describe "the same version is up to date"
assert_eq "$(check_only 4.53.6 4.53.6 0)" "UP_TO_DATE"

describe "an older candidate is up to date"
assert_eq "$(check_only 4.53.6 4.53.1 0)" "UP_TO_DATE"

describe "frozen short-circuits the comparison"
assert_eq "$(check_only 4.53.6 4.54.3 1)" "FROZEN"

describe "frozen does not excuse an unresolved candidate"
run_check 4.53.6 '' 1
assert_exit "$rc" 1
assert_contains "$err" "empty candidate version"

describe "an empty candidate is an error, not a verdict"
run_check 4.53.6 '' 0
assert_exit "$rc" 1
assert_contains "$err" "empty candidate version"

describe "an empty tracked version is an error too"
run_check '' 4.54.3 0
assert_exit "$rc" 1
assert_contains "$err" "empty tracked version"

describe "upstream ahead of this repo is a version to reach"
upstream_info='PRGNAM="yq"
VERSION="4.60.0"'
assert_eq "$(check_only 4.53.6 4.54.3 0)" "NEEDS_UPDATE"
run_check 4.53.6 4.54.3 0
assert_contains "$err" "upstream is at 4.60.0"
upstream_info='PRGNAM="yq"
VERSION="4.53.6"'

describe "a package that is not upstream is fatal"
run_check 4.53.6 4.54.3 0 UPSTREAM_STATUS=404
assert_exit "$rc" 1
assert_contains "$err" "not at system/yq upstream"

describe "an API failure is not read as absence"
run_check 4.53.6 4.54.3 0 UPSTREAM_STATUS=401
assert_exit "$rc" 1
assert_contains "$err" "got HTTP 401"

describe "a version already proposed on the open PR is PENDING"
assert_eq "$(check_only 4.53.6 4.54.3 0 OPEN_PRS=1 PENDING_INFO='PRGNAM="yq"
VERSION="4.54.3"')" "PENDING"

describe "an older version on the open PR is not"
assert_eq "$(check_only 4.53.6 4.54.3 0 OPEN_PRS=1 PENDING_INFO='PRGNAM="yq"
VERSION="4.54.0"')" "NEEDS_UPDATE"

summary
