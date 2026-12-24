#!/usr/bin/env bats
# sync-newreleases.yml's Sync step: what it adds, what it removes and what it
# leaves alone, read off the request log the curl stub writes.

bats_require_minimum_version 1.5.0
load support

setup() {
	dir="$(repo_copy_full)"
	cat >"$dir/curl-scenario" <<'STUB'
curl_stub() {
    case " $* " in
        *" -X GET "*) cat "${PROJECTS_FILE}" ;;
        *" -X POST "*) printf '{"id":"new"}\n' ;;
        *" -X DELETE "*) printf '{"message":"OK","code":200}\n' ;;
    esac
    return 0
}
STUB
	export CURL_STUB="$dir/curl-scenario"
	export CURL_LOG="$dir/calls"
	: >"$dir/calls"
	export PATH="$BATS_TEST_DIRNAME/stubs:$PATH"
}

teardown() {
	rm -rf "$dir"
}

projects() { # the API listing to answer with
	printf '%s' "$1" >"$dir/projects.json"
	export PROJECTS_FILE="$dir/projects.json"
}

# The harness prints the step's exit status; hand it back as this function's.
sync() {
	local result rc
	result="$(env NEWRELEASES_API_KEY=k NEWRELEASES_WEBHOOK_ID=hook \
		python3 "$BATS_TEST_DIRNAME/harness/run_step.py" \
		"$dir/.github/workflows/sync-newreleases.yml" sync "Sync")"
	rc="$(printf '%s\n' "$result" | sed -n 's/^exit=//p')"
	printf '%s\n' "$result"
	return "$rc"
}

@test "an empty listing has every trackable package added" {
	projects '{"projects":[]}'
	run sync
	[ "$status" -eq 0 ]
	log="$(printf '%s\n' "$output" | section stderr)"
	[[ "$log" == *"yq: adding github/mikefarah/yq"* ]]
	[[ "$log" == *"sbt: not tracking on newreleases.io"* ]]
	[[ "$log" == *"wofi: not tracking on newreleases.io"* ]]
	[[ "$(cat "$dir/calls")" == *'"provider": "github"'* ]]
	[[ "$(cat "$dir/calls")" == *'"name": "mikefarah/yq"'* ]]
}

@test "a frozen package's project is removed" {
	projects '{"projects":[{"id":"id-sbt","provider":"github","name":"sbt/sbt","webhooks":["hook"]}]}'
	run sync
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"sbt: removing github/sbt/sbt"* ]]
	[[ "$(cat "$dir/calls")" == *DELETE* ]]
}

@test "a tracked package with the hook is left alone" {
	projects '{"projects":[{"id":"id-yq","provider":"github","name":"mikefarah/yq","webhooks":["hook"]}]}'
	run sync
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"yq: already tracked with webhook attached"* ]]
}

@test "the provider follows the host" {
	projects '{"projects":[]}'
	cat >"$dir/packages/hx.conf" <<'CONF'
CATEGORY=development
PRGNAM=hx
SOURCE="https://codeberg.org/helix-editor/helix"
TAG_REGEX='^([0-9]+\.[0-9]+)$'
DOWNLOAD_URL="https://codeberg.org/helix-editor/helix/archive/%VERSION%.tar.gz"
CONF
	run sync
	[[ "$(cat "$dir/calls")" == *'"provider": "codeberg"'* ]]
	[[ "$(cat "$dir/calls")" == *'"name": "helix-editor/helix"'* ]]
}

@test "a listing that is not a listing fails the run" {
	projects '{"message":"Unauthorized","code":401}'
	run sync
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"unexpected projects listing"* ]]
}
