# Fixtures shared by the tests, loaded with `load test_helper`.
#
# Names in capitals are the contract the stubs read from the environment -
# <TOOL>_STUB_<what it sets>, like $GH_STUB_INFO or $NVCHECKER_STUB_VERSION;
# everything else is a test-local.

# The tests make their own repositories, so the caller's environment must not reach
# them: commit signing and hooks, a signing key on a hardware token, a ~/.ssh/config
# with a ProxyCommand, a ~/.netrc. A throwaway HOME and config directory cover the
# files; git reads identity, config and transport from the environment ahead of any
# file, so the GIT_* variables go too. GIT_CONFIG_NOSYSTEM covers /etc/gitconfig,
# which is not under HOME;
# BATS_FILE_TMPDIR rather than BATS_TEST_TMPDIR, which is unset while a test file is
# being loaded. GIT_AUTHOR_* and GIT_COMMITTER_* stay unset: git prefers them to any
# `-c user.name`, which submit-step asserts comes from the package's .info.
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
repo_copy_full() {
	local dir="$BATS_TEST_TMPDIR/copy"
	mkdir -p "$dir"
	cp -r "$BATS_TEST_DIRNAME/../scripts" "$BATS_TEST_DIRNAME/../packages" \
		"$BATS_TEST_DIRNAME/../sbo" "$BATS_TEST_DIRNAME/../.github" "$dir/"
	printf '%s\n' "$dir"
}

# One field of run_step.py's output: output or summary.
section() { # <name>
	jq -r ".$1"
}

# One name out of a $GITHUB_OUTPUT body, which the runner gives as a file of
# NAME=value lines: `section output | output_of matrix`.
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
# <dir>/stub is for a package-specific override.
with_stubs() { # <dir> ; prints the PATH value to use
	printf '%s/stub:%s/stubs:%s/bin:/usr/bin:/bin:/usr/sbin:/sbin' \
		"$1" "$BATS_TEST_DIRNAME" "$BATS_TEST_DIRNAME"
}
