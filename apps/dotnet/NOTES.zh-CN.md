# .NET + Bazel 学习笔记

[English](NOTES.md) | 简体中文

本目录用 Bazel 构建一个简单的 C# 计算器，同时保留 `.csproj` / `.slnx`，`dotnet` 命令也能构建和测试。

## 文件结构

```
apps/dotnet/
├── NOTES.md                    英文版笔记
├── NOTES.zh-CN.md              本笔记（中文版）
├── BUILD.bazel                 只导出 global.json，供 MODULE.bazel 引用
├── global.json                 固定 .NET SDK 版本（10.0.401），Bazel 和 dotnet 命令共用
├── defs.bzl                    共用常量和宏：TARGET_FRAMEWORKS、dotnet_library、dotnet_binary、dotnet_test、dotnet_smoke_test
├── Calculator.slnx             解决方案文件，相当于 Cargo workspace
├── Calculator/                 可执行程序
│   ├── BUILD.bazel             dotnet_binary + 冒烟测试 dotnet_smoke_test
│   ├── Calculator.csproj
│   └── Program.cs
├── Utilities/                  类库
│   ├── BUILD.bazel             dotnet_library
│   ├── Utilities.csproj
│   ├── Adder.cs
│   └── Subtractor.cs
└── Utilities.Tests/            测试项目（NUnit）
    ├── BUILD.bazel             dotnet_test × 2
    ├── Utilities.Tests.csproj
    ├── AdderTests.cs
    └── SubtractorTests.cs
```

布局原则：**一个项目一个目录**，目录名和项目名一致，采用 .NET 惯例的首字母大写。测试按 .NET 惯例放在单独的 `Utilities.Tests` 项目里。

`bin/`、`obj/` 是 `dotnet build` 的产物，已被 `.gitignore` 忽略。

## 前提：引入 rules_dotnet

Bazel 本身不认识 C#，`csharp_library`、`csharp_binary`、`csharp_nunit_test` 等规则和 .NET SDK 都由 `rules_dotnet` 提供。

1. **在仓库根目录的 `MODULE.bazel` 里声明依赖和 SDK 版本**：

   ```python
   bazel_dep(name = "rules_dotnet", version = "0.23.0")

   dotnet = use_extension("@rules_dotnet//dotnet:extensions.bzl", "dotnet")
   dotnet.toolchain(global_json = "//apps/dotnet:global.json")
   ```

   - SDK 版本从 `global.json` 读取，`dotnet` 命令、IDE 和 Bazel 用的是同一个版本。升级 SDK 时只需改 `global.json`。
   - 引用 `//apps/dotnet:global.json` 需要 `apps/dotnet/` 是一个 Bazel 包，所以这里有一个只写了 `exports_files(["global.json"])` 的 `BUILD.bazel`。
   - `dotnet.toolchain` 只接受 `dotnet_version`（完整版本号，如 `10.0.401`）或 `global_json` 二者之一。
   - `MODULE.bazel` 里不能写 `load`，`use_extension` 是内置函数。
   - 解析结果里还会出现 `11.0.100`，那是 rules_dotnet 编译自身工具用的引导 SDK，与项目代码无关。

2. **在 `.bzl` / BUILD 文件里 `load` 规则**：所有 C# 规则都在同一个文件里。

   ```python
   load("@rules_dotnet//dotnet:defs.bzl", "csharp_binary", "csharp_library", "csharp_nunit_test", "csharp_test")
   ```

## 各文件说明

### `defs.bzl`：共用常量和宏

```python
TARGET_FRAMEWORKS = ["net10.0"]

def dotnet_library(name, srcs, deps = [], visibility = ["//visibility:public"], nullable = "enable", **kwargs):
    csharp_library(
        name = name,
        srcs = srcs,
        target_frameworks = TARGET_FRAMEWORKS,
        visibility = visibility,
        nullable = nullable,
        deps = deps,
        **kwargs
    )

# dotnet_binary 包装 csharp_binary，dotnet_test 包装 csharp_nunit_test，
# dotnet_smoke_test 包装 csharp_test，写法相同
```

- **`TARGET_FRAMEWORKS`**：目标框架（程序运行在哪个版本的 .NET 上）。它和 `global.json` 的 SDK 版本是两回事：一个 SDK 可以编译多个目标框架。BUILD 文件无法读取 `global.json` 或 `.csproj`，所以用常量统一管理。
- **宏（macro）**：`.bzl` 里的普通函数，内部调用真正的规则，用来统一设置默认值。宏在加载 BUILD 时展开，可以用 `bazel query <label> --output=build` 查看展开结果。
- **`**kwargs`**：把其他参数原样转交给规则。

### `Utilities/BUILD.bazel`

```python
load("//apps/dotnet:defs.bzl", "dotnet_library")

dotnet_library(
    name = "Utilities",
    srcs = glob(["*.cs"]),
)
```

- `name` 和目录名一致（区分大小写），这样可以用简写 label `//apps/dotnet/Utilities`。程序集名默认等于 `name`，生成 `Utilities.dll`，和 `dotnet build` 一致。
- `glob(["*.cs"])` 只匹配当前目录，不会收入 `obj/` 里自动生成的 `.cs` 文件。改用 `**/*.cs` 时必须加 `exclude = ["bin/**", "obj/**"]`。

### `Calculator/BUILD.bazel`

```python
load("//apps/dotnet:defs.bzl", "dotnet_binary", "dotnet_smoke_test")

dotnet_binary(
    name = "Calculator",
    srcs = glob(["*.cs"]),
    deps = ["//apps/dotnet/Utilities"],
)

dotnet_smoke_test(
    name = "CalculatorSmokeTest",
    srcs = glob(["*.cs"]),
    deps = ["//apps/dotnet/Utilities"],
)
```

- **冒烟测试（smoke test）**：把 `Program.cs` 编译成测试程序直接运行，退出码为 0 即 PASSED。只能验证程序能跑起来，不能验证输出是否正确。
- **为什么不用 `dotnet_test`**：`csharp_nunit_test` 会自动加入一个 NUnit 的 `Main` 入口，而 `Program.cs` 的顶级语句本身也是入口。这时编译器会优先使用顶级语句，并给出警告 `CS7022`，忽略 NUnit 的 `Main`。结果是 NUnit 根本不会运行，测试能通过只是因为程序本身正常结束了，还白白引入了 NUnit 依赖。所以冒烟测试用普通的 `csharp_test`（宏 `dotnet_smoke_test`），直接使用程序自己的入口。

### `Utilities.Tests/BUILD.bazel`

```python
load("//apps/dotnet:defs.bzl", "dotnet_test")

dotnet_test(
    name = "AdderTests",
    srcs = ["AdderTests.cs"],
    deps = ["//apps/dotnet/Utilities"],
)

dotnet_test(
    name = "SubtractorTests",
    srcs = ["SubtractorTests.cs"],
    deps = ["//apps/dotnet/Utilities"],
)
```

- 每个测试文件对应一个 target，分开编译、分开运行。
- `csharp_nunit_test` 会自动加入 NUnit、NUnitLite 和一个测试入口（`Main` 函数），不需要配置任何 NuGet 依赖。

## 测试框架：NUnit

rules_dotnet 只内置了 NUnit 的测试规则（`csharp_nunit_test`）。`csharp_test` 会把测试编译成可执行程序再运行，所以测试必须有一个 `Main` 入口；xUnit v2 没有这样的入口，用 xUnit 需要自己配置 paket 引入 NuGet 包，还要自己写入口。

- **版本**：rules_dotnet 0.23.0 内置的是 **NUnit 3.14**。`Utilities.Tests.csproj` 里的 `NUnit` 也固定为 `3.14.0`，保证两边一致。升级 rules_dotnet 时要检查它的 `paket.lock`，同步修改版本号。
- **断言写法**：统一用 `Assert.That(actual, Is.EqualTo(expected))`。这种写法在 NUnit 3 和 4 里都能用；`Assert.AreEqual` 等旧写法在 NUnit 4 中已移到别的命名空间。
- **其他 NuGet 包**：需要 NUnit 以外的第三方包时，要通过 rules_dotnet 的 paket 扩展引入。`.csproj` 里的 `PackageReference` 对 Bazel 不起作用。

## `.csproj` 与 Bazel 的差异

Bazel 不读取 `.csproj`，MSBuild 的以下功能在 Bazel 中不起作用：

| MSBuild 功能 | 在 `dotnet build` 中的作用 | 本项目的处理 |
|---|---|---|
| `<ImplicitUsings>enable</ImplicitUsings>` | 自动生成 `global using System;` 等语句 | 全部改为 `disable`，在代码里显式写 `using` |
| `<Using Include="Xunit" />` | 自动引入命名空间 | 删除，在代码里显式写 `using` |
| `<Nullable>enable</Nullable>` | 开启空值检查 | 宏里设置 `nullable = "enable"`（rules_dotnet 默认 `disable`） |
| `<TargetFramework>` | 目标框架 | `defs.bzl` 里的 `TARGET_FRAMEWORKS` |
| `<PackageReference>` | 引入 NuGet 包 | 只有 NUnit 由 `csharp_nunit_test` 自动提供；其他包需用 paket |
| `<ProjectReference>` | 项目间引用 | BUILD 里的 `deps` |

关闭 `ImplicitUsings` 后，`dotnet build` 和 Bazel 看到的源码完全一样，漏写 `using` 时两边都会报错。

## 常用命令

| 用途 | Bazel | dotnet（在 `apps/dotnet/` 下执行） |
|---|---|---|
| 运行 | `bazel run //apps/dotnet/Calculator` | `dotnet run --project Calculator` |
| 构建全部 | `bazel build //apps/dotnet/...` | `dotnet build` |
| 测试全部 | `bazel test //apps/dotnet/...` | `dotnet test` |
| 单个测试 | `bazel test //apps/dotnet/Utilities.Tests:AdderTests` | `dotnet test --filter FullyQualifiedName~AdderTests` |
| 冒烟测试 | `bazel test //apps/dotnet/Calculator:CalculatorSmokeTest` | 无对应命令（`dotnet run` 能正常结束即相当于通过） |
| 显示测试输出 | 加 `--test_output=all` | 默认显示摘要 |

## 要点

- **SDK 版本与目标框架是两回事**：`global.json` 决定用哪个 SDK 编译，`TARGET_FRAMEWORKS` 决定程序运行在哪个 .NET 版本上。
- **label 区分大小写**：`name` 要与目录名大小写一致，才能用简写 label。
- **两套配置要同步**：项目引用、目标框架、NuGet 包有变化时，`BUILD.bazel` 和 `.csproj` 都要改；NUnit 版本还要和 rules_dotnet 内置的版本一致。
