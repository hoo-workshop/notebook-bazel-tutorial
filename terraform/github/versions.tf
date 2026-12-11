terraform {
  # mock_provider in terraform test needs 1.7+.
  required_version = ">= 1.7"

  required_providers {
    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }
  }
}

# Reads the token from GITHUB_TOKEN. This directory is never planned or applied
# from this repo (runnable = False in BUILD.bazel), only tested with a mock provider.
provider "github" {
  owner = var.owner
}
