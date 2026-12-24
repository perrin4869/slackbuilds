"""Run one workflow step's run: body, the way the runner would.

usage: run_step.py <workflow.yml> <job> <step-id-or-name>

The step's script is executed with bash -e -c in $RUN_CWD (default: the
repository root), inheriting the harness's own environment, so a caller hands it
what the runner would - `PACKAGE=yq python3 run_step.py ...` stands in for the
env: block and for ${{ }} inputs. Prints:

    exit=<status>
    --- output ---
    <contents of $GITHUB_OUTPUT>
    --- summary ---
    <contents of $GITHUB_STEP_SUMMARY>

The point is to exercise the shell a step actually runs, which is where the
logic lives. It does not evaluate expressions, matrices or job dependencies.
"""

import os
import subprocess
import sys

import yaml


def main(argv):
    if len(argv) < 4:
        print(__doc__.strip(), file=sys.stderr)
        return 2

    path, job, step_id = argv[1:4]
    with open(path) as f:
        doc = yaml.safe_load(f)

    steps = doc["jobs"][job]["steps"]
    step = next(
        (s for s in steps if step_id in (s.get("id"), s.get("name"))), None
    )
    if step is None:
        names = [s.get("id") or s.get("name") for s in steps]
        print(f"no step {step_id!r} in {job}; steps are: {names}", file=sys.stderr)
        return 2
    if "run" not in step:
        print(f"step {step_id!r} has no run: body", file=sys.stderr)
        return 2

    env = dict(os.environ)

    # Anonymous files rather than a temp directory: the step still writes to a
    # path ($GITHUB_OUTPUT, $GITHUB_STEP_SUMMARY), the kernel keeps it in memory,
    # and nothing has to be cleaned up.
    out_fd = os.memfd_create("output")
    summary_fd = os.memfd_create("summary")
    try:
        env["GITHUB_OUTPUT"] = f"/proc/self/fd/{out_fd}"
        env["GITHUB_STEP_SUMMARY"] = f"/proc/self/fd/{summary_fd}"

        cwd = env.get("RUN_CWD") or os.path.dirname(
            os.path.dirname(os.path.dirname(os.path.abspath(path)))
        )

        result = subprocess.run(
            ["bash", "-e", "-c", step["run"]],
            env=env,
            cwd=cwd,
            text=True,
            capture_output=True,
            pass_fds=(out_fd, summary_fd),
        )

        print(f"exit={result.returncode}")
        print("--- output ---")
        print(_read(out_fd).rstrip("\n"))
        print("--- summary ---")
        print(_read(summary_fd).rstrip("\n"))
        if result.stderr.strip():
            print("--- stderr ---")
            print(result.stderr.rstrip("\n"))
    finally:
        os.close(out_fd)
        os.close(summary_fd)

    return 0


def _read(fd: int) -> str:
    """Everything written to an anonymous file."""
    return os.pread(fd, os.fstat(fd).st_size, 0).decode()


if __name__ == "__main__":
    sys.exit(main(sys.argv))
