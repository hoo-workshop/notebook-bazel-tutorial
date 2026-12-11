# Every run block below uses this mock instead of the real GitHub provider:
# no token, no API calls. Attributes the configuration sets keep their values;
# computed ones (id, html_url, ...) are filled in by the mock.
mock_provider "github" {
  mock_resource "github_repository" {
    defaults = {
      html_url = "https://github.com/hoo-workshop/mock"
    }
  }
}

# Uses the real data in terraform.tfvars.
run "plan_real_repositories" {
  command = plan

  assert {
    condition     = length(github_repository.this) == 2
    error_message = "expected 2 repositories"
  }

  assert {
    condition     = github_repository.this["notebook-bazel-tutorial"].visibility == "public"
    error_message = "notebook-bazel-tutorial must be public"
  }

  assert {
    condition     = github_repository.this["infra"].visibility == "private"
    error_message = "visibility should default to private"
  }
}

# A simulated apply: Terraform walks through the whole apply, the mock answers.
run "apply_creates_repository" {
  command = apply

  variables {
    repositories = {
      "sandbox" = { description = "Scratch repo" }
    }
  }

  assert {
    condition     = output.repository_urls["sandbox"] == "https://github.com/hoo-workshop/mock"
    error_message = "computed attributes should come from the mock"
  }
}

# Variable validation also runs without a provider.
run "rejects_bad_visibility" {
  command = plan

  variables {
    repositories = {
      "bad" = { description = "x", visibility = "secret" }
    }
  }

  expect_failures = [var.repositories]
}
