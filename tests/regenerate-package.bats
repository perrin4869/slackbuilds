#!/usr/bin/env bats
# regenerate-package.sh: the keys it owns in each file, and the guards that catch them
# not landing. A wget stub stands in for the source download.

load test_helper

setup() {
	dir="$BATS_TEST_TMPDIR/pkg"
	mkdir -p "$dir"
	cp -r "$BATS_TEST_DIRNAME/../scripts" "$BATS_TEST_DIRNAME/../packages" "$dir/"
	mkdir -p "$dir/upstream/system/yq" "$dir/out"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-1.0.0.info" "$dir/upstream/system/yq/yq.info"
	# regenerate downloads the source and hashes it; the wget stub serves this.
	printf 'tarball payload\n' | gzip >"$dir/payload"
	sed -i 's|^DOWNLOAD_URL=.*|DOWNLOAD_URL="https://example.invalid/payload-%VERSION%.tar.gz"|' \
		"$dir/packages/yq.conf"
	export WGET_STUB_PAYLOAD="$dir/payload"
	export WGET_STUB_LOG="$dir/wget.calls"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs)"
}

md5_of() { # <file> ; the checksum the .info should carry
	md5sum "$1" | cut -d' ' -f1
}

regenerate() { # [VAR=VALUE ...]
	env "$@" "$dir/scripts/regenerate-package.sh" yq 2.0.0 "$dir/upstream" "$dir/out"
}

@test "a version bump rewrites VERSION and resets BUILD to 1" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-7}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	run --separate-stderr regenerate
	[ "$status" -eq 0 ]
	grep -qF 'VERSION=${VERSION:-2.0.0}' "$dir/out/yq.SlackBuild"
	grep -qF 'BUILD=${BUILD:-1}' "$dir/out/yq.SlackBuild"
	grep -qF 'VERSION="2.0.0"' "$dir/out/yq.info"
	grep -qF "MD5SUM=\"$(md5_of "$dir/payload")\"" "$dir/out/yq.info"
	# and that is the URL it went and fetched
	[ "$(grep -c 'payload-2.0.0.tar.gz' "$dir/wget.calls")" -eq 1 ]
}

@test "a SlackBuild that writes BUILD outright is refused" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=7\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	run --separate-stderr regenerate
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"couldn't reset BUILD to 1"* ]]
}

@test "a SlackBuild without the VERSION line is refused" {
	printf '#!/bin/bash\nVERSION=1.0.0\n' >"$dir/upstream/system/yq/yq.SlackBuild"
	run --separate-stderr regenerate
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"couldn't rewrite the VERSION"* ]]
}

@test "a key the script does not own is carried over" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	printf 'DOWNLOAD_aarch64="https://example.invalid/aarch64"\n' \
		>>"$dir/upstream/system/yq/yq.info"
	run --separate-stderr regenerate
	[ "$status" -eq 0 ]
	grep -qF 'DOWNLOAD_aarch64="https://example.invalid/aarch64"' "$dir/out/yq.info"
}

@test "a DOWNLOAD spanning lines is replaced whole" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-continued-download.info" \
		"$dir/upstream/system/yq/yq.info"
	run --separate-stderr regenerate
	[ "$status" -eq 0 ]
	grep -qF 'DOWNLOAD="https://example.invalid/payload-2.0.0.tar.gz"' "$dir/out/yq.info"
	# the continuation is gone with the value it belonged to
	! grep -qF 'mirror' "$dir/out/yq.info"
}

@test "the rust strategy contributes its own download block" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	echo "STRATEGY=rust" >>"$dir/packages/yq.conf"
	# rust-info.sh fetches crates; stand in for the block it prints.
	cat >"$dir/scripts/rust-info.sh" <<'STUB'
#!/bin/bash
printf 'DOWNLOAD="https://example.invalid/crate-1 \\\n'
printf '        https://example.invalid/crate-2"\n'
printf 'MD5SUM="aaa \\\n        bbb"\n'
printf 'DOWNLOAD_x86_64=""\nMD5SUM_x86_64=""\n'
STUB
	run --separate-stderr regenerate
	[ "$status" -eq 0 ]
	grep -qF 'https://example.invalid/crate-2' "$dir/out/yq.info"
	grep -qF 'MD5SUM="aaa \' "$dir/out/yq.info"
	# what the strategy does not own still comes from upstream's copy
	grep -qF 'VERSION="2.0.0"' "$dir/out/yq.info"
	grep -qF 'REQUIRES="google-go-lang"' "$dir/out/yq.info"
	grep -qF 'MAINTAINER="Julian Grinblat"' "$dir/out/yq.info"
}

@test "an x86_64-only package upstream keeps its pair" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-x86_64-only.info" "$dir/upstream/system/yq/yq.info"
	run --separate-stderr regenerate
	[ "$status" -eq 0 ]
	grep -qxF 'DOWNLOAD="UNSUPPORTED"' "$dir/out/yq.info"
	grep -qxF 'MD5SUM=""' "$dir/out/yq.info"
	grep -qxF 'DOWNLOAD_x86_64="https://example.invalid/payload-2.0.0.tar.gz"' "$dir/out/yq.info"
	grep -qxF "MD5SUM_x86_64=\"$(md5_of "$dir/payload")\"" "$dir/out/yq.info"
}

@test "a separate x86_64 tarball upstream is refused" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	sed -i 's|^DOWNLOAD_x86_64=.*|DOWNLOAD_x86_64="https://example.invalid/other-amd64.tar.gz"|' \
		"$dir/upstream/system/yq/yq.info"
	run --separate-stderr regenerate
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"separate x86_64 tarball"* ]]
}

@test "an owned key missing from upstream's .info fails the run" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	# the pair the merge wants to write is not there to replace
	cat >"$dir/upstream/system/yq/yq.info" <<'INFO'
PRGNAM="yq"
VERSION="1.0.0"
HOMEPAGE="h"
DOWNLOAD="x"
MD5SUM="y"
REQUIRES=""
MAINTAINER="m"
EMAIL="e"
INFO
	run --separate-stderr regenerate
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"missing in .info: DOWNLOAD_x86_64"* ]]
}

@test "a DOWNLOAD_URL without the version placeholder is refused" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	sed -i 's|^DOWNLOAD_URL=.*|DOWNLOAD_URL="https://example.invalid/payload.tar.gz"|' \
		"$dir/packages/yq.conf"
	run --separate-stderr regenerate
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"no %VERSION%"* ]]
}

@test "a download that is not an archive fails the run" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	# a mirror answering 200 with a page instead of the tarball
	printf '<!doctype html><title>Not here</title>\n' >"$dir/payload"
	run --separate-stderr regenerate
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"did not serve an archive"* ]]
}

@test "a download that fails fails the run" {
	printf '#!/bin/bash\nVERSION=${VERSION:-1.0.0}\nBUILD=${BUILD:-1}\n' \
		>"$dir/upstream/system/yq/yq.SlackBuild"
	run --separate-stderr regenerate WGET_STUB_FAIL="connection reset"
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"failed to download"* ]]
}

@test "a missing upstream package is refused" {
	rm -rf "$dir/upstream"
	run --separate-stderr regenerate
	[ "$status" -eq 1 ]
	[[ "$stderr" == *"missing yq.info"* ]]
}
