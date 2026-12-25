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
	# a '/' in the regex used to break the sed this was written with
	[ "$(extract_version 'a/b/1.2' '^a/b/([0-9.]+)$')" = "1.2" ]
}

@test "extract_version returns nothing when it cannot extract" {
	[ -z "$(extract_version 'nonsense' '^v([0-9.]+)$')" ]
	[ -z "$(extract_version 'v1.5.3' '^v[0-9.]+$')" ]
}

@test "info_get reads a quoted value, or nothing" {
	printf 'PRGNAM="yq"\nVERSION="4.53.6"\nDOWNLOAD="x"\nMD5SUM="y"\n' >"$BATS_TEST_TMPDIR/ok.info"
	[ "$(info_get "$BATS_TEST_TMPDIR/ok.info" VERSION)" = "4.53.6" ]
	[ -z "$(info_get "$BATS_TEST_TMPDIR/ok.info" REQUIRES)" ]

	printf 'VERSION=4.53.6\n' >"$BATS_TEST_TMPDIR/bare.info"
	[ -z "$(info_get "$BATS_TEST_TMPDIR/bare.info" VERSION)" ]

	printf 'VERSION="4.53.6" \n' >"$BATS_TEST_TMPDIR/spaced.info"
	[ -z "$(info_get "$BATS_TEST_TMPDIR/spaced.info" VERSION)" ]
}

@test "info_get joins a value continued over lines" {
	cat >"$BATS_TEST_TMPDIR/cont.info" <<'INFO'
PRGNAM="ClusterSSH"
VERSION="4.19"
REQUIRES="perl-Try-Tiny perl-File-Which \
            perl-tk perl-Test-Trap \
            perl-Sort-Naturally"
MAINTAINER="Michel A. Begue"
INFO
	# The shell drops the backslash with the newline and keeps the indentation, so
	# the value carries runs of spaces; compare it as words.
	read -r -a deps <<<"$(info_get "$BATS_TEST_TMPDIR/cont.info" REQUIRES)"
	[ "${deps[*]}" = "perl-Try-Tiny perl-File-Which perl-tk perl-Test-Trap perl-Sort-Naturally" ]
	# The keys on the far side of the continuation are still read.
	[ "$(info_get "$BATS_TEST_TMPDIR/cont.info" VERSION)" = "4.19" ]
	[ "$(info_get "$BATS_TEST_TMPDIR/cont.info" MAINTAINER)" = "Michel A. Begue" ]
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
	printf '#!/bin/bash\nBUILD=${BUILD:-7}\n' >"$BATS_TEST_TMPDIR/with"
	[ "$(build_of "$BATS_TEST_TMPDIR/with")" = 7 ]

	printf '#!/bin/bash\nBUILD=7\n' >"$BATS_TEST_TMPDIR/literal"
	run build_of "$BATS_TEST_TMPDIR/literal"
	[ "$status" -eq 1 ]
}
