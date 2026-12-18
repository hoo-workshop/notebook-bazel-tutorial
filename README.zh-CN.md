# notebook-bazel-tutorial

[English](README.md) | 简体中文

用 Bazel 管理多语言 monorepo 的学习项目。Rust、Python、.NET 三种语言各实现了同一个简单计算器（`add` / `subtract`）及其单元测试，可以用一条 Bazel 命令统一构建和测试。各语言也保留了原生工具（Cargo、uv、dotnet）的配置。

`terraform/` 加入了 Terraform：演示管理 GitHub 组织时的 `plan` / `apply`，用 mock provider 和本地资源模拟，不需要 token 或云账号。

`rules_mytext/` 是一个从零开始编写 Bazel 自定义规则集的分步教程：规则、Provider、测试、Go 工具和 toolchain。详见 [rules_mytext/TUTORIAL.zh-CN.md](rules_mytext/TUTORIAL.zh-CN.md)。

## 目录结构

```
.
├── .bazelversion       固定 Bazel 版本（9.3.3）
├── MODULE.bazel        Bazel 模块：引入各语言的规则集和 toolchain
├── MODULE.bazel.lock   外部依赖的锁定文件
├── BUILD.bazel         根包（空）
└── apps/
    ├── rust/           Rust：calculator（可执行程序）+ utilities（库）
    ├── python/         Python：calculator（可执行程序）+ utilities（库）
    └── dotnet/         .NET：Calculator（可执行程序）+ Utilities（库）+ Utilities.Tests（测试）
└── terraform/
    ├── rules/          Terraform 二进制（按平台下载）+ terraform_root 宏
    ├── github/         GitHub 仓库，用 mock provider 测试
    └── demo/           可以真正 plan / apply 的本地替身
└── rules_mytext/
    └── TUTORIAL.zh-CN.md   自定义规则集的课程大纲（代码由你自己写）
```

每种语言的目录下都有一份学习笔记（`NOTES.zh-CN.md`，英文版为 `NOTES.md`），详细说明该语言的文件结构和 Bazel 配置：

- [apps/rust/NOTES.zh-CN.md](apps/rust/NOTES.zh-CN.md)
- [apps/python/NOTES.zh-CN.md](apps/python/NOTES.zh-CN.md)
- [apps/dotnet/NOTES.zh-CN.md](apps/dotnet/NOTES.zh-CN.md)
- [terraform/NOTES.zh-CN.md](terraform/NOTES.zh-CN.md)（Terraform）
- [rules_mytext/TUTORIAL.zh-CN.md](rules_mytext/TUTORIAL.zh-CN.md)（自定义规则集教程）

## 使用的规则集

| 语言 | 规则集 | 版本 | toolchain |
|---|---|---|---|
| Rust | `rules_rust` | 0.75.0 | rules_rust 自带的默认版本 |
| Python | `rules_python` | 2.5.2 | Python 3.12 |
| .NET | `rules_dotnet` | 0.23.0 | .NET SDK 10.0.401（由 `apps/dotnet/global.json` 指定） |
| Terraform | 无（`http_archive` + 一个小宏） | — | Terraform 1.17.3（在 `MODULE.bazel` 中指定） |

所有 toolchain 都由 Bazel 下载和管理，与本机安装的 `cargo`、`python`、`dotnet`、`terraform` 无关。

## 环境要求

- **Bazel 9.3.3**，版本由根目录的 `.bazelversion` 固定。请通过 [bazelisk](https://github.com/bazelbuild/bazelisk) 安装，它会读取 `.bazelversion`，自动下载对应版本的 Bazel。
- **可选：`buildifier`**，用于格式化和检查 Bazel 文件。

只用 Bazel 构建时不需要安装各语言的工具；使用 Cargo、uv、dotnet 等原生工具时才需要。

### macOS（Homebrew）

Intel 和 Apple Silicon 的安装命令相同，只是 Homebrew 的安装位置不同。

**Intel**（Homebrew 安装在 `/usr/local`）：

```bash
brew install bazelisk buildifier
```

**Apple Silicon**（Homebrew 安装在 `/opt/homebrew`，先确认它在 `PATH` 中）：

```bash
eval "$(/opt/homebrew/bin/brew shellenv)"
brew install bazelisk buildifier
```

`bazelisk` 会同时提供 `bazel` 命令。它和 Homebrew 的 `bazel` 包冲突，如果之前装过，请先执行 `brew uninstall bazel`。

### Windows（Scoop）

```powershell
scoop install bazelisk
```

Scoop 安装后的命令名是 **`bazelisk`**，不是 `bazel`。本文中所有的 `bazel` 命令，在 Windows 上都换成 `bazelisk`，例如 `bazelisk test //...`。（Scoop 里另有一个 `bazel` 包，它是普通的 Bazel，不会读取 `.bazelversion`。）

Scoop 的官方 bucket 里没有 buildifier，可以直接从 buildtools 的发布页下载：

```powershell
New-Item -ItemType Directory -Force "$HOME\bin" | Out-Null
Invoke-WebRequest https://github.com/bazelbuild/buildtools/releases/download/v10.2.0/buildifier-windows-amd64.exe -OutFile "$HOME\bin\buildifier.exe"
# 然后把 $HOME\bin 加入 PATH
```

> 本项目只在 macOS 和 Linux（CI）上测试过。在 Windows 上构建 Rust，还需要安装 Visual Studio Build Tools 并勾选 C++ 工作负载。

### 确认安装

在仓库根目录执行下面的命令，应显示 `Build label: 9.3.3`（Windows 上用 `bazelisk version`）：

```bash
bazel version
```

## 在根目录构建和测试全部内容

`//...` 表示整个仓库的所有包，Bazel 会自动调用对应语言的规则集来处理：

```bash
# 构建全部 target（三种语言）
bazel build //...

# 运行全部测试
bazel test //...

# 列出全部 target
bazel query //...
```

`bazel test //...` 目前会运行 10 个测试 target：

| 语言 | 测试 target |
|---|---|
| Rust | `//apps/rust/utilities:adder_test`、`//apps/rust/utilities:subtractor_test` |
| Python | `//apps/python/utilities:adder_test`、`//apps/python/utilities:subtractor_test`、`//apps/python/calculator:calculator_smoke_test` |
| .NET | `//apps/dotnet/Utilities.Tests:AdderTests`、`//apps/dotnet/Utilities.Tests:SubtractorTests`、`//apps/dotnet/Calculator:CalculatorSmokeTest` |
| Terraform | `//terraform/github:test`、`//terraform/demo:test` |

名字里带 smoke 的是冒烟测试：把可执行程序本身当作测试运行，退出码为 0 即通过，只验证程序能正常运行。

没有改动的部分会直接使用缓存，结果显示为 `(cached) PASSED`。加上 `--test_output=all` 可以看到每个测试的详细输出。

## 运行程序

`bazel run` 一次只能运行一个可执行 target，不能使用 `//...`：

```bash
bazel run //apps/rust/calculator
bazel run //apps/python/calculator
bazel run //apps/dotnet/Calculator
```

三个程序都会输出 `1 + 1 = 2`。

Terraform 的 demo 同样用 `bazel run` 操作（详见 [terraform/NOTES.zh-CN.md](terraform/NOTES.zh-CN.md)）：

```bash
bazel run //terraform/demo:plan
bazel run //terraform/demo:apply
```

列出全部可执行 target：

```bash
bazel query 'kind(".*_binary", //...)'
```

## 只处理某一种语言

```bash
bazel test //apps/rust/...
bazel test //apps/python/...
bazel test //apps/dotnet/...
```

## label 写法速查

| 写法 | 含义 |
|---|---|
| `//apps/rust/utilities:adder_test` | 一个 target |
| `//apps/rust/utilities` | 简写，等于 `//apps/rust/utilities:utilities`（target 名与目录名相同时可用） |
| `//apps/rust/utilities:all` | 该包内的所有 target |
| `//apps/rust/...` | 该目录及所有子包内的所有 target |
| `//...` | 整个仓库 |
| `...`（不带 `//`） | 相对于当前所在目录 |

以 `//` 开头的 label 是绝对路径，在仓库里任何目录下执行结果都一样。

## 格式化 Bazel 文件

```bash
# 检查格式和 lint（不修改文件）
buildifier -mode=check -lint=warn -r .

# 格式化并自动修复 lint 问题
buildifier -lint=fix -r .
```
