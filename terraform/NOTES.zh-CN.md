# Terraform + Bazel 学习笔记

[English](NOTES.md) | 简体中文

这个目录演示 Terraform 怎样放进 Bazel monorepo：流程和管理 GitHub 组织时的 `plan` / `apply` 一样，但不需要 GitHub token，也不需要任何云账号。真实的 API 由两种方式代替：

1. **`terraform/github`**：代码的写法和真正管理 GitHub 时完全一样（`integrations/github` provider + `github_repository` 资源），但这里只用 Terraform 的 **mock provider** 测试，不会创建或修改任何真实的仓库。plan 和 apply 都只在 `terraform test` 里模拟进行，不会调用 GitHub API。
2. **`terraform/demo`**：输入相同，但“仓库”换成了本地资源（`terraform_data`，外加每个仓库一个 JSON 文件），可以真正执行 `plan`、`apply`、`destroy`。

## 目录结构

```
terraform/
├── NOTES.md / NOTES.zh-CN.md
├── rules/                     共用的 Bazel 配置
│   ├── BUILD.bazel            按主机平台选择 Terraform 二进制（alias + select）
│   ├── defs.bzl               terraform_root 宏
│   └── runner.py              为生成的 target 执行 terraform
├── github/                    GitHub 仓库的 Terraform 代码；只用 mock 测试，从不 plan/apply
│   ├── BUILD.bazel            terraform_root(runnable = False)
│   ├── versions.tf            provider 要求 + provider "github"
│   ├── variables.tf
│   ├── repositories.tf        github_repository for_each
│   ├── terraform.tfvars       组织的仓库列表
│   ├── .terraform.lock.hcl    provider 锁定文件（提交到仓库）
│   └── tests/repositories.tftest.hcl   mock_provider "github"
└── demo/                      可以 plan 和 apply 的本地替身
    ├── BUILD.bazel            terraform_root()
    ├── versions.tf
    ├── variables.tf
    ├── repositories.tf        terraform_data + local_file
    ├── terraform.tfvars       修改它来观察 plan 的差异
    ├── .terraform.lock.hcl
    └── tests/repositories.tftest.hcl
```

`terraform/` 本身没有 `BUILD.bazel`。每个 Terraform **root module**（拥有独立 state 的目录）对应一个 Bazel 包。

## Target

`terraform_root`（定义在 `rules/defs.bzl`）把一个 root module 变成以下 target：

| Target | 命令 | 执行内容 | 位置 |
|---|---|---|---|
| `:test` | `bazel test` | `fmt -check`、`init -backend=false`、`validate`、`test` | 测试沙箱中的临时副本 |
| `:plan` | `bazel run` | `init`、`plan -out=tfplan` | 源码目录 |
| `:apply` | `bazel run` | `apply tfplan` | 源码目录 |
| `:destroy` | `bazel run` | `init`、`destroy` | 源码目录 |

`terraform/github` 传了 `runnable = False`，所以只有 `:test`。

### 为什么 plan/apply 用 `bazel run`，而不是 `bazel build`

Bazel 假定构建动作是输入的纯函数：输入相同，输出就相同，可以缓存，也可以跳过。`plan` 要读取当前 state（实际场景中还要读远端 API），`apply` 会改变外部世界，两者都不符合这个假定，所以它们是用 `bazel run` 启动的可执行程序。这也是它们在源码目录中运行的原因：`bazel run` 会设置 `BUILD_WORKSPACE_DIRECTORY`，`runner.py` 在 `$BUILD_WORKSPACE_DIRECTORY/<包路径>` 中执行 terraform，这样 `terraform.tfstate`、`.terraform/` 和 `tfplan` 在多次运行之间得以保留（它们都在 `.gitignore` 中）。

`:test` 正好相反：它把文件复制到 `$TEST_TMPDIR`，使用 `-backend=false`，完全接触不到真实的 state。和其他测试一样，只要 `.tf` 文件没变，结果就直接走缓存。

## 动手：terraform/demo

```bash
bazel test //terraform/demo:test     # 格式检查、validate、terraform test

bazel run //terraform/demo:plan      # Plan: 4 to add, 0 to change, 0 to destroy.
bazel run //terraform/demo:apply     # 严格按照保存的 plan 执行
ls terraform/demo/.fake-github/hoo-workshop/
```

接着修改 `terraform/demo/terraform.tfvars`，比如改一个 description，再 plan 一次：

```
  # local_file.repository["infra"] must be replaced
  # terraform_data.repository["infra"] will be updated in-place
Plan: 1 to add, 1 to change, 1 to destroy.
```

这两个资源分别展示了两种变更：`terraform_data.input` 可以原地更新（`~`）；`local_file` 的任何参数变化都会创建新资源，所以它被替换（`-/+`）。增加或删除一个仓库可以看到 `+` 和 `-`。`apply` 之后马上再 `plan`，会得到 `No changes`，即 apply 是幂等的。

几个细节：

- 没有保存的 plan 时，`:apply` 拒绝执行，执行完后会删除 `tfplan`。这是 CI 中的常见做法：评审过的 plan 就是最终执行的内容，不多不少。
- `--` 之后的参数会传给 terraform，例如 `bazel run //terraform/demo:plan -- -var='owner=someone-else'`、`bazel run //terraform/demo:destroy -- -auto-approve`。

## mock provider：terraform/github

`tests/repositories.tftest.hcl` 开头是：

```hcl
mock_provider "github" {
  mock_resource "github_repository" {
    defaults = {
      html_url = "https://github.com/hoo-workshop/mock"
    }
  }
}
```

在 `terraform test` 中，`github` provider 的所有资源都由 mock 处理（需要 Terraform 1.7+）：

- 配置里设置的参数保持原值，所以对 `name`、`visibility`、`topics` 的断言检查的是你写的配置。
- 计算属性（`id`、`html_url` 等）是随机值，除非用 `defaults` 指定。
- `command = apply` 会完整走一遍 apply，但没有任何请求离开本机。

测试文件里有三个 run：用目录里的 `terraform.tfvars` 做 plan；用另一组 `variables` 模拟 apply；用 `expect_failures` 确认变量校验会拒绝错误的 `visibility`。

mock 替换的是 provider 的行为，而不是它的 schema，所以 `terraform init` 仍然会下载真实的 GitHub provider。这就是 `:test` 带有 `requires-network` 标签的原因。

在真实的组织 monorepo 中，同一个 root 还会由 CI 携带 token 去 plan 和 apply。这里用 `runnable = False` 防止 `bazel run` 去尝试。

## hermetic 的 Terraform 二进制

`MODULE.bazel` 用 `http_archive` 从 releases.hashicorp.com 下载 Terraform，固定版本和 SHA-256，每个平台一份：

```python
http_archive = use_repo_rule("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")

TERRAFORM_VERSION = "1.17.3"
TERRAFORM_SHA256 = {"darwin_arm64": "...", "linux_amd64": "...", ...}
```

`rules/BUILD.bazel` 为每个 OS/CPU 组合定义一个 `config_setting`（来自 `@platforms`），再用一个带 `select()` 的 `alias` 指向对应的仓库。Bazel 只下载实际被选中的仓库，所以 Mac 上不会下载 Linux 版本。`PATH` 中的 `terraform`（如果有）不会被使用。

升级 Terraform 时，修改 `TERRAFORM_VERSION`，再从发布页的 `terraform_<版本>_SHA256SUMS` 中复制新的哈希值。

## provider 锁定文件

按照 Terraform 的建议，`.terraform.lock.hcl` 提交到仓库。`terraform init` 默认只记录当前平台的哈希，换一个操作系统 init 时就会校验失败。这里的锁定文件是为所有用到的平台生成的：

```bash
cd terraform/demo
terraform providers lock \
  -platform=darwin_amd64 -platform=darwin_arm64 \
  -platform=linux_amd64 -platform=linux_arm64 \
  -platform=windows_amd64
```

修改 provider 版本后，重新执行同样的命令。

## 取舍

- **测试需要网络。** `terraform init` 要下载 provider，所以 `:test` 并不是完全 hermetic 的。更严格的做法是把 provider 镜像到仓库或一个 Bazel 仓库中（`terraform providers mirror`），再传入 `-plugin-dir`。作为教程，`requires-network` 更简单。
- **state。** demo 使用本地的 `terraform.tfstate`。真实的组织会使用带锁的远端 backend（S3、GCS、Terraform Cloud），Bazel 这一侧不需要改动。
- **许可证。** Terraform 1.6 起采用 BUSL 许可。[OpenTofu](https://opentofu.org) 是开源分支，语言和命令相同；替换下载地址和哈希即可使用。
- **现成的规则集。** Bazel Central Registry 上有 Terraform 规则集（例如 `rules_tf`）。这里自己写了一个小宏，是为了让每一步都清晰可见。
