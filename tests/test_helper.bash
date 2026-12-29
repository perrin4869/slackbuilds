# Fixtures shared by the tests, loaded with `load test_helper`.
#
# Names in capitals are the contract the stubs read from the environment -
# <TOOL>_STUB_<what it sets>, like $GH_STUB_INFO or $NVCHECKER_STUB_VER;
# everything else is a test-local.

# The tests make their own repositories, so the caller's environment must not reach
# them: commit signing and hooks, a signing key on a hardware token, a ~/.ssh/config
# with a ProxyCommand, a ~/.netrc. A throwaway HOME and config directory cover the
# files; git reads identity, config and transport from the environment ahead of any
# file, so the GIT_* variables go too. GIT_CONFIG_NOSYSTEM covers /etc/gitconfig,
# which is not under HOME;
# BATS_FILE_TMPDIR rather than BATS_TEST_TMPDIR, which is unset while a test file is
# being loaded. GIT_AUTHOR_* and GIT_COMMITTER_* stay unset: git prefers them to any
# `-c user.name`, which submit-submit asserts comes from the package's .info.
# GIT_CONFIG_PARAMETERS and friends are out of reach this way - the caller's
# environment may already hold them.
while read -r name; do unset "$name"; done < <(compgen -v GIT_)
export HOME="$BATS_FILE_TMPDIR/home"
export XDG_CONFIG_HOME="$HOME/.config"
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME"

# bats_require_minimum_version only exists from 1.7.0, so reaching it proves more than
# the 1.5.0 the tests need. It is here to silence bats' BW02, emitted when `run` gets
# flags without a declared minimum, and it is guarded because SBo's 1.5.0 has the
# features but not the declaration.
if declare -F bats_require_minimum_version >/dev/null; then
	bats_require_minimum_version 1.5.0
fi

# A throwaway copy of everything the workflow steps and scripts read.
repo_copy() {
	local dir="$BATS_TEST_TMPDIR/copy"
	mkdir -p "$dir"
	cp -r "$BATS_TEST_DIRNAME/../scripts" "$BATS_TEST_DIRNAME/../packages" \
		"$BATS_TEST_DIRNAME/../sbo" "$BATS_TEST_DIRNAME/../.github" "$dir/"
	printf '%s\n' "$dir"
}

# One field of run_step.py's report: outputs or summary.
section() { # <name>
	jq -r ".$1"
}

# One name out of a $GITHUB_OUTPUT body, which the runner gives as a file of
# NAME=value lines: `section outputs | output_of matrix`.
output_of() { # <name>
	sed -n "s/^$1=//p"
}

# Run one step's body, as a runner would: the environment it inherits is this
# one, so callers prefix what the step needs.
run_step() { # <dir> <workflow> <job> <step> [VAR=VALUE ...]
	local dir="$1" workflow="$2" job="$3" step="$4"
	shift 4
	env "$@" RUN_CWD="$dir" python3 "$BATS_TEST_DIRNAME/harness/run_step.py" \
		"$dir/.github/workflows/$workflow" "$job" "$step"
}

# The stub commands first on PATH, then a fixed system path: never the caller's,
# which on this machine finds a real gh and nvchecker outside /usr/bin.
with_stubs() { # prints the PATH value to use
	printf '%s/stubs:/usr/bin:/bin:/usr/sbin:/sbin' "$BATS_TEST_DIRNAME"
}

# The yq fixture the update-pr and adopt gen steps run against: our copy under sbo/
# and a checkout of it under upstream/, plus the payload the wget stub serves.
# Prints the directory the copies live in. The stub environment is exported by the
# caller, since an export inside a $(...) subshell dies with it.
yq_fixture() {
	local dir tracked upstream
	dir="$(repo_copy)"
	tracked="$dir/sbo/system/yq"
	upstream="$dir/upstream/system/yq"
	mkdir -p "$upstream"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-1.0.0.info" "$upstream/yq.info"
	cp "$BATS_TEST_DIRNAME/fixtures/yq-1.0.0.SlackBuild" "$upstream/yq.SlackBuild"
	git -C "$dir/upstream" init -q .
	git -C "$dir/upstream" add -A
	git -C "$dir/upstream" -c user.email=t@t -c user.name=t commit -qm upstream
	# regenerate downloads the source; the wget stub serves this payload.
	printf 'tarball payload\n' | gzip >"$dir/payload"
	# Our copy is upstream's, as it is after the last update PR was merged.
	rm -rf "$tracked"
	mkdir -p "$tracked"
	cp "$upstream/yq.info" "$upstream/yq.SlackBuild" "$tracked/"
	# A checkout, since the steps ask git whether the mirror changed anything. The
	# upstream clone is not part of it.
	git -C "$dir" init -q .
	printf 'upstream/\n' >>"$dir/.git/info/exclude"
	git -C "$dir" add -A
	git -C "$dir" -c user.email=t@t -c user.name=t commit -qm base
	printf '%s\n' "$dir"
}

# A package's version and build, in its .info and its SlackBuild.
set_version() { # <dir> <version> <build>
	sed -i "s/^VERSION=.*/VERSION=\"$2\"/" "$1/yq.info"
	sed -i "s/^VERSION=\${VERSION:-.*/VERSION=\${VERSION:-$2}/" "$1/yq.SlackBuild"
	sed -i "s/^BUILD=\${BUILD:-.*/BUILD=\${BUILD:-$3}/" "$1/yq.SlackBuild"
}

# One output a gen step leaves for the action that opens the PR.
pr_output() { # <name>
	# shellcheck disable=SC2154  # $output is set by bats' run
	printf '%s\n' "$output" | section outputs | output_of "$1"
}

# The notification comment, or nothing. It is a heredoc output, so it does not read
# like the others.
comment_output() {
	# shellcheck disable=SC2154  # $output is set by bats' run
	printf '%s\n' "$output" | section outputs |
		sed -n '/^comment<<COMMENT_EOF$/,/^COMMENT_EOF$/p' | sed '1d;$d'
}
