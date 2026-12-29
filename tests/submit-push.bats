#!/usr/bin/env bats
# submit.yml's submit step: only a newer version or a higher build is submitted,
# the commit is authored by the package's maintainer, and the push always fails
# here at the fork (there is none), which is what "would submit" means.

load test_helper

setup() {
	dir="$(repo_copy)"
	mkdir -p "$dir/upstream/system/yq"
}

# Our copy is at <our_version>/<our_build>, upstream at <up_version>/<up_build>.
with_versions() { # <our_version> <our_build> <up_version> <up_build>
	printf '#!/bin/bash\nVERSION=${VERSION:-%s}\nBUILD=${BUILD:-%s}\n' "$3" "$4" \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	printf 'PRGNAM="yq"\nVERSION="%s"\nHOMEPAGE="h"\nREQUIRES=""\nMAINTAINER="Julian Grinblat"\nEMAIL="julian@dotcore.co.il"\nDOWNLOAD="u"\nMD5SUM="d"\n' \
		"$3" >"$dir/upstream/system/yq/yq.info"
	sed -i "s/^VERSION=.*/VERSION=\"$1\"/" "$dir/sbo/system/yq/yq.info"
	sed -i "s/^VERSION=.*/VERSION=\${VERSION:-$1}/;s/^BUILD=.*/BUILD=\${BUILD:-$2}/" \
		"$dir/sbo/system/yq/yq.SlackBuild"
	git -C "$dir/upstream" init -q .
	git -C "$dir/upstream" add -A
	git -C "$dir/upstream" -c user.email=t@t -c user.name=t commit -qm base
	git -C "$dir/upstream" remote add origin "$dir/upstream"
	sed -i "/^BASE_COMMIT=/d" "$dir/packages/yq.conf"
	printf 'BASE_COMMIT=%s\n' "$(git -C "$dir/upstream" rev-parse HEAD)" >>"$dir/packages/yq.conf"
	GH_STUB_INFO="$(printf 'PRGNAM="yq"\nVERSION="%s"\n' "$3")"
	export GH_STUB_INFO
}

# The harness exits with the step's status, so `run submit` leaves it in $status.
submit() {
	run_step "$dir" submit.yml submit push \
		PATH="$(with_stubs)" \
		GITHUB_REPOSITORY=owner/repo SUBMIT_TOKEN=x GITHUB_TOKEN=x \
		SBO_FORK=owner/sbo PACKAGE=sbo/system/yq
}

@test "a newer version is submitted" {
	with_versions 4.54.3 1 4.53.6 1
	run --separate-stderr submit
	# the push is where it stops without a fork, which is as far as "submitted" goes
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"could not ask the fork"* ]]
}

@test "a rebuild - same version, higher build - is submitted" {
	with_versions 4.53.6 2 4.53.6 1
	run --separate-stderr submit
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"could not ask the fork"* ]]
}

@test "a downgrade is submitted, and titled as one" {
	with_versions 1.11.4 1 2.0.0 1
	run --separate-stderr submit
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"could not ask the fork"* ]]
	[ "$(git -C "$dir/upstream" log -1 --format='%s')" = \
		"system/yq: Downgraded to version 1.11.4" ]
}

@test "the same version and build fails the run" {
	with_versions 4.53.6 1 4.53.6 1
	run --separate-stderr submit
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"bump VERSION or BUILD"* ]]
	[[ "$output" == *FAILED* ]]
}

@test "a copy that is upstream's already has nothing to submit" {
	with_versions 4.53.6 1 4.53.6 1
	# what a merged adoption PR leaves behind: our copy is upstream's, byte for byte
	cp "$dir/sbo/system/yq/"* "$dir/upstream/system/yq/"
	run --separate-stderr submit
	[ "$status" -eq 0 ]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UP_TO_DATE* ]]
	# and it stopped there: the fork was never asked for anything
	[[ "$stderr" != *"could not ask the fork"* ]]
}

@test "a build behind upstream's fails the run" {
	with_versions 4.53.6 1 4.53.6 3
	run --separate-stderr submit
	[ "$status" -eq 1 ]
	[[ "$output" == *FAILED* ]]
}

@test "a package upstream does not have fails the run" {
	with_versions 4.53.6 1 4.53.6 1
	export GH_STUB_STATUS=404
	run --separate-stderr submit
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"new SlackBuilds go through the form"* ]]
	[[ "$output" == *FAILED* ]]
}

@test "the commit is authored by the package's maintainer" {
	with_versions 4.54.3 1 4.53.6 1
	run --separate-stderr submit
	[ "$status" -eq 1 ]
	[ "$(git -C "$dir/upstream" log -1 --format='%an <%ae>')" = \
		"Julian Grinblat <julian@dotcore.co.il>" ]
}

@test "a package without MAINTAINER or EMAIL fails instead of committing" {
	with_versions 4.54.3 1 4.53.6 1
	sed -i '/^MAINTAINER=/d' "$dir/sbo/system/yq/yq.info"
	run --separate-stderr submit
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"needs MAINTAINER and EMAIL"* ]]
}
