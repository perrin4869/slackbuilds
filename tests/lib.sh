#!/bin/bash
# Assertions for the tests here. Source it, then use describe/assert_*, and
# finish with summary, which is also the exit status.
#
# Tests deliberately do not run under set -e: a failed assertion is recorded and
# the run continues.

set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$TESTS_DIR")"
# shellcheck disable=SC2034 # used by the tests that source this
STUBS="$TESTS_DIR/stubs"
# shellcheck disable=SC2034
RUN_STEP="$TESTS_DIR/harness/run_step.py"

# Tests make git repositories; the caller's configuration (commit signing,
# hooks) must not decide whether they work.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid

passed=0
failed=0
current=""

# Name the case the following assertions belong to.
describe() {
    current="$*"
}

fail() {
    printf '  FAIL [%s]: %s\n' "$current" "$*" >&2
    failed=$((failed + 1))
}

pass() {
    passed=$((passed + 1))
}

assert_eq() { # <actual> <expected>
    if [ "$1" = "$2" ]; then pass; else fail "expected [$2], got [$1]"; fi
}

assert_contains() { # <haystack> <needle>
    case "$1" in
        *"$2"*) pass ;;
        *) fail "expected to contain [$2], got [$1]" ;;
    esac
}

assert_not_contains() { # <haystack> <needle>
    case "$1" in
        *"$2"*) fail "expected not to contain [$2], got [$1]" ;;
        *) pass ;;
    esac
}

# One section of run_step.py's output: output, summary or stderr.
section() { # <name>
    awk -v want="--- $1 ---" '$0 == want { printing = 1; next } /^--- / { printing = 0 } printing'
}

assert_exit() { # <actual> <expected>
    if [ "$1" -eq "$2" ]; then pass; else fail "expected exit $2, got $1"; fi
}

# A throwaway copy of what the scripts read: packages/*.conf and scripts/.
repo_copy() {
    local dir
    dir="$(mktemp -d)"
    cp -r "$REPO_ROOT/scripts" "$REPO_ROOT/packages" "$dir/"
    printf '%s\n' "$dir"
}

# A throwaway copy with everything a workflow step touches, for run_step.py.
repo_copy_full() {
    local dir
    dir="$(mktemp -d)"
    cp -r "$REPO_ROOT/scripts" "$REPO_ROOT/packages" "$REPO_ROOT/sbo" "$REPO_ROOT/.github" "$dir/"
    printf '%s\n' "$dir"
}

summary() {
    printf '%s: %d passed, %d failed\n' "$(basename "$0")" "$passed" "$failed"
    [ "$failed" -eq 0 ]
}
