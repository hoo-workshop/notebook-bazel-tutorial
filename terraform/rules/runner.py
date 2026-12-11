"""Runs Terraform for one root module. Used by the targets terraform_root creates.

Usage: runner.py COMMAND TERRAFORM PACKAGE SRC... -- [EXTRA_TERRAFORM_ARGS...]

COMMAND is one of:
  test     (bazel test) copy SRC into a temporary directory, then run
           fmt -check, init, validate and, if there are *.tftest.hcl files, test
  plan     (bazel run)  init + plan -out=tfplan in the source directory
  apply    (bazel run)  apply the tfplan written by plan
  destroy  (bazel run)  destroy everything in the state

TERRAFORM and SRC are runfiles paths (rlocationpath); PACKAGE is the Bazel package.
"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

from python.runfiles import runfiles

PLAN_FILE = "tfplan"


def terraform(tf, workdir, *args):
    cmd = [tf, f"-chdir={workdir}", *args]
    print("+ terraform " + " ".join(args), flush=True)
    code = subprocess.call(cmd)
    if code != 0:
        sys.exit(code)


def run_test(tf, package, srcs, extra):
    """Hermetic-ish check of the root: works on a copy, never touches real state."""
    rf = runfiles.Create()
    workdir = Path(os.environ["TEST_TMPDIR"]) / "root"
    prefix = f"_main/{package}/"
    has_tests = False
    for src in srcs:
        rel = src.removeprefix(prefix)
        dest = workdir / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        # A real copy, not a symlink: terraform writes .terraform/ next to it.
        shutil.copyfile(rf.Rlocation(src), dest)
        has_tests = has_tests or rel.endswith(".tftest.hcl")

    # Bazel's test environment may have no HOME; keep terraform's caches in the sandbox.
    os.environ.setdefault("HOME", os.environ["TEST_TMPDIR"])

    # Test logs are files, so leave out the color escape codes.
    terraform(tf, workdir, "fmt", "-check", "-recursive", "-diff")
    terraform(tf, workdir, "init", "-input=false", "-backend=false", "-no-color")
    terraform(tf, workdir, "validate", "-no-color")
    if has_tests:
        terraform(tf, workdir, "test", "-no-color", *extra)


def run_workspace(command, tf, package, extra):
    """plan / apply / destroy run in the source tree, so state survives between runs."""
    workspace = os.environ.get("BUILD_WORKSPACE_DIRECTORY")
    if not workspace:
        sys.exit(f"{command} must be started with `bazel run`.")
    workdir = Path(workspace) / package

    if command == "plan":
        terraform(tf, workdir, "init", "-input=false")
        terraform(tf, workdir, "plan", "-input=false", f"-out={PLAN_FILE}", *extra)
        print(f"\nSaved the plan to {package}/{PLAN_FILE}. Apply exactly this plan with:")
        print(f"  bazel run //{package}:apply")
    elif command == "apply":
        plan = workdir / PLAN_FILE
        if not plan.exists():
            sys.exit(f"No saved plan at {package}/{PLAN_FILE}. Run `bazel run //{package}:plan` first.")
        try:
            terraform(tf, workdir, "apply", "-input=false", *extra, PLAN_FILE)
        finally:
            # A plan can only be applied once (afterwards it is stale), so remove it either way.
            plan.unlink(missing_ok=True)
    elif command == "destroy":
        terraform(tf, workdir, "init", "-input=false")
        terraform(tf, workdir, "destroy", *extra)


def main(argv):
    sep = argv.index("--")
    command, tf_path, package, *srcs = argv[:sep]
    extra = argv[sep + 1 :]

    os.environ.setdefault("CHECKPOINT_DISABLE", "1")  # no "new version available" check
    tf = runfiles.Create().Rlocation(tf_path)

    if command == "test":
        run_test(tf, package, srcs, extra)
    elif command in ("plan", "apply", "destroy"):
        run_workspace(command, tf, package, extra)
    else:
        sys.exit(f"unknown command: {command}")


if __name__ == "__main__":
    main(sys.argv[1:])
