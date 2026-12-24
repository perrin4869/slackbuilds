# Fixtures shared by the tests, loaded with `load support`.

# A throwaway copy of everything the workflow steps and scripts read.
repo_copy_full() {
	local dir
	dir="$(mktemp -d)"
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
