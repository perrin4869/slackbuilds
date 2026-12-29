#!/usr/bin/env bats
# rust-info.sh: the DOWNLOAD/MD5SUM block it prints, and the caller's directory left
# as it was. It used to work in the caller's directory and delete any DEBUG and
# CRATES it found there.

load test_helper

setup() {
	dir="$(repo_copy)"
	# shellcheck disable=SC2155  # with_stubs only prints
	export PATH="$(with_stubs)"

	# Run from a directory that already holds the two it used to delete.
	work="$BATS_TEST_TMPDIR/work"
	mkdir -p "$work/DEBUG" "$work/CRATES"
	echo notes >"$work/DEBUG/notes"
	echo mine >"$work/CRATES/mine.crate"

	# The tarball the stub serves, holding a Cargo.lock that names one crate; the
	# checksum is of the crate payload, which is what the stub writes for it.
	export WGET_STUB_CRATE_PAYLOAD="$BATS_TEST_TMPDIR/serde-1.0.200.crate"
	printf 'crate payload\n' >"$WGET_STUB_CRATE_PAYLOAD"
	sum="$(sha256sum "$WGET_STUB_CRATE_PAYLOAD" | cut -d' ' -f-1)"
	mkdir -p "$BATS_TEST_TMPDIR/src/yq-1.0.0"
	cat >"$BATS_TEST_TMPDIR/src/yq-1.0.0/Cargo.lock" <<LOCK
[[package]]
name = "yq"
version = "1.0.0"

[[package]]
name = "serde"
version = "1.0.200"
checksum = "$sum"
LOCK
	tar -C "$BATS_TEST_TMPDIR/src" -czf "$BATS_TEST_TMPDIR/payload" yq-1.0.0
	export WGET_STUB_PAYLOAD="$BATS_TEST_TMPDIR/payload"
}

rust_info() { # [VAR=VALUE ...]
	env "$@" URL=https://example.invalid/yq-1.0.0.tar.gz bash "$dir/scripts/rust-info.sh"
}

@test "the block names the tarball, the crate, and their checksums" {
	cd "$work" || return 1
	run --separate-stderr rust_info
	[ "$status" -eq 0 ]
	printf '%s\n' "$output" | grep -qF 'DOWNLOAD="https://example.invalid/yq-1.0.0.tar.gz \'
	printf '%s\n' "$output" | grep -qF 'https://static.crates.io/crates/serde/serde-1.0.200.crate'
	printf '%s\n' "$output" | grep -qF "MD5SUM=\"$(md5sum "$WGET_STUB_PAYLOAD" | cut -d' ' -f-1) \\"
	printf '%s\n' "$output" | grep -qxF 'DOWNLOAD_x86_64=""'
	printf '%s\n' "$output" | grep -qxF 'MD5SUM_x86_64=""'

}

@test "the caller's directory keeps what it had, and gains nothing" {
	cd "$work" || return 1
	run --separate-stderr rust_info
	[ "$status" -eq 0 ]
	[ -f "$work/DEBUG/notes" ]
	[ -f "$work/CRATES/mine.crate" ]
	[ "$(ls -A "$work" | sort | tr '\n' ' ')" = "CRATES DEBUG " ]
}

@test "a download that fails leaves nothing behind" {
	cd "$work" || return 1
	run --separate-stderr rust_info WGET_STUB_FAIL="connection reset"
	[ "$status" -eq 1 ]
	[ -f "$work/DEBUG/notes" ]
	[ "$(ls -A "$work" | sort | tr '\n' ' ')" = "CRATES DEBUG " ]
}
