#!/usr/bin/env bats
# update-pr.yml's gen step: the directory it adopts from upstream, the files it
# rewrites for a release, and the BASE_COMMIT submit.yml later trusts.

load test_helper

setup() {
	dir="$(repo_copy)"
	# Ours sits under sbo/; upstream's is the checkout the step mirrors from.
	tracked="$dir/sbo/system/yq"
	upstream="$dir/upstream/system/yq"
	mkdir -p "$upstream"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-1.0.0.info" "$upstream/yq.info"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-1.0.0.SlackBuild" "$upstream/yq.SlackBuild"
	git -C "$dir/upstream" init -q .
	git -C "$dir/upstream" add -A
	git -C "$dir/upstream" -c user.email=t@t -c user.name=t commit -qm upstream
	# regenerate downloads the source; the wget stub serves this one.
	printf 'tarball payload\n' | gzip >"$dir/payload"
	export WGET_STUB_PAYLOAD="$dir/payload"
	export WGET_STUB_LOG="$dir/wget.calls"
	# Our copy tracks upstream's, which is where a run starts: the release it writes
	# is newer than both.
	# Our copy is upstream's, as it is after the last update PR was merged.
	rm -rf "$tracked"
	mkdir -p "$tracked"
	cp "$upstream/yq.info" "$upstream/yq.SlackBuild" "$tracked/"
	# A checkout, since the step asks git whether the mirror changed anything. The
	# upstream clone is not part of it.
	git -C "$dir" init -q .
	printf 'upstream/\n' >>"$dir/.git/info/exclude"
	git -C "$dir" add -A
	git -C "$dir" -c user.email=t@t -c user.name=t commit -qm base
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs)"
}

# A package's version and build, in its .info and its SlackBuild.
set_version() { # <dir> <version> <build>
	sed -i "s/^VERSION=.*/VERSION=\"$2\"/" "$1/yq.info"
	sed -i "s/^VERSION=\${VERSION:-.*/VERSION=\${VERSION:-$2}/" "$1/yq.SlackBuild"
	sed -i "s/^BUILD=\${BUILD:-.*/BUILD=\${BUILD:-$3}/" "$1/yq.SlackBuild"
}

# One output the gen step leaves for the action that opens the PR.
pr_output() { # <name>
	printf '%s\n' "$output" | section outputs | output_of "$1"
}

# The notification comment, or nothing. It is a heredoc output, so it does not read
# like the others.
comment_output() {
	printf '%s\n' "$output" | section outputs |
		sed -n '/^comment<<COMMENT_EOF$/,/^COMMENT_EOF$/p' | sed '1d;$d'
}

# Runs the gen step. The harness exits with the step's status, so `run run_gen`
# leaves it in $status.
run_gen() { # <version> [VAR=VALUE ...]
	local version="$1"
	shift
	run_step "$dir" update-pr.yml open-pr gen \
		PRGNAM=yq CATEGORY=system VERSION="$version" SBO_FORK=owner/sbo \
		RUNNER_TEMP="$BATS_TEST_TMPDIR" "$@"
}

@test "a release newer than upstream's is regenerated, and BASE_COMMIT recorded" {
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
	# and the PR the action opens is titled for what was written, with no callout:
	# upstream had not moved, only released
	[ "$(pr_output subject)" = "system/yq: Updated for version 1.1.0" ]
	[ "$(pr_output branch)" = update/yq ]
	[ -z "$(comment_output)" ]
}

@test "a release newer than upstream's resets the build to 1" {
	# upstream rebuilt its last release, so theirs is not 1 to begin with
	set_version "$upstream" 1.0.0 3
	run --separate-stderr run_gen 1.1.0
	[ "$status" -eq 0 ]
	grep -qxF 'BUILD=${BUILD:-1}' "$tracked/yq.SlackBuild"
}

@test "a release upstream has already taken leaves its copy standing" {
	# the release landed upstream first, while nobody was watching this side
	set_version "$upstream" 1.1.0 1
	run --separate-stderr run_gen 1.1.0
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"upstream is already at 1.1.0"* ]]
	# upstream's files, whole: its download block rather than a rewritten one
	grep -qxF 'VERSION="1.1.0"' "$tracked/yq.info"
	grep -qxF 'DOWNLOAD="x"' "$tracked/yq.info"
	# nothing was fetched, because nothing was written for a version upstream has
	[ ! -e "$dir/wget.calls" ]
	# the PR still opens, and the callout names where the copy came from
	[ "$(pr_output subject)" = "system/yq: Updated for version 1.1.0" ]
	[[ "$(comment_output)" == *"Upstream had moved to 1.1.0"* ]]
	grep -qF 'Upstream moved this package' "$BATS_TEST_TMPDIR/pr-body.md"
	# and it does not promise a submission that will not happen
	grep -qF 'finds nothing to submit' "$BATS_TEST_TMPDIR/pr-body.md"
	[[ "$(cat "$BATS_TEST_TMPDIR/pr-body.md")" != *"Merging submits"* ]]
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

@test "the version adopted is upstream's, not the one the event named" {
	# A late or redelivered event: it says 1.1.0, and upstream has moved to 1.2.0 by the
	# time the job runs. Contrived, but it is the only way to see the difference - when
	# the two agree, as they usually do, either number gives the same answer.
	set_version "$tracked" 1.0.0 9
	git -C "$dir" -c user.email=t@t -c user.name=t commit -qam rebuild
	set_version "$upstream" 1.2.0 1
	run --separate-stderr run_gen 1.1.0
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"upstream is already at 1.2.0"* ]]
	# the copy, the title and the build are 1.2.0's, not the 1.1.0 that was asked for;
	# build 9 was made for 1.0.0, so it does not follow either
	grep -qxF 'VERSION="1.2.0"' "$tracked/yq.info"
	grep -qxF 'BUILD=${BUILD:-1}' "$tracked/yq.SlackBuild"
	[ "$(pr_output subject)" = "system/yq: Updated for version 1.2.0" ]
	[ ! -e "$dir/wget.calls" ]
}

@test "the same version and build leave upstream's pair in place" {
	run --separate-stderr run_gen 1.0.0
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"nothing changed from upstream, nothing to open"* ]]
	grep -qxF 'VERSION="1.0.0"' "$tracked/yq.info"
	grep -qxF 'BUILD=${BUILD:-1}' "$tracked/yq.SlackBuild"
	[ ! -e "$dir/wget.calls" ]
	[[ "$stderr" == *"nothing changed from upstream, nothing to open"* ]]
	# nothing is handed to the action, which is skipped rather than asked to open a
	# PR with nothing in it
	[ -z "$(pr_output subject)" ]
	[ -z "$(pr_output branch)" ]
	[ "$(grep -c '^BASE_COMMIT=' "$dir/packages/yq.conf")" -eq 0 ]
}

@test "a rebuild upstream merged raises the build, and brings what it changed" {
	set_version "$upstream" 1.0.0 4
	# the rebuild was not only a bump: it carries a patch this repo does not have
	printf -- '--- a/x\n+++ b/x\n' >"$upstream/fix.patch"
	printf 'PKGNAM="yq"\n' >"$upstream/slack-desc"
	run --separate-stderr run_gen 1.0.0
	[ "$status" -eq 0 ]
	# upstream's build 4, not the 1 our copy had and not a reset to 1
	grep -qxF 'BUILD=${BUILD:-4}' "$tracked/yq.SlackBuild"
	# and the rest of the rebuild with it
	[ -f "$tracked/fix.patch" ]
	grep -qxF 'PKGNAM="yq"' "$tracked/slack-desc"
	[ ! -e "$dir/wget.calls" ]
}

@test "a build this repo is ahead on is not taken back down" {
	# a rebuild merged here and pushed upstream, still waiting there: our copy is at 9
	set_version "$tracked" 1.0.0 9
	git -C "$dir" -c user.email=t@t -c user.name=t commit -qam rebuild
	run --separate-stderr run_gen 1.0.0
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
