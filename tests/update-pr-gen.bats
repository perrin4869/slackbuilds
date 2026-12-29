#!/usr/bin/env bats
# update-pr.yml's gen step: writes the version it is given, and records the
# BASE_COMMIT submit.yml later trusts.

load test_helper

setup() {
	dir="$(yq_fixture)"
	tracked="$dir/sbo/system/yq"
	upstream="$dir/upstream/system/yq"
	export WGET_STUB_PAYLOAD="$dir/payload"
	export WGET_STUB_LOG="$dir/wget.calls"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs)"
}

run_gen() { # <version> [VAR=VALUE ...]
	local version="$1"
	shift
	run_step "$dir" update-pr.yml open-pr gen \
		PRGNAM=yq CATEGORY=system VERSION="$version" SBO_FORK=owner/sbo \
		RUNNER_TEMP="$BATS_TEST_TMPDIR" "$@"
}

@test "a version asks the step to write it, and BASE_COMMIT is recorded" {
	run --separate-stderr run_gen 1.1.0
	[ "$status" -eq 0 ]
	grep -qxF 'VERSION="1.1.0"' "$tracked/yq.info"
	# what submit.yml re-checks before pushing
	grep -qF "BASE_COMMIT=$(git -C "$dir/upstream" rev-parse HEAD)" \
		"$dir/packages/yq.conf"
	# the source was fetched, because this one was written rather than adopted, and
	# the checksum is of what was fetched rather than the one upstream's copy carried
	grep -qF 'yq-1.1.0.tar.gz' "$dir/wget.calls"
	grep -qxF "MD5SUM=\"$(md5sum "$dir/payload" | cut -d' ' -f1)\"" "$tracked/yq.info"
	# and the body says what merging does: submit it
	grep -qF 'Merging submits' "$BATS_TEST_TMPDIR/pr-body.md"
	# and the PR the action opens is titled for what was written
	[ "$(pr_output subject)" = "system/yq: Updated for version 1.1.0" ]
	[ "$(pr_output branch)" = update/yq ]
}

@test "a version that is not a newer one is written too - a downgrade" {
	# upstream and this repo are on 2.0.0, and the maintainer asks to go back
	set_version "$upstream" 2.0.0 1
	set_version "$tracked" 2.0.0 1
	run --separate-stderr run_gen 1.11.4
	[ "$status" -eq 0 ]
	grep -qxF 'VERSION="1.11.4"' "$tracked/yq.info"
	grep -qxF 'BUILD=${BUILD:-1}' "$tracked/yq.SlackBuild"
	grep -qF 'yq-1.11.4.tar.gz' "$dir/wget.calls"
	[ "$(pr_output subject)" = "system/yq: Updated for version 1.11.4" ]
}

@test "writing a version resets the build to 1" {
	# upstream rebuilt its last release, so theirs is not 1 to begin with
	set_version "$upstream" 1.0.0 3
	run --separate-stderr run_gen 1.1.0
	[ "$status" -eq 0 ]
	grep -qxF 'BUILD=${BUILD:-1}' "$tracked/yq.SlackBuild"
}

@test "regenerating carries every file upstream has, not just the pair it writes" {
	# upstream rebuilt 1.1.0 and added a patch after this repo's copy was taken, and
	# dropped a file this repo still has
	set_version "$upstream" 1.1.0 2
	printf -- '--- a/x\n+++ b/x\n' >"$upstream/fix.patch"
	printf 'PKGNAM="yq"\n' >"$upstream/slack-desc"
	printf 'stale\n' >"$tracked/notes"
	run --separate-stderr run_gen 1.2.0
	[ "$status" -eq 0 ]
	# the two files written here are for the release, and the build is reset
	grep -qxF 'VERSION="1.2.0"' "$tracked/yq.info"
	grep -qxF 'BUILD=${BUILD:-1}' "$tracked/yq.SlackBuild"
	# the patch upstream added comes with the mirror, the slack-desc is upstream's,
	# and the file it dropped is gone
	[ -f "$tracked/fix.patch" ]
	grep -qxF 'PKGNAM="yq"' "$tracked/slack-desc"
	[ ! -e "$tracked/notes" ]
}

@test "a package upstream does not carry is refused" {
	rm -rf "$upstream"
	run --separate-stderr run_gen 2.0.0
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"not at system/yq upstream"* ]]
}

@test "a package with no copy here yet is refused" {
	rm -rf "$tracked"
	run --separate-stderr run_gen 2.0.0
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"copy the package in first"* ]]
}
