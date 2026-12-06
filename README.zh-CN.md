# notebook-bazel-tutorial

[English](README.md) | 简体中文

用 Bazel 管理多语言 monorepo 的学习项目。Rust、Python、.NET 三种语言各实现了同一个简单计算器（`add` / `subtract`）及其单元测试，可以用一条 Bazel 命令统一构建和测试。各语言也保留了原生工具（Cargo、uv、dotnet）的配置。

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
```

每种语言的目录下都有一份学习笔记（`NOTES.zh-CN.md`，英文版为 `NOTES.md`），详细说明该语言的文件结构和 Bazel 配置：

- [apps/rust/NOTES.zh-CN.md](apps/rust/NOTES.zh-CN.md)
- [apps/python/NOTES.zh-CN.md](apps/python/NOTES.zh-CN.md)
- [apps/dotnet/NOTES.zh-CN.md](apps/dotnet/NOTES.zh-CN.md)

## 使用的规则集

| 语言 | 规则集 | 版本 | toolchain |
|---|---|---|---|
| Rust | `rules_rust` | 0.75.0 | rules_rust 自带的默认版本 |
| Python | `rules_python` | 2.5.2 | Python 3.12 |
| .NET | `rules_dotnet` | 0.23.0 | .NET SDK 10.0.401（由 `apps/dotnet/global.json` 指定） |

所有 toolchain 都由 Bazel 下载和管理，与本机安装的 `cargo`、`python`、`dotnet` 无关。

## 环境要求

- Bazel 9.3.3，版本由根目录的 `.bazelversion` 固定。推荐通过 [bazelisk](https://github.com/bazelbuild/bazelisk) 使用 Bazel，它会自动下载 `.bazelversion` 指定的版本
- 可选：`buildifier`，用于格式化和检查 Bazel 文件

只用 Bazel 构建时不需要安装各语言的工具；使用 Cargo、uv、dotnet 等原生工具时才需要。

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

`bazel test //...` 目前会运行 8 个测试 target：

| 语言 | 测试 target |
|---|---|
| Rust | `//apps/rust/utilities:adder_test`、`//apps/rust/utilities:subtractor_test` |
| Python | `//apps/python/utilities:adder_test`、`//apps/python/utilities:subtractor_test`、`//apps/python/calculator:calculator_smoke_test` |
| .NET | `//apps/dotnet/Utilities.Tests:AdderTests`、`//apps/dotnet/Utilities.Tests:SubtractorTests`、`//apps/dotnet/Calculator:CalculatorSmokeTest` |

名字里带 smoke 的是冒烟测试：把可执行程序本身当作测试运行，退出码为 0 即通过，只验证程序能正常运行。

没有改动的部分会直接使用缓存，结果显示为 `(cached) PASSED`。加上 `--test_output=all` 可以看到每个测试的详细输出。

## 运行程序

`bazel run` 一次只能运行一个可执行 target，不能使用 `//...`：

```bash
bazel run //apps/rust/calculator
bazel run //apps/python/calculator
bazel run //apps/dotnet/Calculator
```

三个程序都会输出 `1 + 1 = 2`。列出全部可执行 target：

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
