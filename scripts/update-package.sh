#!/bin/bash
# Regenerate sbo/<category>/<prgnam>/ for <version>, the same way
# open-update-prs.yml does. Only touches the working tree.
#
# Usage: scripts/update-package.sh <prgnam> <version>

set -euo pipefail

# shellcheck disable=SC1091 # sibling lib.sh, checked separately
source "$(dirname "$(realpath "${BASH_SOURCE[0]}")")/lib.sh"

prgnam="${1:?usage: $0 <prgnam> <version>}"
version="${2:?usage: $0 <prgnam> <version>}"

conf="$PACKAGES_DIR/${prgnam}.conf"
[ -f "$conf" ] || die "no such package: $conf"
load_package_conf "$conf"

# Cached between local runs; CI starts from an empty cache each time.
upstream_dir="${XDG_CACHE_HOME:-$HOME/.cache}/slackbuilds/upstream"
"$SCRIPT_DIR/upstream-checkout.sh" "$upstream_dir"

# Generate aside so a failure leaves the tracked copy alone.
tmp_dir="$(mktemp -d)"
trap 'rm -rf "$tmp_dir"' EXIT
"$SCRIPT_DIR/generate-package.sh" "$prgnam" "$version" "$upstream_dir" "$tmp_dir"

out_dir="$SBO_DIR/${CATEGORY}/${PRGNAM}"
mkdir -p "$out_dir"
cp "$tmp_dir/${PRGNAM}.info" "$tmp_dir/${PRGNAM}.SlackBuild" "$out_dir/"
log "updated $out_dir"
