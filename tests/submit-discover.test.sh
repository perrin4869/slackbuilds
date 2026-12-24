#!/bin/bash
# submit.yml's discover step: which package directories a push touched. A patch
# added, a doinst.sh changed or a BUILD bumped is a change to submit even though
# the .info is untouched.

set -uo pipefail
# shellcheck source=tests/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# A repository with one commit behind us, so BEFORE..HEAD is a real range.
setup() {
    local dir
    dir="$(mktemp -d)"
    cp -r "$REPO_ROOT/scripts" "$REPO_ROOT/packages" "$REPO_ROOT/.github" "$dir/"
    mkdir -p "$dir/sbo/system/yq"
    cp "$REPO_ROOT/sbo/system/yq/yq.info" "$REPO_ROOT/sbo/system/yq/yq.SlackBuild" \
        "$dir/sbo/system/yq/"
    git -C "$dir" init -q .
    git -C "$dir" add -A
    git -C "$dir" -c user.email=t@t -c user.name=t commit -qm baseline
    printf '%s\n' "$dir"
}

discover() { # <dir> <before>
    env RUN_CWD="$1" python3 "$RUN_STEP" "$1/.github/workflows/submit.yml" discover list \
        BEFORE="$2" GITHUB_SHA="$(git -C "$1" rev-parse HEAD)" 2> /dev/null
}

commit() { # <dir> <message>
    git -C "$1" add -A
    git -C "$1" -c user.email=t@t -c user.name=t commit -qm "$2"
    git -C "$1" rev-parse HEAD
}

describe "a version bump is discovered"
dir="$(setup)"
before="$(git -C "$dir" rev-parse HEAD)"
sed -i 's/^VERSION=.*/VERSION="9.9.9"/' "$dir/sbo/system/yq/yq.info"
commit "$dir" bump > /dev/null
assert_eq "$(discover "$dir" "$before" | section output)" 'packages=["sbo/system/yq"]'

describe "a patch applied by the SlackBuild is discovered"
dir="$(setup)"
before="$(git -C "$dir" rev-parse HEAD)"
printf -- '--- a/x\n+++ b/x\n' > "$dir/sbo/system/yq/fix.patch"
printf '\n# apply our patch\ncat "$CWD/fix.patch" | patch -p1\n' >> "$dir/sbo/system/yq/yq.SlackBuild"
commit "$dir" patch > /dev/null
assert_eq "$(discover "$dir" "$before" | section output)" 'packages=["sbo/system/yq"]'

describe "a patch alone is not, since nothing carried it"
dir="$(setup)"
before="$(git -C "$dir" rev-parse HEAD)"
printf -- '--- a/x\n+++ b/x\n' > "$dir/sbo/system/yq/fix.patch"
commit "$dir" patch-only > /dev/null
assert_eq "$(discover "$dir" "$before" | section output)" "packages=[]"

describe "an added package is not a submission"
dir="$(setup)"
before="$(git -C "$dir" rev-parse HEAD)"
mkdir -p "$dir/sbo/system/yq2"
cp "$dir/sbo/system/yq/yq.info" "$dir/sbo/system/yq2/yq2.info"
cp "$dir/sbo/system/yq/yq.SlackBuild" "$dir/sbo/system/yq2/yq2.SlackBuild"
commit "$dir" added > /dev/null
assert_eq "$(discover "$dir" "$before" | section output)" "packages=[]"

describe "a BUILD bump alone is discovered"
dir="$(setup)"
before="$(git -C "$dir" rev-parse HEAD)"
sed -i 's/^BUILD=.*/BUILD=${BUILD:-2}/' "$dir/sbo/system/yq/yq.SlackBuild"
commit "$dir" build > /dev/null
assert_eq "$(discover "$dir" "$before" | section output)" 'packages=["sbo/system/yq"]'

describe "two packages in one push are both discovered, without duplicates"
dir="$(setup)"
# both packages have to exist before the range, or the second is an addition
mkdir -p "$dir/sbo/system/yq2"
cp "$dir/sbo/system/yq/yq.info" "$dir/sbo/system/yq2/yq2.info"
cp "$dir/sbo/system/yq/yq.SlackBuild" "$dir/sbo/system/yq2/yq2.SlackBuild"
commit "$dir" add yq2 > /dev/null
before="$(git -C "$dir" rev-parse HEAD)"
sed -i 's/^VERSION=.*/VERSION="9.9.9"/' "$dir/sbo/system/yq/yq.info"
sed -i 's/^VERSION=.*/VERSION="9.9.9"/' "$dir/sbo/system/yq2/yq2.info"
commit "$dir" bump both > /dev/null
out="$(discover "$dir" "$before" | section output)"
assert_eq "$out" 'packages=["sbo/system/yq","sbo/system/yq2"]'

describe "a pushed branch with no before-commit discovers nothing"
dir="$(setup)"
assert_eq "$(discover "$dir" "0000000000000000000000000000000000000000" | section output)" "packages=[]"

describe "a change outside the package tree discovers nothing"
dir="$(setup)"
before="$(git -C "$dir" rev-parse HEAD)"
printf 'note\n' > "$dir/README.md"
commit "$dir" readme > /dev/null
assert_eq "$(discover "$dir" "$before" | section output)" "packages=[]"

summary
