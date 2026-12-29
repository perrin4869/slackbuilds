#!/usr/bin/env bats
# poll.yml's check step: which packages it scans, and what a manual run does.

load test_helper

setup() {
	dir="$(repo_copy)"
	# the upstream .info body the gh stub answers with
	# shellcheck disable=SC2155  # a fixture, not a command that can fail
	export GH_STUB_INFO="$(cat "$BATS_TEST_DIRNAME/fixtures/yq-4.53.6.info")"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs)"
}

# The harness exits with the step's status, so `run poll` leaves it in $status.
poll() { # [VAR=VALUE ...]
	run_step "$dir" poll.yml poll check GITHUB_REPOSITORY=owner/repo "$@"
}

@test "the schedule checks only the hosts without a tag API" {
	nvchecker_calls="$BATS_TEST_TMPDIR/nvchecker.calls"
	run --separate-stderr poll NVCHECKER_STUB_VER=9.9.9 \
		NVCHECKER_STUB_VER_GIT=libtraceevent-1.8.9 NVCHECKER_STUB_LOG="$nvchecker_calls"
	[ "$status" -eq 0 ]
	# What gets asked: the hosts with no tag list, and not the one that has it.
	grep -qF 'git.kernel.org' "$nvchecker_calls"
	grep -qF 'hg.sr.ht' "$nvchecker_calls"
	[ "$(grep -cF 'github.com' "$nvchecker_calls")" -eq 0 ]
	# The summary says the same, in the rows a reader would look at.
	rows="$(printf '%s\n' "$output" | section summary)"
	[[ "$rows" == *"| NEEDS_UPDATE | libtraceevent | libraries 1.8.9 |"* ]]
	[[ "$rows" == *"| NEEDS_UPDATE | wofi | desktop 9.9.9 |"* ]]
	[[ "$rows" != *yq* ]]
	# What comes out: the two polled packages are proposed, yq is not.
	printf '%s\n' "$output" | section outputs | output_of matrix |
		jq -e 'contains([{prgnam: "libtraceevent", version: "1.8.9"}, {prgnam: "wofi", version: "9.9.9"}])
			and (map(.prgnam) | index("yq") == null)' >/dev/null
}

@test "a manual run checks the named package, tag API or not" {
	run --separate-stderr poll NVCHECKER_STUB_VER=v9999.0.0 PACKAGE=yq
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section outputs | output_of matrix |
		jq -e 'length == 1 and contains([{prgnam: "yq", category: "system", version: "9999.0.0"}])' >/dev/null
}

@test "a package name that does not exist stops the run" {
	run --separate-stderr poll PACKAGE=nope
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"no such package: nope"* ]]
}

@test "a package that cannot be resolved fails the run and is named" {
	run --separate-stderr poll NVCHECKER_STUB_VER=not-a-version PACKAGE=sbt
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"sbt: could not resolve a version"* ]]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UNRESOLVED* ]]
}
