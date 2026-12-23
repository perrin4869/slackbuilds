#!/bin/bash
# webhook.yml's check step: which package a payload maps to, what the matrix
# carries, and the two cases that must fail the run.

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

# One line per section of run_step.py's output.
run_webhook() { # <dir> <project> <version> [KEY=VALUE ...]
    local dir="$1" project="$2" version="$3"
    shift 3
    env "$@" PATH="$STUBS:$PATH" GH_STUB="$gh_scenario" \
        UPSTREAM_INFO='PRGNAM="yq"
VERSION="4.53.6"' \
        RUN_CWD="$dir" python3 "$RUN_STEP" "$dir/.github/workflows/webhook.yml" webhook webhook \
        PROVIDER=github PROJECT="$project" VERSION="$version" GH_TOKEN=x \
        GITHUB_REPOSITORY=perrin4869/slackbuilds 2> /tmp/webhook.stderr
}

describe "a release for a tracked package proposes it"
dir="$(repo_copy_full)"
result="$(run_webhook "$dir" mikefarah/yq v4.55.1)"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$result" | section output)" '"prgnam":"yq"'
assert_contains "$(printf '%s\n' "$result" | section output)" '"version":"4.55.1"'
assert_contains "$(printf '%s\n' "$result" | section summary)" "NEEDS_UPDATE"

describe "a tag that is not a version we track is reported, not proposed"
result="$(run_webhook "$dir" mikefarah/yq bogus-tag)"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$result" | section summary)" "UNRESOLVED"
assert_eq "$(printf '%s\n' "$result" | section output)" "matrix=[]"

describe "a project no conf claims fails the run"
result="$(run_webhook "$dir" nobody/nothing v1.0.0)"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 1
assert_contains "$(printf '%s\n' "$result" | section stderr)" "no package has nobody/nothing on github"
assert_contains "$(printf '%s\n' "$result" | section summary)" "UNMATCHED"

describe "two confs on one project each get an entry"
dir="$(repo_copy_full)"
cp "$dir/packages/yq.conf" "$dir/packages/yq-variant.conf"
sed -i 's/^PRGNAM=yq$/PRGNAM=yq-variant/' "$dir/packages/yq-variant.conf"
cp -r "$dir/sbo/system/yq" "$dir/sbo/system/yq-variant"
cp "$dir/sbo/system/yq-variant/yq.info" "$dir/sbo/system/yq-variant/yq-variant.info"
cp "$dir/sbo/system/yq-variant/yq.SlackBuild" "$dir/sbo/system/yq-variant/yq-variant.SlackBuild"
result="$(run_webhook "$dir" mikefarah/yq v4.55.1)"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$result" | section output)" '"prgnam":"yq-variant"'
assert_contains "$(printf '%s\n' "$result" | section output)" '"prgnam":"yq"'

summary
