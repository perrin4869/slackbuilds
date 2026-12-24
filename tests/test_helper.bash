# Fixtures shared by the tests, loaded with `load test_helper`.
#
# Names in capitals are the contract the stubs read from the environment
# ($UPSTREAM_INFO, $OPEN_PRS, $CURL_LOG, ...); everything else is a test-local.

# The tests make their own repositories, so the caller's own environment must not
# reach them: commit signing, hooks, a signing key on a hardware token, but also a
# ~/.ssh/config with a ProxyCommand and a ~/.netrc. A throwaway HOME and config
# directory cover all of it at once, rather than the git config files one by one.
# GIT_CONFIG_NOSYSTEM stays because /etc/gitconfig is not under HOME, and
# BATS_TEST_TMPDIR is unset while a file is being loaded, hence BATS_FILE_TMPDIR.
# GIT_AUTHOR_* and GIT_COMMITTER_* are deliberately not set, since git prefers them
# over any `-c user.name`, which submit-step asserts comes from the package's .info.
# What this cannot reach is GIT_CONFIG_PARAMETERS and friends, which the caller's
# environment may already hold.
export HOME="$BATS_FILE_TMPDIR/home"
export XDG_CONFIG_HOME="$HOME/.config"
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME"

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

# One field of run_step.py's output: exit, output, summary or stderr. The harness
# prints JSON rather than delimited sections, so a step that writes a line reading
# `--- output ---` cannot split its own dump, nor can an `exit=` of its own be
# mistaken for the status.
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

# The stub commands, first on PATH, then a fixed system path: never the caller's,
# which can reach a real gh or nvchecker - neither lives under /usr/bin here - when
# a stub stops answering. <dir>/stub is for a package-specific override.
with_stubs() { # <dir> ; prints the PATH value to use
	printf '%s/stub:%s/stubs:%s/bin:/usr/bin:/bin:/usr/sbin:/sbin' \
		"$1" "$BATS_TEST_DIRNAME" "$BATS_TEST_DIRNAME"
}
