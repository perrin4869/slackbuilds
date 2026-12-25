#!/usr/bin/env bats
# poll.yml's check step: which packages it scans, and what a manual run does.

load test_helper

setup() {
	dir="$(repo_copy_full)"
	# the gh stub answers the upstream .info lookup from UPSTREAM_INFO
	# shellcheck disable=SC2155  # a fixture, not a command that can fail
	export UPSTREAM_INFO="$(cat "$BATS_TEST_DIRNAME/fixtures/yq.info")"
	export GH_STUB="$BATS_TEST_DIRNAME/scenarios/gh.sh"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs "$dir")"
}

# The harness exits with the step's status, so `run poll` leaves it in $status.
poll() { # [VAR=VALUE ...]
	run_step "$dir" poll.yml poll check GITHUB_REPOSITORY=owner/repo "$@"
}

@test "the schedule checks only the hosts without a tag API" {
	run --separate-stderr poll STUB_VERSION=9.9.9
	rows="$(printf '%s\n' "$output" | section summary)"
	[[ "$rows" == *libtraceevent* ]]
	[[ "$rows" == *wofi* ]]
	[[ "$rows" != *"| yq |"* ]]
}

@test "a manual run checks the named package, tag API or not" {
	run --separate-stderr poll STUB_VERSION=v9999.0.0 PACKAGE=yq
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of matrix |
		jq -e 'length == 1 and contains([{prgnam: "yq", category: "system", version: "9999.0.0"}])' >/dev/null
}

@test "a package name that does not exist stops the run" {
	run --separate-stderr poll PACKAGE=nope
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"no such package: nope"* ]]
}

@test "a package that cannot be resolved fails the run and is named" {
	run --separate-stderr poll STUB_VERSION=not-a-version PACKAGE=sbt
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"sbt: could not resolve a version"* ]]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UNRESOLVED* ]]
}
