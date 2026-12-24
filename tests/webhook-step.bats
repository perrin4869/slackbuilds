#!/usr/bin/env bats
# webhook.yml's check step: which package a payload maps to, what the matrix
# carries, and the two cases that must fail the run.

bats_require_minimum_version 1.5.0
load support

setup() {
	dir="$(repo_copy_full)"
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
	export GH_STUB="$dir/gh-scenario"
	export UPSTREAM_INFO='PRGNAM="yq"
VERSION="4.53.6"'
	export PATH="$BATS_TEST_DIRNAME/stubs:$PATH"
}

teardown() {
	rm -rf "$dir"
}

# The harness prints the step's exit status; hand it back as this function's.
webhook() { # <project> <version>
	local result rc
	result="$(env PROVIDER=github PROJECT="$1" VERSION="$2" GH_TOKEN=x \
		GITHUB_REPOSITORY=owner/repo \
		python3 "$BATS_TEST_DIRNAME/harness/run_step.py" \
		"$dir/.github/workflows/webhook.yml" webhook webhook)"
	rc="$(printf '%s\n' "$result" | sed -n 's/^exit=//p')"
	printf '%s\n' "$result"
	return "$rc"
}

@test "a release for a tracked package proposes it" {
	run webhook mikefarah/yq v4.55.1
	[ "$status" -eq 0 ]
	[[ "$(printf '%s\n' "$output" | section output)" == *'"prgnam":"yq"'* ]]
	[[ "$(printf '%s\n' "$output" | section output)" == *'"version":"4.55.1"'* ]]
	[[ "$(printf '%s\n' "$output" | section summary)" == *NEEDS_UPDATE* ]]
}

@test "a tag that is not a version we track is reported, not proposed" {
	run webhook mikefarah/yq bogus-tag
	[ "$status" -eq 0 ]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UNRESOLVED* ]]
	[ "$(printf '%s\n' "$output" | section output)" = "matrix=[]" ]
}

@test "a project no conf claims fails the run" {
	run webhook nobody/nothing v1.0.0
	[ "$status" -eq 1 ]
	[[ "$(printf '%s\n' "$output" | section stderr)" == *"no package has nobody/nothing on github"* ]]
	[[ "$(printf '%s\n' "$output" | section summary)" == *UNMATCHED* ]]
}

@test "two confs on one project each get an entry" {
	cp "$dir/packages/yq.conf" "$dir/packages/yq-variant.conf"
	sed -i 's/^PRGNAM=yq$/PRGNAM=yq-variant/' "$dir/packages/yq-variant.conf"
	cp -r "$dir/sbo/system/yq" "$dir/sbo/system/yq-variant"
	cp "$dir/sbo/system/yq-variant/yq.info" "$dir/sbo/system/yq-variant/yq-variant.info"
	cp "$dir/sbo/system/yq-variant/yq.SlackBuild" "$dir/sbo/system/yq-variant/yq-variant.SlackBuild"
	run webhook mikefarah/yq v4.55.1
	[ "$status" -eq 0 ]
	[[ "$(printf '%s\n' "$output" | section output)" == *'"prgnam":"yq-variant"'* ]]
	[[ "$(printf '%s\n' "$output" | section output)" == *'"prgnam":"yq"'* ]]
}
