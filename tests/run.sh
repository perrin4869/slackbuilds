#!/bin/bash
# Run every tests/*.test.sh and report. Each test file is independent and
# prints "<file>: N passed, M failed"; any failure fails the run.

set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

if ! python3 -c 'import yaml' > /dev/null 2>&1; then
    printf 'tests: PyYAML is missing, workflow-step tests will fail\n' >&2
fi

failed=0
for t in tests/*.test.sh; do
    printf '== %s\n' "$t"
    if ! timeout 120 bash "$t"; then
        failed=$((failed + 1))
    fi
done

if [ "$failed" -gt 0 ]; then
    printf '\n%d test file(s) failed\n' "$failed" >&2
    exit 1
fi

printf '\nall test files passed\n'
