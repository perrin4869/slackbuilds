#!/usr/bin/env bats
# sync-newreleases.yml's reconcile step: what it adds, what it removes and what it
# leaves alone, read off the request log the curl stub writes.

load test_helper

setup() {
	dir="$(repo_copy)"
	export CURL_STUB_LOG="$dir/curl.calls"
	: >"$dir/curl.calls"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs)"
}

listing() { # the API listing to answer with
	printf '%s' "$1" >"$dir/listing.json"
	export CURL_STUB_NEWRELEASESIO_PROJECTS="$dir/listing.json"
}

# What curl was asked, as the curl stub appended it.
calls() {
	cat "$dir/curl.calls"
}

# The harness exits with the step's status, so `run sync` leaves it in $status.
sync() {
	run_step "$dir" sync-newreleases.yml sync reconcile \
		NEWRELEASES_API_KEY=k NEWRELEASES_WEBHOOK_ID=hook
}

@test "an empty listing has every trackable package added" {
	listing '{"projects":[]}'
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"yq: adding github/mikefarah/yq"* ]]
	[[ "$stderr" == *"sbt: not tracking on newreleases.io"* ]]
	[[ "$stderr" == *"wofi: not tracking on newreleases.io"* ]]
	[[ "$(calls)" == *'"provider": "github"'* ]]
	[[ "$(calls)" == *'"name": "mikefarah/yq"'* ]]
}

@test "a frozen package's project is removed" {
	listing '{"projects":[{"id":"id-sbt","provider":"github","name":"sbt/sbt","webhooks":["hook"]}]}'
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"sbt: removing github/sbt/sbt"* ]]
	[[ "$(calls)" == *DELETE* ]]
}

@test "a tracked package with the hook is left alone" {
	listing '{"projects":[{"id":"id-yq","provider":"github","name":"mikefarah/yq","webhooks":["hook"]}]}'
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"yq: already tracked with webhook attached"* ]]
	# left alone means no request touches it
	[ "$(grep -c 'id-yq' "$dir/curl.calls")" -eq 0 ]
}

@test "the provider follows the host" {
	listing '{"projects":[]}'
	cat >"$dir/packages/hx.conf" <<'CONF'
CATEGORY=development
PRGNAM=hx
SOURCE="https://codeberg.org/helix-editor/helix"
TAG_REGEX='^([0-9]+\.[0-9]+)$'
DOWNLOAD_URL="https://codeberg.org/helix-editor/helix/archive/%VERSION%.tar.gz"
CONF
	run --separate-stderr sync
	[ "$status" -eq 0 ]
	[[ "$(calls)" == *'"provider": "codeberg"'* ]]
	[[ "$(calls)" == *'"name": "helix-editor/helix"'* ]]
}

@test "a listing that is not a listing fails the run" {
	listing '{"message":"Unauthorized","code":401}'
	run --separate-stderr sync
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"unexpected projects listing"* ]]
}
