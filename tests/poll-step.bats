#!/usr/bin/env bats
# poll.yml's check step: which packages it scans, and what a manual run does.

bats_require_minimum_version 1.5.0
load support

setup() {
	dir="$(repo_copy_full)"
	# the gh stub answers the upstream .info lookup from UPSTREAM_INFO
	cat >"$dir/gh-scenario" <<'STUB'
gh_stub() {
    case "$*" in
        *--include*) printf 'HTTP/2.0 200 OK\r\n\r\n%s\n' "${UPSTREAM_INFO:-}" ;;
        *"pr list"*) printf '%s\n' "${OPEN_PRS:-0}" ;;
        *ref=update*) printf '%s\n' "${PENDING_INFO:-}" ;;
    esac
    return 0
}
STUB
	upstream_info='PRGNAM="yq"
VERSION="4.53.6"'
	export UPSTREAM_INFO="$upstream_info"
	export GH_STUB="$dir/gh-scenario"
	export PATH="$BATS_TEST_DIRNAME/stubs:$BATS_TEST_DIRNAME/bin:$PATH"
}

teardown() {
	rm -rf "$dir"
}

# The harness prints the step's exit status; hand it back as this function's.
poll() { # [VAR=VALUE ...]
	local result rc
	result="$(env "$@" GITHUB_REPOSITORY=owner/repo \
		python3 "$BATS_TEST_DIRNAME/harness/run_step.py" \
		"$dir/.github/workflows/poll.yml" poll check)"
	rc="$(printf '%s\n' "$result" | sed -n 's/^exit=//p')"
	printf '%s\n' "$result"
	return "$rc"
}

@test "the schedule checks only the hosts without a tag API" {
	run poll STUB_VERSION=9.9.9
	rows="$(printf '%s\n' "$output" | section summary)"
	[[ "$rows" == *libtraceevent* ]]
	[[ "$rows" == *wofi* ]]
	[[ "$rows" != *"| yq |"* ]]
}

@test "a manual run checks the named package, tag API or not" {
	run poll STUB_VERSION=v4.55.1 PACKAGE=yq
	[ "$status" -eq 0 ]
	[[ "$(printf '%s\n' "$output" | section output)" == *'"prgnam":"yq"'* ]]
	[[ "$(printf '%s\n' "$output" | section output)" == *'"version":"4.55.1"'* ]]
}

@test "a package name that does not exist stops the run" {
	run poll PACKAGE=nope
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"no such package: nope"* ]]
}

@test "a package that cannot be resolved fails the run and is named" {
	run poll STUB_VERSION=not-a-version PACKAGE=sbt
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"sbt: could not resolve a version"* ]]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UNRESOLVED* ]]
}
