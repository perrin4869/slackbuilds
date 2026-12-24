# Fixtures shared by the tests, loaded with `load support`.

# The tests make their own repositories; the caller's configuration - commit
# signing, hooks, a signing key on a hardware token - must not decide whether
# they work. GIT_AUTHOR_* and GIT_COMMITTER_* are deliberately not set, since
# git prefers them over any `-c user.name`, which submit-step asserts comes from
# the package's .info.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_SYSTEM=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# Not a version check: the function only exists in 1.7.0+, so reaching it already
# proves more than the 1.5.0 the tests need. Its purpose is to silence bats' BW02
# warning, emitted whenever `run` is given flags without a declared minimum - and
# it is guarded because SBo's 1.5.0 has the features but not the declaration.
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

# One section of run_step.py's output: output, summary or stderr.
section() { # <name>
	awk -v want="--- $1 ---" '$0 == want { printing = 1; next } /^--- / { printing = 0 } printing'
}

# Run one step's body, as a runner would: the environment it inherits is this
# one, so callers prefix what the step needs.
run_step() { # <dir> <workflow> <job> <step> [VAR=VALUE ...]
	local dir="$1" workflow="$2" job="$3" step="$4"
	shift 4
	env "$@" RUN_CWD="$dir" python3 "$BATS_TEST_DIRNAME/harness/run_step.py" \
		"$dir/.github/workflows/$workflow" "$job" "$step"
}

# The stub commands, first on PATH.
with_stubs() { # <dir> ; prints the PATH value to use
	printf '%s/stub:%s/stubs:/usr/bin:/bin:/usr/sbin:/sbin' "$1" "$BATS_TEST_DIRNAME"
}
