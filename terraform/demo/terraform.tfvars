# Edit this file, then run `bazel run //terraform/demo:plan` to see the diff.
repositories = {
  "notebook-bazel-tutorial" = {
    description = "Learning Bazel in a multi-language monorepo"
    visibility  = "public"
    topics      = ["bazel", "monorepo", "tutorial"]
  }
  "infra" = {
    description = "Terraform for the hoo-workshop organization"
  }
}
