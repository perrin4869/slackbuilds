#!/bin/bash
# sync-newreleases.yml's Sync step: what it adds, what it removes and what it
# leaves alone, read off the request log curl writes.

set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

scenario() {
    local file
    file="$(mktemp)"
    cat > "$file" << 'STUB'
curl_stub() {
    case " $* " in
        *" -X GET "*) cat "${PROJECTS_FILE}" ;;
        *" -X POST "*) printf '{"id":"new"}\n' ;;
        *" -X DELETE "*) printf '{"message":"OK","code":200}\n' ;;
    esac
    return 0
}
STUB
    printf '%s\n' "$file"
}
curl_scenario="$(scenario)"

run_sync() { # <dir>
    local dir="$1"
    : > "$dir/calls"
    env PATH="$STUBS:$PATH" CURL_STUB="$curl_scenario" CURL_LOG="$dir/calls" \
        RUN_CWD="$dir" NEWRELEASES_API_KEY=k NEWRELEASES_WEBHOOK_ID=hook \
        python3 "$RUN_STEP" "$dir/.github/workflows/sync-newreleases.yml" sync "Sync" 2> /tmp/sync.stderr
}

describe "an empty listing has every trackable package added"
dir="$(repo_copy_full)"
printf '{"projects":[]}' > "$dir/projects.json"
result="$(PROJECTS_FILE="$dir/projects.json" run_sync "$dir")"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 0
assert_contains "$(printf '%s\n' "$result" | section stderr)" "yq: adding github/mikefarah/yq"
assert_contains "$(printf '%s\n' "$result" | section stderr)" "sbt: not tracking on newreleases.io"
assert_contains "$(printf '%s\n' "$result" | section stderr)" "wofi: not tracking on newreleases.io"
assert_contains "$(cat "$dir/calls")" '"provider": "github"'
assert_contains "$(cat "$dir/calls")" '"name": "mikefarah/yq"'

describe "a frozen package's project is removed"
dir="$(repo_copy_full)"
printf '{"projects":[{"id":"id-sbt","provider":"github","name":"sbt/sbt","webhooks":["hook"]}]}' > "$dir/projects.json"
result="$(PROJECTS_FILE="$dir/projects.json" run_sync "$dir")"
assert_contains "$(printf '%s\n' "$result" | section stderr)" "sbt: removing github/sbt/sbt"
assert_contains "$(cat "$dir/calls")" "DELETE"

describe "a tracked package with the hook is left alone"
dir="$(repo_copy_full)"
printf '{"projects":[{"id":"id-yq","provider":"github","name":"mikefarah/yq","webhooks":["hook"]}]}' > "$dir/projects.json"
result="$(PROJECTS_FILE="$dir/projects.json" run_sync "$dir")"
assert_contains "$(printf '%s\n' "$result" | section stderr)" "yq: already tracked with webhook attached"

describe "the provider follows the host"
dir="$(repo_copy_full)"
printf '{"projects":[]}' > "$dir/projects.json"
cat > "$dir/packages/hx.conf" << 'CONF'
CATEGORY=development
PRGNAM=hx
SOURCE="https://codeberg.org/helix-editor/helix"
TAG_REGEX='^([0-9]+\.[0-9]+)$'
DOWNLOAD_URL="https://codeberg.org/helix-editor/helix/archive/%VERSION%.tar.gz"
CONF
PROJECTS_FILE="$dir/projects.json" run_sync "$dir" > /dev/null
assert_contains "$(cat "$dir/calls")" '"provider": "codeberg"'
assert_contains "$(cat "$dir/calls")" '"name": "helix-editor/helix"'

describe "a listing that is not a listing fails the run"
dir="$(repo_copy_full)"
printf '{"message":"Unauthorized","code":401}' > "$dir/projects.json"
result="$(PROJECTS_FILE="$dir/projects.json" run_sync "$dir")"
assert_eq "$(printf '%s\n' "$result" | sed -n 's/^exit=//p')" 1
assert_contains "$(printf '%s\n' "$result" | section stderr)" "unexpected projects listing"

summary
