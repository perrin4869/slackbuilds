"""Run one workflow step's run: body, the way the runner would.

usage: run_step.py <workflow.yml> <job> <step-id-or-name>

The step's script is executed with bash -e -c in $RUN_CWD (default: the
repository root), inheriting the harness's own environment, so a caller hands it
what the runner would - `PACKAGE=yq python3 run_step.py ...` stands in for the
env: block and for ${{ }} inputs. Prints one JSON object, which
`tests/test_helper.bash` reads with its `section` helper:

    {"exit": 0, "output": "<what the step wrote to $GITHUB_OUTPUT>",
     "summary": "<what it wrote to $GITHUB_STEP_SUMMARY>", "stderr": ""}

One object rather than a delimited dump, because the step's own output otherwise
collides with the harness's: a step that prints `--- output ---` ends the section
early, and one that prints `exit=0` is read as the status.

The point is to exercise the shell a step actually runs, which is where the
logic lives. It does not evaluate expressions, matrices or job dependencies.

Exits with the step's own status, so `run run_step ...` leaves it in $status.
64 means the harness was called wrongly - no such job or step, no run: body - and
is distinct from any step's exit.
"""

import json
import os
import subprocess
import sys

import yaml


def main(argv):
    if len(argv) < 4:
        print(__doc__.strip(), file=sys.stderr)
        return 64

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
        return 64
    if "run" not in step:
        print(f"step {step_id!r} has no run: body", file=sys.stderr)
        return 64

    env = dict(os.environ)

    # Anonymous files rather than a temp directory: the step still writes to a
    # path ($GITHUB_OUTPUT, $GITHUB_STEP_SUMMARY), the kernel keeps it in memory,
    # and the file objects close them on the way out.
    with (
        os.fdopen(os.memfd_create("output"), "w+b") as out,
        os.fdopen(os.memfd_create("summary"), "w+b") as summary,
    ):
        env["GITHUB_OUTPUT"] = f"/proc/self/fd/{out.fileno()}"
        env["GITHUB_STEP_SUMMARY"] = f"/proc/self/fd/{summary.fileno()}"

        cwd = env.get("RUN_CWD") or os.path.dirname(
            os.path.dirname(os.path.dirname(os.path.abspath(path)))
        )

        result = subprocess.run(
            ["bash", "-e", "-c", step["run"]],
            env=env,
            cwd=cwd,
            text=True,
            capture_output=True,
            pass_fds=(out.fileno(), summary.fileno()),
        )

        print(
            json.dumps(
                {
                    "exit": result.returncode,
                    "output": _written(out),
                    "summary": _written(summary),
                    "stderr": result.stderr,
                },
                indent=2,
            )
        )

    return result.returncode


def _written(f) -> str:
    """Everything the step appended to one of those files."""
    f.seek(0)
    return f.read().decode()


if __name__ == "__main__":
    sys.exit(main(sys.argv))
