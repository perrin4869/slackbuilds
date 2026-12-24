#!/usr/bin/env bats
# submit.yml's submit step: only a newer version or a higher build is submitted,
# the commit is authored by the package's maintainer, and the push always fails
# here at the fork (there is none), which is what "would submit" means.

bats_require_minimum_version 1.5.0
load support

setup() {
	dir="$(repo_copy_full)"
	mkdir -p "$dir/upstream/system/yq" "$dir/stub"
	cat >"$dir/stub/gh" <<'STUB'
#!/bin/bash
# upstream is at the version the test names in UPSTREAM_VERSION
case "$*" in
    *--include*) printf 'HTTP/2.0 200 OK\r\n\r\nPRGNAM="yq"\nVERSION="%s"\n' "${UPSTREAM_VERSION:-4.53.6}" ;;
    *) exit 0 ;;
esac
STUB
	chmod +x "$dir/stub/gh"
}

teardown() {
	rm -rf "$dir"
}

# Our copy is at <our_version>/<our_build>, upstream at <up_version>/<up_build>.
prepare() { # <our_version> <our_build> <up_version> <up_build>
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
	export UPSTREAM_VERSION="$3"
}

# The harness prints the step's exit status rather than returning it, so this
# hands it back as its own status and leaves the text in $output for the
# section reader.
submit() {
	local result rc
	result="$(run_step "$dir" submit.yml submit submit \
		PATH="$dir/stub:$BATS_TEST_DIRNAME/stubs:/usr/bin:/bin" \
		GITHUB_REPOSITORY=owner/repo SUBMIT_TOKEN=x GITHUB_TOKEN=x \
		SBO_FORK=owner/sbo PACKAGE=sbo/system/yq)"
	rc="$(printf '%s\n' "$result" | sed -n 's/^exit=//p')"
	printf '%s\n' "$result"
	return "$rc"
}

@test "a newer version is submitted" {
	prepare 4.54.3 1 4.53.6 1
	run submit
	# the push fails here, which is how far a submission gets without a fork
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"Authentication failed"* ]]
}

@test "a rebuild - same version, higher build - is submitted" {
	prepare 4.53.6 2 4.53.6 1
	run submit
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"Authentication failed"* ]]
}

@test "the same version and build fails the run" {
	prepare 4.53.6 1 4.53.6 1
	run submit
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"bump VERSION or BUILD"* ]]
	[[ "$output" == *FAILED* ]]
}

@test "a build behind upstream's fails the run" {
	prepare 4.53.6 1 4.53.6 3
	run submit
	[ "$status" -eq 1 ]
	[[ "$output" == *FAILED* ]]
}

@test "a package upstream does not have fails the run" {
	prepare 4.53.6 1 4.53.6 1
	cat >"$dir/stub/gh" <<'STUB'
#!/bin/bash
case "$*" in
    *--include*) printf 'HTTP/2.0 404 Not Found\r\n\r\n'; exit 1 ;;
    *) exit 0 ;;
esac
STUB
	chmod +x "$dir/stub/gh"
	run submit
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"new SlackBuilds go through the form"* ]]
	[[ "$output" == *FAILED* ]]
}

@test "the commit is authored by the package's maintainer" {
	prepare 4.54.3 1 4.53.6 1
	run submit
	[ "$(git -C "$dir/upstream" log -1 --format='%an <%ae>')" = \
		"Julian Grinblat <julian@dotcore.co.il>" ]
}

@test "a package without MAINTAINER or EMAIL fails instead of committing" {
	prepare 4.54.3 1 4.53.6 1
	sed -i '/^MAINTAINER=/d' "$dir/sbo/system/yq/yq.info"
	run submit
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"needs MAINTAINER and EMAIL"* ]]
}
