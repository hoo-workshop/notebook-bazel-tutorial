# Terraform + Bazel notes

English | [简体中文](NOTES.zh-CN.md)

This directory shows how Terraform fits into a Bazel monorepo: the same `plan` / `apply` workflow you would use to manage a GitHub organization, without a GitHub token or any cloud account. Two techniques replace the real API:

1. **`terraform/github`**: written exactly like code that really manages GitHub (the `integrations/github` provider and `github_repository` resources), but here it is only tested, with Terraform's **mock provider**. No real repository is ever created or changed: plans and applies are simulated inside `terraform test` and never call the GitHub API.
2. **`terraform/demo`**: the same inputs, but the "repositories" are local resources (`terraform_data` plus a JSON file per repository). You can really `plan`, `apply` and `destroy` it.

## Layout

```
terraform/
├── NOTES.md / NOTES.zh-CN.md
├── rules/                     Shared Bazel support
│   ├── BUILD.bazel            Picks the Terraform binary for the host (alias + select)
│   ├── defs.bzl               terraform_root macro
│   └── runner.py              Runs terraform for the generated targets
├── github/                    Terraform code for GitHub repos; only mock-tested, never planned/applied
│   ├── BUILD.bazel            terraform_root(runnable = False)
│   ├── versions.tf            Provider requirements + provider "github"
│   ├── variables.tf
│   ├── repositories.tf        github_repository for_each
│   ├── terraform.tfvars       The organization's repositories
│   ├── .terraform.lock.hcl    Provider lock file (committed)
│   └── tests/repositories.tftest.hcl   mock_provider "github"
└── demo/                      Local stand-in you can plan and apply
    ├── BUILD.bazel            terraform_root()
    ├── versions.tf
    ├── variables.tf
    ├── repositories.tf        terraform_data + local_file
    ├── terraform.tfvars       Edit this to see plan diffs
    ├── .terraform.lock.hcl
    └── tests/repositories.tftest.hcl
```

`terraform/` itself has no `BUILD.bazel`. Every Terraform **root module** (a directory with its own state) is one Bazel package.

## Targets

`terraform_root` (in `rules/defs.bzl`) turns one root module into these targets:

| Target | Command | What it runs | Where |
|---|---|---|---|
| `:test` | `bazel test` | `fmt -check`, `init -backend=false`, `validate`, `test` | Temporary copy in the test sandbox |
| `:plan` | `bazel run` | `init`, `plan -out=tfplan` | The source directory |
| `:apply` | `bazel run` | `apply tfplan` | The source directory |
| `:destroy` | `bazel run` | `init`, `destroy` | The source directory |

`terraform/github` passes `runnable = False`, so it only has `:test`.

### Why plan/apply are `bazel run`, not `bazel build`

Bazel assumes a build action is a pure function of its inputs: same inputs, same outputs, safe to cache and to skip. `plan` reads the current state (and in real life, the remote API), and `apply` changes the world. Neither fits, so they are executables you start with `bazel run`. That is also why they work in the source directory: `bazel run` sets `BUILD_WORKSPACE_DIRECTORY`, and `runner.py` runs terraform in `$BUILD_WORKSPACE_DIRECTORY/<package>`, so `terraform.tfstate`, `.terraform/` and `tfplan` survive between runs (they are in `.gitignore`).

`:test` is the opposite: it copies the files into `$TEST_TMPDIR`, uses `-backend=false`, and never sees the real state. Its result is cached like any other test until a `.tf` file changes.

## Walkthrough: terraform/demo

```bash
bazel test //terraform/demo:test     # format, validate, terraform test

bazel run //terraform/demo:plan      # Plan: 4 to add, 0 to change, 0 to destroy.
bazel run //terraform/demo:apply     # applies exactly the saved plan
ls terraform/demo/.fake-github/hoo-workshop/
```

Now edit `terraform/demo/terraform.tfvars`, for example change a description, and plan again:

```
  # local_file.repository["infra"] must be replaced
  # terraform_data.repository["infra"] will be updated in-place
Plan: 1 to add, 1 to change, 1 to destroy.
```

The two resources show the two kinds of change. `terraform_data.input` can be updated in place (`~`); every argument of `local_file` forces a new resource, so it is replaced (`-/+`). Add or remove a repository to see `+` and `-`. Run `plan` again right after `apply` and you get `No changes`: applying is idempotent.

Some details of the targets:

- `:apply` refuses to run without a saved plan, and deletes `tfplan` afterwards. This is the usual CI pattern: whatever was reviewed in the plan is exactly what gets applied.
- Arguments after `--` go to terraform: `bazel run //terraform/demo:plan -- -var='owner=someone-else'`, `bazel run //terraform/demo:destroy -- -auto-approve`.

## The mock provider: terraform/github

`tests/repositories.tftest.hcl` starts with:

```hcl
mock_provider "github" {
  mock_resource "github_repository" {
    defaults = {
      html_url = "https://github.com/hoo-workshop/mock"
    }
  }
}
```

Inside `terraform test`, every resource of the `github` provider is handled by the mock (Terraform 1.7+):

- Arguments the configuration sets keep their values, so assertions on `name`, `visibility` or `topics` check the configuration you wrote.
- Computed attributes (`id`, `html_url`, ...) are random unless you give `defaults`.
- `command = apply` walks through a full apply; nothing leaves your machine.

The test file has three runs: a plan with the directory's own `terraform.tfvars`, a simulated apply with different `variables`, and a run with `expect_failures` that checks the variable validation rejects a bad `visibility`.

The mock replaces the provider's behaviour, not its schema, so `terraform init` still downloads the real GitHub provider. That is why `:test` is tagged `requires-network`.

In a real org monorepo the same root would also be planned and applied, by CI with a token. Here `runnable = False` keeps `bazel run` from trying.

## A hermetic Terraform binary

`MODULE.bazel` downloads Terraform from releases.hashicorp.com with `http_archive`, pinned by version and SHA-256, once per platform:

```python
http_archive = use_repo_rule("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")

TERRAFORM_VERSION = "1.17.3"
TERRAFORM_SHA256 = {"darwin_arm64": "...", "linux_amd64": "...", ...}
```

`rules/BUILD.bazel` defines one `config_setting` per OS/CPU pair (from `@platforms`) and an `alias` that uses `select()` to point at the right repository. Bazel only fetches the repository that is actually selected, so a Mac never downloads the Linux binary. The `terraform` on your `PATH`, if any, is not used.

To upgrade Terraform, change `TERRAFORM_VERSION` and copy the new hashes from `terraform_<version>_SHA256SUMS` on the release page.

## The provider lock file

`.terraform.lock.hcl` is committed, as Terraform recommends. By default `terraform init` only records hashes for the current platform, and an init on another OS then fails the checksum check. The lock files here were created for every platform in use:

```bash
cd terraform/demo
terraform providers lock \
  -platform=darwin_amd64 -platform=darwin_arm64 \
  -platform=linux_amd64 -platform=linux_arm64 \
  -platform=windows_amd64
```

Run the same command after changing a provider version.

## Trade-offs

- **Network in tests.** `terraform init` downloads providers, so `:test` is not fully hermetic. A stricter setup mirrors the providers into the repo or a Bazel repository (`terraform providers mirror`) and passes `-plugin-dir`. For a tutorial, `requires-network` is the simpler choice.
- **State.** The demo keeps a local `terraform.tfstate`. A real org would use a remote backend (S3, GCS, Terraform Cloud) with locking; that does not change the Bazel side.
- **Licence.** Terraform 1.6+ is under the BUSL. [OpenTofu](https://opentofu.org) is an open-source fork with the same language and commands; swap the download URLs and hashes to use it.
- **Existing rule sets.** The Bazel Central Registry has Terraform rule sets (for example `rules_tf`). This directory writes its own small macro instead so that every step stays visible.
