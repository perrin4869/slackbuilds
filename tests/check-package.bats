#!/usr/bin/env bats
# check-package.sh: every verdict, and the failures that must not read as
# verdicts. gh is a stub whose answers come from the environment.

bats_require_minimum_version 1.5.0
load support

setup() {
	dir="$(repo_copy_full)"
	# The scenario the gh stub sources: 200 answers with the upstream .info body,
	# 404 and 401 fail the way the real gh does.
	cat >"$dir/gh-scenario" <<'STUB'
gh_stub() {
    case "$*" in
        *--include*)
            case "${UPSTREAM_STATUS:-200}" in
                200) printf 'HTTP/2.0 200 OK\r\n\r\n%s\n' "${UPSTREAM_INFO:-}" ;;
                404) printf 'HTTP/2.0 404 Not Found\r\n\r\n'; return 1 ;;
                *) printf 'HTTP/2.0 401 Unauthorized\r\n\r\n'; return 1 ;;
            esac
            ;;
        *"pr list"*) printf '%s\n' "${OPEN_PRS:-0}" ;;
        *ref=update*) printf '%s\n' "${PENDING_INFO:-}" ;;
    esac
    return 0
}
STUB
	upstream_info='PRGNAM="yq"
VERSION="4.53.6"'
}

teardown() {
	rm -rf "$dir"
}

# The verdict comes on stdout, diagnostics on stderr.
check() { # <tracked> <candidate> <frozen> [VAR=VALUE ...]
	local tracked="$1" candidate="$2" frozen="$3"
	shift 3
	env UPSTREAM_INFO="$upstream_info" GH_STUB="$dir/gh-scenario" \
		PATH="$(with_stubs "$dir")" "$@" \
		"$dir/scripts/check-package.sh" system yq "$tracked" "$candidate" "$frozen" owner/repo
}

@test "a newer release needs an update" {
	run --separate-stderr check 4.53.6 4.54.3 0
	[ "$status" -eq 0 ]
	[ "$output" = NEEDS_UPDATE ]
}

@test "the same version is up to date" {
	run check 4.53.6 4.53.6 0
	[ "$output" = UP_TO_DATE ]
}

@test "an older candidate is up to date" {
	run check 4.53.6 4.53.1 0
	[ "$output" = UP_TO_DATE ]
}

@test "frozen short-circuits the comparison" {
	run check 4.53.6 4.54.3 1
	[ "$output" = FROZEN ]
}

@test "frozen does not excuse an unresolved candidate" {
	run --separate-stderr check 4.53.6 '' 1
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"empty candidate version"* ]]
}

@test "an empty candidate is an error, not a verdict" {
	run --separate-stderr check 4.53.6 '' 0
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"empty candidate version"* ]]
}

@test "an empty tracked version is an error too" {
	run --separate-stderr check '' 4.54.3 0
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"empty tracked version"* ]]
}

@test "upstream ahead of this repo is a version to reach" {
	upstream_info='PRGNAM="yq"
VERSION="4.60.0"'
	run --separate-stderr check 4.53.6 4.54.3 0
	[ "$output" = NEEDS_UPDATE ]
	[[ "$stderr" == *"upstream is at 4.60.0"* ]]
}

@test "a package that is not upstream is fatal" {
	run --separate-stderr check 4.53.6 4.54.3 0 UPSTREAM_STATUS=404
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"not at system/yq upstream"* ]]
}

@test "an API failure is not read as absence" {
	run --separate-stderr check 4.53.6 4.54.3 0 UPSTREAM_STATUS=401
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"got HTTP 401"* ]]
}

@test "a version already proposed on the open PR is PENDING" {
	run --separate-stderr check 4.53.6 4.54.3 0 OPEN_PRS=1 PENDING_INFO='PRGNAM="yq"
VERSION="4.54.3"'
	[ "$output" = PENDING ]
}

@test "an older version on the open PR is not" {
	run --separate-stderr check 4.53.6 4.54.3 0 OPEN_PRS=1 PENDING_INFO='PRGNAM="yq"
VERSION="4.54.0"'
	[ "$output" = NEEDS_UPDATE ]
}
