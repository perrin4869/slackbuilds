#!/usr/bin/env bats
# update-pr.yml's gen step: the directory it adopts from upstream, the files it
# rewrites for a release, and the BASE_COMMIT submit.yml later trusts.

load test_helper

setup() {
	dir="$(repo_copy)"
	mkdir -p "$dir/upstream/system/yq"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-1.0.0.info" "$dir/upstream/system/yq/yq.info"
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-4}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	git -C "$dir/upstream" init -q .
	git -C "$dir/upstream" add -A
	git -C "$dir/upstream" -c user.email=t@t -c user.name=t commit -qm upstream
	# regenerate downloads the source; the wget stub serves this one.
	printf 'tarball payload\n' | gzip >"$dir/payload"
	export WGET_STUB_PAYLOAD="$dir/payload"
	export WGET_STUB_LOG="$dir/wget.calls"
	# Our copy is the release before upstream's, as it is when a run writes the next
	# one; the fixture above is what upstream ships.
	copy_at 0.9.0 1
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs)"
}

# Our copy of the package, left as a previous run would have: <version> <build>.
copy_at() {
	sed -i "s/^VERSION=.*/VERSION=\"$1\"/" "$dir/sbo/system/yq/yq.info"
	sed -i "s/^VERSION=\${VERSION:-.*/VERSION=\${VERSION:-$1}/" \
		"$dir/sbo/system/yq/yq.SlackBuild"
	sed -i "s/^BUILD=\${BUILD:-.*/BUILD=\${BUILD:-$2}/" "$dir/sbo/system/yq/yq.SlackBuild"
}

gen() { # <version> [VAR=VALUE ...]
	local version="$1"
	shift
	run_step "$dir" update-pr.yml open-pr gen \
		PRGNAM=yq CATEGORY=system VERSION="$version" SBO_FORK=owner/sbo \
		RUNNER_TEMP="$BATS_TEST_TMPDIR" "$@"
}

@test "a release newer than upstream's is regenerated, and BASE_COMMIT recorded" {
	run --separate-stderr gen 2.0.0
	[ "$status" -eq 0 ]
	grep -qxF 'VERSION="2.0.0"' "$dir/sbo/system/yq/yq.info"
	grep -qxF 'BUILD=${BUILD:-1}' "$dir/sbo/system/yq/yq.SlackBuild"
	# what submit.yml re-checks before pushing
	grep -qF "BASE_COMMIT=$(git -C "$dir/upstream" rev-parse HEAD)" \
		"$dir/packages/yq.conf"
	# the source was fetched, because this one was written rather than adopted
	grep -qF 'yq-2.0.0.tar.gz' "$dir/wget.calls"
}

@test "a release upstream already has leaves its copy standing" {
	run --separate-stderr gen 1.0.0
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"upstream is already at 1.0.0"* ]]
	# upstream's files, whole: its BUILD, and its download block rather than a
	# rewritten one
	grep -qxF 'VERSION="1.0.0"' "$dir/sbo/system/yq/yq.info"
	grep -qxF 'DOWNLOAD="x"' "$dir/sbo/system/yq/yq.info"
	grep -qxF 'BUILD=${BUILD:-4}' "$dir/sbo/system/yq/yq.SlackBuild"
	# nothing was fetched, because nothing was written for a version upstream has
	[ ! -e "$dir/wget.calls" ]
}

@test "the same version and build leave upstream's pair in place" {
	copy_at 1.0.0 4
	run --separate-stderr gen 1.0.0
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"upstream is already at 1.0.0"* ]]
	grep -qxF 'VERSION="1.0.0"' "$dir/sbo/system/yq/yq.info"
	grep -qxF 'BUILD=${BUILD:-4}' "$dir/sbo/system/yq/yq.SlackBuild"
	[ ! -e "$dir/wget.calls" ]
}

@test "a rebuild upstream merged raises the build" {
	copy_at 1.0.0 3
	run --separate-stderr gen 1.0.0
	[ "$status" -eq 0 ]
	# upstream's build 4, not the 3 our copy had and not a reset to 1
	grep -qxF 'BUILD=${BUILD:-4}' "$dir/sbo/system/yq/yq.SlackBuild"
	[ ! -e "$dir/wget.calls" ]
}

@test "a build upstream went back to lowers ours" {
	copy_at 1.0.0 9
	run --separate-stderr gen 1.0.0
	[ "$status" -eq 0 ]
	# upstream is the copy of record, so its build stands even going down
	grep -qxF 'BUILD=${BUILD:-4}' "$dir/sbo/system/yq/yq.SlackBuild"
	[ ! -e "$dir/wget.calls" ]
}

@test "a release upstream has gone past stands at upstream's version" {
	sed -i 's/^VERSION=.*/VERSION="1.2.0"/' "$dir/upstream/system/yq/yq.info"
	sed -i 's/^VERSION=\${VERSION:-.*/VERSION=\${VERSION:-1.2.0}/' \
		"$dir/upstream/system/yq/yq.SlackBuild"
	run --separate-stderr gen 1.1.0
	[ "$status" -eq 0 ]
	[[ "$stderr" == *"upstream is already at 1.2.0"* ]]
	grep -qxF 'VERSION="1.2.0"' "$dir/sbo/system/yq/yq.info"
	[ ! -e "$dir/wget.calls" ]
}

@test "a package upstream does not carry is refused" {
	rm -rf "$dir/upstream/system/yq"
	run --separate-stderr gen 2.0.0
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"not at system/yq upstream"* ]]
}

@test "a package with no copy here yet is refused" {
	rm -rf "$dir/sbo/system/yq"
	run --separate-stderr gen 2.0.0
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"copy the package in first"* ]]
}
