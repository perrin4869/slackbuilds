#!/bin/bash
# poll.yml's check step: which packages it scans, and what a manual run does.

set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

scenario() {
    local file
    file="$(mktemp)"
    cat > "$file" << 'STUB'
gh_stub() {
    case "$*" in
        *--include*)
            printf 'HTTP/2.0 200 OK\r\n\r\n%s\n' "${UPSTREAM_INFO:-}"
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

upstream() { # <prgnam> <version>
    printf 'PRGNAM="%s"\nVERSION="%s"\n' "$1" "$2"
}

run_poll() { # <dir> [KEY=VALUE ...]
    local dir="$1"
    shift
    env "$@" PATH="$STUBS:$PATH" GH_STUB="$gh_scenario" \
        UPSTREAM_INFO="$(upstream yq 4.53.6)" \
        RUN_CWD="$dir" python3 "$RUN_STEP" "$dir/.github/workflows/poll.yml" poll check \
        GITHUB_REPOSITORY=perrin4869/slackbuilds 2> /tmp/poll.stderr
}

describe "the schedule checks only the hosts without a tag API"
dir="$(repo_copy_full)"
result="$(STUB_VERSION=9.9.9 run_poll "$dir")"
summary_rows="$(printf '%s\n' "$result" | section summary)"
assert_contains "$summary_rows" "libtraceevent"
assert_contains "$summary_rows" "wofi"
assert_not_contains "$summary_rows" "| yq |"

describe "a manual run checks the named package, tag API or not"
dir="$(repo_copy_full)"
result="$(STUB_VERSION=v4.55.1 run_poll "$dir" PACKAGE=yq)"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$result" | section output)" '"prgnam":"yq"'
assert_contains "$(printf '%s\n' "$result" | section output)" '"version":"4.55.1"'

describe "a package name that does not exist stops the run"
dir="$(repo_copy_full)"
result="$(run_poll "$dir" PACKAGE=nope)"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 1
assert_contains "$(printf '%s\n' "$result" | section stderr)" "no such package: nope"

describe "a package that cannot be resolved fails the run and is named"
dir="$(repo_copy_full)"
result="$(STUB_VERSION=not-a-version run_poll "$dir" PACKAGE=sbt)"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 1
assert_contains "$(printf '%s\n' "$result" | section stderr)" "sbt: could not resolve a version"
assert_contains "$(printf '%s\n' "$result" | section summary)" "UNRESOLVED"

summary
