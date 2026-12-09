"""terraform_root: wraps one Terraform root module (a directory with its own state) as Bazel targets.

One call per package. It creates:

- :<name>   filegroup with the root's .tf / .tfvars / .tftest.hcl files
- :test     bazel test  -> terraform fmt -check, init, validate, test (in a temporary copy)
- :plan     bazel run   -> terraform init + plan -out=tfplan, in the source directory
- :apply    bazel run   -> terraform apply tfplan (the plan saved by :plan)
- :destroy  bazel run   -> terraform destroy

plan / apply / destroy have side effects (state, real resources), so they are
`bazel run` targets and never part of `bazel build`. Pass runnable = False for a
root that must not be planned or applied from here (e.g. one that needs real
credentials); it then only gets :test.
"""

load("@rules_python//python:py_binary.bzl", "py_binary")
load("@rules_python//python:py_test.bzl", "py_test")

_RUNNER = "//terraform/rules:runner.py"
_TERRAFORM = "//terraform/rules:terraform"

def terraform_root(name, srcs, runnable = True, visibility = None):
    """Creates test and plan/apply/destroy targets for one Terraform root module.

    Args:
      name: name of the filegroup holding the root's files.
      srcs: every file Terraform reads: *.tf, *.tfvars, .terraform.lock.hcl, tests/*.tftest.hcl.
      runnable: whether to create :plan, :apply and :destroy.
      visibility: visibility of the filegroup.
    """
    native.filegroup(
        name = name,
        srcs = srcs,
        visibility = visibility,
    )

    common = dict(
        srcs = [_RUNNER],
        main = _RUNNER,
        data = [_TERRAFORM, ":" + name],
        deps = ["@rules_python//python/runfiles"],
    )
    common_args = [
        "$(rlocationpath {})".format(_TERRAFORM),
        native.package_name(),
        "$(rlocationpaths :{})".format(name),
        # Everything after "--" is passed on to terraform, including the
        # arguments given to `bazel run :plan -- ...`.
        "--",
    ]

    py_test(
        name = "test",
        args = ["test"] + common_args,
        # terraform init downloads providers from the registry.
        tags = ["requires-network"],
        size = "small",
        **common
    )

    if not runnable:
        return

    for command in ["plan", "apply", "destroy"]:
        py_binary(
            name = command,
            args = [command] + common_args,
            **common
        )
