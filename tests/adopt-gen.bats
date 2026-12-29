#!/usr/bin/env bats
# adopt.yml's gen step: mirrors upstream's copy, keeps a build this repo is ahead
# on, and opens nothing when there is nothing to take.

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

run_adopt() { # [VAR=VALUE ...]
	run_step "$dir" adopt.yml adopt gen \
		PRGNAM=yq CATEGORY=system RUNNER_TEMP="$BATS_TEST_TMPDIR" "$@"
}

@test "adopting keeps upstream's copy whole when it moved on" {
	# upstream took the release while nobody was watching this side
	set_version "$upstream" 1.1.0 1
	run --separate-stderr run_adopt
	[ "$status" -eq 0 ]
	# upstream's files, whole: its download block rather than a rewritten one
	grep -qxF 'VERSION="1.1.0"' "$tracked/yq.info"
	grep -qxF 'DOWNLOAD="x"' "$tracked/yq.info"
	# nothing was fetched, because nothing was written
	[ ! -e "$dir/wget.calls" ]
	# the PR still opens, and the callout names where the copy came from
	[ "$(pr_output subject)" = "system/yq: Updated for version 1.1.0" ]
	[[ "$(comment_output)" == *"Upstream had moved to 1.1.0"* ]]
	grep -qF 'Upstream moved this package' "$BATS_TEST_TMPDIR/pr-body.md"
	# and it does not promise a submission that will not happen
	grep -qF 'finds nothing to submit' "$BATS_TEST_TMPDIR/pr-body.md"
	[[ "$(cat "$BATS_TEST_TMPDIR/pr-body.md")" != *"Merging submits"* ]]
}

@test "adopting with nothing to take opens nothing" {
	run --separate-stderr run_adopt
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"nothing changed from upstream, nothing to open"* ]]
	grep -qxF 'VERSION="1.0.0"' "$tracked/yq.info"
	grep -qxF 'BUILD=${BUILD:-1}' "$tracked/yq.SlackBuild"
	[ ! -e "$dir/wget.calls" ]
	# nothing is handed to the action, which is skipped rather than asked to open a
	# PR with nothing in it
	[ -z "$(pr_output subject)" ]
	[ -z "$(pr_output branch)" ]
	[ "$(grep -c '^BASE_COMMIT=' "$dir/packages/yq.conf")" -eq 0 ]
}

@test "adopting a rebuild upstream merged raises the build, and brings what it changed" {
	set_version "$upstream" 1.0.0 4
	# the rebuild was not only a bump: it carries a patch this repo does not have
	printf -- '--- a/x\n+++ b/x\n' >"$upstream/fix.patch"
	printf 'PKGNAM="yq"\n' >"$upstream/slack-desc"
	run --separate-stderr run_adopt
	[ "$status" -eq 0 ]
	# upstream's build 4, not the 1 our copy had and not a reset to 1
	grep -qxF 'BUILD=${BUILD:-4}' "$tracked/yq.SlackBuild"
	# and the rest of the rebuild with it
	[ -f "$tracked/fix.patch" ]
	grep -qxF 'PKGNAM="yq"' "$tracked/slack-desc"
	[ ! -e "$dir/wget.calls" ]
}

@test "adopting keeps a build this repo is ahead on" {
	# a rebuild merged here and pushed upstream, still waiting there: our copy is at 9
	set_version "$tracked" 1.0.0 9
	git -C "$dir" -c user.email=t@t -c user.name=t commit -qam rebuild
	run --separate-stderr run_adopt
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"keeping build 9"* ]]
	grep -qxF 'BUILD=${BUILD:-9}' "$tracked/yq.SlackBuild"
	# nothing else to take, so no PR: the tree already says what it should, and the
	# pending rebuild is left alone
	[ -z "$(pr_output subject)" ]
	[ "$(grep -c '^BASE_COMMIT=' "$dir/packages/yq.conf")" -eq 0 ]
	[ ! -e "$dir/wget.calls" ]
}

@test "a package upstream does not carry is refused" {
	rm -rf "$upstream"
	run --separate-stderr run_adopt
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"not at system/yq upstream"* ]]
}

@test "a package with no copy here yet is refused" {
	rm -rf "$tracked"
	run --separate-stderr run_adopt
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"copy the package in first"* ]]
}
