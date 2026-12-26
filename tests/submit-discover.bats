#!/usr/bin/env bats
# submit.yml's discover step: which package directories a push touched. Only a
# modified .info or .SlackBuild counts, since VERSION and BUILD live there.

load test_helper

setup() {
	dir="$(repo_copy_full)"
	git -C "$dir" init -q .
	git -C "$dir" add -A
	git -C "$dir" -c user.email=t@t -c user.name=t commit -qm baseline
}

before() {
	git -C "$dir" rev-parse HEAD
}

commit() { # <message>
	git -C "$dir" add -A
	git -C "$dir" -c user.email=t@t -c user.name=t commit -qm "$1"
	git -C "$dir" rev-parse HEAD
}

discover() { # <before>
	run_step "$dir" submit.yml discover list BEFORE="$1" \
		GITHUB_SHA="$(git -C "$dir" rev-parse HEAD)"
}

@test "a version bump is discovered" {
	base="$(before)"
	sed -i 's/^VERSION=.*/VERSION="9.9.9"/' "$dir/sbo/system/yq/yq.info"
	commit bump
	run discover "$base"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == ["sbo/system/yq"]' >/dev/null
}

@test "a patch applied by the SlackBuild is discovered" {
	base="$(before)"
	printf -- '--- a/x\n+++ b/x\n' >"$dir/sbo/system/yq/fix.patch"
	printf '\n# apply our patch\ncat "$CWD/fix.patch" | patch -p1\n' \
		>>"$dir/sbo/system/yq/yq.SlackBuild"
	commit patch
	run discover "$base"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == ["sbo/system/yq"]' >/dev/null
}

@test "a patch alone is not, since nothing carried it" {
	base="$(before)"
	printf -- '--- a/x\n+++ b/x\n' >"$dir/sbo/system/yq/fix.patch"
	commit patch-only
	run discover "$base"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == []' >/dev/null
}

@test "an added package is not a submission" {
	base="$(before)"
	mkdir -p "$dir/sbo/system/yq2"
	cp "$dir/sbo/system/yq/yq.info" "$dir/sbo/system/yq2/yq2.info"
	cp "$dir/sbo/system/yq/yq.SlackBuild" "$dir/sbo/system/yq2/yq2.SlackBuild"
	commit added
	run discover "$base"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == []' >/dev/null
}

@test "a BUILD bump alone is discovered" {
	base="$(before)"
	sed -i 's/^BUILD=.*/BUILD=${BUILD:-2}/' "$dir/sbo/system/yq/yq.SlackBuild"
	commit build
	run discover "$base"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == ["sbo/system/yq"]' >/dev/null
}

@test "two packages in one push are both discovered, without duplicates" {
	# both must exist before the range, or the second is an addition
	mkdir -p "$dir/sbo/system/yq2"
	cp "$dir/sbo/system/yq/yq.info" "$dir/sbo/system/yq2/yq2.info"
	cp "$dir/sbo/system/yq/yq.SlackBuild" "$dir/sbo/system/yq2/yq2.SlackBuild"
	commit "add yq2"
	base="$(before)"
	sed -i 's/^VERSION=.*/VERSION="9.9.9"/' "$dir/sbo/system/yq/yq.info"
	sed -i 's/^VERSION=.*/VERSION="9.9.9"/' "$dir/sbo/system/yq2/yq2.info"
	commit "bump both"
	run discover "$base"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == ["sbo/system/yq","sbo/system/yq2"]' >/dev/null
}

@test "a pushed branch with no before-commit discovers nothing" {
	run discover 0000000000000000000000000000000000000000
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == []' >/dev/null
}

@test "a change outside the package tree discovers nothing" {
	base="$(before)"
	printf 'note\n' >"$dir/README.md"
	commit readme
	run discover "$base"
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | section output | output_of packages | jq -e 'sort == []' >/dev/null
}
