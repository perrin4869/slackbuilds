#!/usr/bin/env bats
# The helpers every other script leans on: version comparison, tag extraction,
# .info reading, and the host -> provider mapping.

load test_helper

setup() {
	# shellcheck source=scripts/lib.sh
	source "$BATS_TEST_DIRNAME/../scripts/lib.sh"
}

@test "version_gt compares multi-digit components numerically" {
	version_gt 11.2.20 11.2.9
	version_gt 4.54.10 4.54.9
	version_gt 1.10 1.9
	version_gt 10.0 9.99
}

@test "version_gt is strict and directional" {
	run version_gt 4.53.6 4.53.6
	[ "$status" -eq 1 ]
	run version_gt 1.8.7 1.8.10
	[ "$status" -eq 1 ]
	version_gt 1.8.10 1.8.7
}

@test "extract_version takes capture group 1" {
	[ "$(extract_version 'v1.5.3' '^v([0-9.]+)$')" = "1.5.3" ]
	[ "$(extract_version 'libtraceevent-1.8.7' '^libtraceevent-(1\.[0-8](\.[0-9]+)*)$')" = "1.8.7" ]
	# a '/' in the regex needs no escaping
	[ "$(extract_version 'a/b/1.2' '^a/b/([0-9.]+)$')" = "1.2" ]
}

@test "extract_version returns nothing for a tag it does not track" {
	[ -z "$(extract_version 'nonsense' '^v([0-9.]+)$')" ]
	[ -z "$(extract_version 'v1.5.3-rc1' '^v([0-9.]+)$')" ]
}

@test "extract_version refuses a regex with no capture group" {
	run --separate-stderr extract_version 'v1.5.3' '^v[0-9.]+$'
	[ "$status" -ne 0 ]
	[[ "$stderr" == *"no capture group"* ]]
}

@test "info_get reads a quoted value, or nothing" {
	fixture_dir="$BATS_TEST_DIRNAME/fixtures"
	[ "$(info_get "$fixture_dir/yq-4.53.6.info" VERSION)" = "4.53.6" ]
	[ -z "$(info_get "$fixture_dir/yq-4.53.6.info" NOT_A_KEY)" ]
	[ -z "$(info_get "$fixture_dir/unquoted.info" VERSION)" ]
	[ -z "$(info_get "$fixture_dir/spaced.info" VERSION)" ]
}

@test "info_get joins a value continued over lines" {
	info="$BATS_TEST_DIRNAME/fixtures/clusterssh.info"
	value="$(info_get "$info" REQUIRES)"
	# All twelve names arrive, the last one from the final line of the value.
	[ "$(printf '%s' "$value" | wc -w)" -eq 12 ]
	[[ "$value" == *perl-X11-Protocol-Other ]]
	# The indentation the continuation left between two of them is still there.
	[[ "$value" == *"perl-CPAN-Changes             perl-tk"* ]]
	# The keys on the far side of the continuation are still read.
	[ "$(info_get "$info" VERSION)" = "4.19" ]
	[ "$(info_get "$info" MAINTAINER)" = "Michel A. Begue" ]
}

@test "provider_of maps the hosts with a tag API" {
	[ "$(provider_of https://github.com/mikefarah/yq)" = github ]
	[ "$(provider_of https://codeberg.org/helix-editor/helix)" = codeberg ]
	[ -z "$(provider_of https://hg.sr.ht/~scoopta/wofi)" ]
	[ -z "$(provider_of https://git.kernel.org/pub/scm/x.git)" ]
}

@test "host_of inverts provider_of and refuses what it does not know" {
	[ "$(host_of github)" = https://github.com ]
	[ "$(host_of codeberg)" = https://codeberg.org ]
	run host_of gitlab
	[ "$status" -eq 1 ]
}

@test "needs_polling is the complement of provider_of" {
	run needs_polling https://github.com/a/b
	[ "$status" -eq 1 ]
	run needs_polling https://codeberg.org/a/b
	[ "$status" -eq 1 ]
	needs_polling https://hg.sr.ht/~x/y
	needs_polling https://git.kernel.org/x.git
}

@test "build_of reads the number out of BUILD=\${BUILD:-N}" {
	fixture_dir="$BATS_TEST_DIRNAME/fixtures"
	[ "$(build_of "$fixture_dir/build-default.SlackBuild")" = 7 ]
	run build_of "$fixture_dir/build-literal.SlackBuild"
	[ "$status" -eq 1 ]
}
