# The local provider is cheap and harmless, so this test uses the real one.
# terraform test applies into its own temporary state and destroys everything
# afterwards; the state from `bazel run :apply` is never touched.

run "plan_from_tfvars" {
  command = plan

  assert {
    condition     = local_file.repository["infra"].filename == "./.fake-github/hoo-workshop/infra.json"
    error_message = "unexpected file path"
  }
}

run "apply_writes_json" {
  command = apply

  variables {
    repositories = {
      "sandbox" = { description = "Scratch repo" }
    }
  }

  assert {
    condition     = jsondecode(local_file.repository["sandbox"].content).visibility == "private"
    error_message = "visibility should default to private"
  }
}
