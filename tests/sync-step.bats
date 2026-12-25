#!/usr/bin/env bats
# sync-newreleases.yml's Sync step: what it adds, what it removes and what it
# leaves alone, read off the request log the curl stub writes.

load test_helper

setup() {
	dir="$(repo_copy_full)"
	export CURL_STUB_LOG="$dir/calls"
	: >"$dir/calls"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs "$dir")"
}

projects() { # the API listing to answer with
	printf '%s' "$1" >"$dir/projects.json"
	export CURL_STUB_NEWRELEASESIO_PROJECTS="$dir/projects.json"
}

# The harness exits with the step's status, so `run sync` leaves it in $status.
sync() {
	run_step "$dir" sync-newreleases.yml sync Sync \
		NEWRELEASES_API_KEY=k NEWRELEASES_WEBHOOK_ID=hook
}

@test "an empty listing has every trackable package added" {
	projects '{"projects":[]}'
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	log="$stderr"
	[[ "$log" == *"yq: adding github/mikefarah/yq"* ]]
	[[ "$log" == *"sbt: not tracking on newreleases.io"* ]]
	[[ "$log" == *"wofi: not tracking on newreleases.io"* ]]
	[[ "$(cat "$dir/calls")" == *'"provider": "github"'* ]]
	[[ "$(cat "$dir/calls")" == *'"name": "mikefarah/yq"'* ]]
}

@test "a frozen package's project is removed" {
	projects '{"projects":[{"id":"id-sbt","provider":"github","name":"sbt/sbt","webhooks":["hook"]}]}'
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"sbt: removing github/sbt/sbt"* ]]
	[[ "$(cat "$dir/calls")" == *DELETE* ]]
}

@test "a tracked package with the hook is left alone" {
	projects '{"projects":[{"id":"id-yq","provider":"github","name":"mikefarah/yq","webhooks":["hook"]}]}'
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"yq: already tracked with webhook attached"* ]]
	# left alone means no request touches it
	[ "$(grep -c 'id-yq' "$dir/calls")" -eq 0 ]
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
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	[[ "$(cat "$dir/calls")" == *'"provider": "codeberg"'* ]]
	[[ "$(cat "$dir/calls")" == *'"name": "helix-editor/helix"'* ]]
}

@test "a listing that is not a listing fails the run" {
	projects '{"message":"Unauthorized","code":401}'
	run --separate-stderr sync
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"unexpected projects listing"* ]]
}
