#!/usr/bin/env bats
# webhook.yml's check step: which package a payload maps to, what the matrix
# carries, and the two cases that must fail the run.

load test_helper

setup() {
	dir="$(repo_copy_full)"
	export GH_STUB="$BATS_TEST_DIRNAME/scenarios/gh_slackbuilds.sh"
	# shellcheck disable=SC2155  # a fixture, not a command that can fail
	export GH_STUB_INFO="$(cat "$BATS_TEST_DIRNAME/fixtures/yq.info")"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs "$dir")"
}

# The harness exits with the step's status, so `run webhook` leaves it in $status.
webhook() { # <project> <version>
	run_step "$dir" webhook.yml webhook webhook \
		PROVIDER=github PROJECT="$1" VERSION="$2" GH_TOKEN=x \
		GITHUB_REPOSITORY=owner/repo
}

@test "a release for a tracked package proposes it" {
	# A version no yq release will reach. The step compares the payload with the one
	# in the tree and skips the package unless this is newer, so a real version here
	# would make the test expire the day the tree overtakes it.
	run --separate-stderr webhook mikefarah/yq v9999.0.0
	[ "$status" -eq 0 ]
	# Exactly one entry, and it carries these fields.
	printf '%s\n' "$output" | section output | output_of matrix |
		jq -e 'length == 1 and contains([{prgnam: "yq", category: "system", version: "9999.0.0"}])' >/dev/null
	[[ "$(printf '%s\n' "$output" | section summary)" == *NEEDS_UPDATE* ]]
}

@test "a tag that is not a version we track is reported, not proposed" {
	run --separate-stderr webhook mikefarah/yq bogus-tag
	[ "$status" -eq 0 ]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UNRESOLVED* ]]
	printf '%s\n' "$output" | section output | output_of matrix | jq -e 'length == 0' >/dev/null
}

@test "a project no conf claims fails the run" {
	run --separate-stderr webhook nobody/nothing v1.0.0
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"no package has nobody/nothing on github"* ]]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UNMATCHED* ]]
}

@test "two confs on one project each get an entry" {
	cp "$dir/packages/yq.conf" "$dir/packages/yq-variant.conf"
	sed -i 's/^PRGNAM=yq$/PRGNAM=yq-variant/' "$dir/packages/yq-variant.conf"
	cp -r "$dir/sbo/system/yq" "$dir/sbo/system/yq-variant"
	cp "$dir/sbo/system/yq-variant/yq.info" "$dir/sbo/system/yq-variant/yq-variant.info"
	cp "$dir/sbo/system/yq-variant/yq.SlackBuild" "$dir/sbo/system/yq-variant/yq-variant.SlackBuild"
	run --separate-stderr webhook mikefarah/yq v9999.0.0
	[ "$status" -eq 0 ]
	# Both, in either order: entries follow packages/*.conf, which is not the claim.
	printf '%s\n' "$output" | section output | output_of matrix |
		jq -e 'length == 2 and contains([{prgnam: "yq"}, {prgnam: "yq-variant"}])' >/dev/null
}
