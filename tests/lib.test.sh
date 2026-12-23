#!/bin/bash
# The helpers every other script leans on: version comparison, tag extraction,
# .info reading, and the host -> provider mapping.

set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=scripts/lib.sh
source "$REPO_ROOT/scripts/lib.sh"

describe "version_gt compares numerically, not as text"
version_gt 11.2.20 11.2.9 && pass || fail "11.2.20 should beat 11.2.9"
version_gt 4.54.10 4.54.9 && pass || fail "4.54.10 should beat 4.54.9"
version_gt 1.10 1.9 && pass || fail "1.10 should beat 1.9"
version_gt 10.0 9.99 && pass || fail "10.0 should beat 9.99"

describe "version_gt is strict and directional"
version_gt 4.53.6 4.53.6 && fail "equal versions are not greater" || pass
version_gt 1.8.7 1.8.10 && fail "1.8.7 is not greater than 1.8.10" || pass
version_gt 1.8.10 1.8.7 && pass || fail "1.8.10 should beat 1.8.7"

describe "extract_version takes capture group 1"
assert_eq "$(extract_version 'v1.5.3' '^v([0-9.]+)$')" "1.5.3"
assert_eq "$(extract_version 'libtraceevent-1.8.7' '^libtraceevent-(1\.[0-8](\.[0-9]+)*)$')" "1.8.7"

describe "extract_version returns nothing when it cannot"
assert_eq "$(extract_version 'nonsense' '^v([0-9.]+)$')" ""
assert_eq "$(extract_version 'v1.5.3' '^v[0-9.]+$')" ""
# a '/' in the regex used to break the sed it was written with
assert_eq "$(extract_version 'a/b/1.2' '^a/b/([0-9.]+)$')" "1.2"

describe "info_get reads the quoted form only"
tmp="$(mktemp -d)"
printf 'PRGNAM="yq"\nVERSION="4.53.6"\nDOWNLOAD="x"\nMD5SUM="y"\n' > "$tmp/ok.info"
assert_eq "$(info_get "$tmp/ok.info" VERSION)" "4.53.6"
assert_eq "$(info_get "$tmp/ok.info" REQUIRES)" ""
printf 'VERSION=4.53.6\n' > "$tmp/bare.info"
assert_eq "$(info_get "$tmp/bare.info" VERSION)" "" "unquoted values are not read"
printf 'VERSION="4.53.6" \n' > "$tmp/spaced.info"
assert_eq "$(info_get "$tmp/spaced.info" VERSION)" "" "a trailing space breaks the anchor"

describe "provider_of maps the hosts with a tag API"
assert_eq "$(provider_of https://github.com/mikefarah/yq)" "github"
assert_eq "$(provider_of https://codeberg.org/helix-editor/helix)" "codeberg"
assert_eq "$(provider_of https://hg.sr.ht/~scoopta/wofi)" ""
assert_eq "$(provider_of https://git.kernel.org/pub/scm/x.git)" ""

describe "host_of is the inverse, and refuses what it does not know"
assert_eq "$(host_of github)" "https://github.com"
assert_eq "$(host_of codeberg)" "https://codeberg.org"
host_of gitlab > /dev/null 2>&1 && fail "gitlab is not a provider" || pass

describe "needs_polling is the complement of provider_of"
needs_polling https://github.com/a/b && fail "github has a tag API" || pass
needs_polling https://codeberg.org/a/b && fail "codeberg has a tag API" || pass
needs_polling https://hg.sr.ht/~x/y && pass || fail "hg.sr.ht needs polling"
needs_polling https://git.kernel.org/x.git && pass || fail "cgit needs polling"

summary
