# .NET + Bazel notes

English | [简体中文](NOTES.zh-CN.md)

This directory builds a simple C# calculator with Bazel. The `.csproj` / `.slnx` files are kept as well, so the `dotnet` CLI can build and test it too.

## Layout

```
apps/dotnet/
├── NOTES.md                    These notes (English)
├── NOTES.zh-CN.md              Chinese version of these notes
├── BUILD.bazel                 Only exports global.json for MODULE.bazel
├── global.json                 Pins the .NET SDK version (10.0.401), shared by Bazel and the dotnet CLI
├── defs.bzl                    Shared constant and macros: TARGET_FRAMEWORKS, dotnet_library, dotnet_binary, dotnet_test, dotnet_smoke_test
├── Calculator.slnx             Solution file, comparable to a Cargo workspace
├── Calculator/                 Binary
│   ├── BUILD.bazel             dotnet_binary + smoke test dotnet_smoke_test
│   ├── Calculator.csproj
│   └── Program.cs
├── Utilities/                  Class library
│   ├── BUILD.bazel             dotnet_library
│   ├── Utilities.csproj
│   ├── Adder.cs
│   └── Subtractor.cs
└── Utilities.Tests/            Test project (NUnit)
    ├── BUILD.bazel             dotnet_test × 2
    ├── Utilities.Tests.csproj
    ├── AdderTests.cs
    └── SubtractorTests.cs
```

Layout rule: **one directory per project**, with the directory named after the project in .NET's PascalCase convention. Following .NET convention, tests live in a separate `Utilities.Tests` project.

`bin/` and `obj/` are `dotnet build` outputs and are ignored by `.gitignore`.

## Prerequisite: bring in rules_dotnet

Bazel does not know C# by itself. Rules such as `csharp_library`, `csharp_binary` and `csharp_nunit_test`, as well as the .NET SDK, come from `rules_dotnet`.

1. **Declare the dependency and SDK version in `MODULE.bazel` at the repo root**:

   ```python
   bazel_dep(name = "rules_dotnet", version = "0.23.0")

   dotnet = use_extension("@rules_dotnet//dotnet:extensions.bzl", "dotnet")
   dotnet.toolchain(global_json = "//apps/dotnet:global.json")
   ```

   - The SDK version is read from `global.json`, so the `dotnet` CLI, IDEs and Bazel all use the same version. To upgrade the SDK, change only `global.json`.
   - Referencing `//apps/dotnet:global.json` requires `apps/dotnet/` to be a Bazel package, hence the `BUILD.bazel` containing only `exports_files(["global.json"])`.
   - `dotnet.toolchain` accepts exactly one of `dotnet_version` (a full version such as `10.0.401`) or `global_json`.
   - `MODULE.bazel` cannot contain `load`; `use_extension` is a built-in.
   - The resolved toolchains also include `11.0.100`. That is the bootstrap SDK rules_dotnet uses to build its own tools; it has nothing to do with this project's code.

2. **`load` the rules in `.bzl` / BUILD files**: every C# rule lives in the same file.

   ```python
   load("@rules_dotnet//dotnet:defs.bzl", "csharp_binary", "csharp_library", "csharp_nunit_test", "csharp_test")
   ```

## Files

### `defs.bzl`: shared constant and macros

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

# dotnet_binary wraps csharp_binary, dotnet_test wraps csharp_nunit_test,
# and dotnet_smoke_test wraps csharp_test, all in the same way
```

- **`TARGET_FRAMEWORKS`**: the target framework (which .NET version the program runs on). It is not the same thing as the SDK version in `global.json`: one SDK can build several target frameworks. BUILD files cannot read `global.json` or `.csproj`, so a shared constant keeps the value in one place.
- **Macro**: a plain function in a `.bzl` file that calls the real rules, used here to apply common defaults. Macros are expanded when the BUILD file is loaded; `bazel query <label> --output=build` shows the expanded result.
- **`**kwargs`**: passes any other arguments through to the rule unchanged.

### `Utilities/BUILD.bazel`

```python
load("//apps/dotnet:defs.bzl", "dotnet_library")

dotnet_library(
    name = "Utilities",
    srcs = glob(["*.cs"]),
)
```

- `name` matches the directory name (case-sensitive), so the shorthand label `//apps/dotnet/Utilities` works. The assembly name defaults to `name`, producing `Utilities.dll`, the same as `dotnet build`.
- `glob(["*.cs"])` matches only the current directory, so it does not pick up the generated `.cs` files in `obj/`. If you switch to `**/*.cs`, you must add `exclude = ["bin/**", "obj/**"]`.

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

- **Smoke test**: compiles `Program.cs` into a test binary and runs it; it passes when it exits with code 0. It only checks that the program runs, not that its output is correct.
- **Why not `dotnet_test`**: `csharp_nunit_test` adds an NUnit `Main` entry point, but the top-level statements in `Program.cs` are an entry point too. The compiler then picks the top-level statements, emits warning `CS7022` and ignores NUnit's `Main`. NUnit never runs at all; the test would only pass because the program exits normally, while pulling in NUnit for nothing. So the smoke test uses plain `csharp_test` (the `dotnet_smoke_test` macro), which uses the program's own entry point.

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

- One target per test file, compiled and run separately.
- `csharp_nunit_test` adds NUnit, NUnitLite and a test entry point (`Main`) automatically, so no NuGet dependencies need to be configured.

## Test framework: NUnit

rules_dotnet only ships a test rule for NUnit (`csharp_nunit_test`). `csharp_test` compiles a test into an executable and runs it, so the test needs a `Main` entry point. xUnit v2 has no such entry point; using xUnit would mean bringing in its NuGet packages through paket and writing the entry point yourself.

- **Version**: rules_dotnet 0.23.0 bundles **NUnit 3.14**. `Utilities.Tests.csproj` pins `NUnit` to `3.14.0` as well, so both sides match. When upgrading rules_dotnet, check its `paket.lock` and update the version to match.
- **Assertions**: always use `Assert.That(actual, Is.EqualTo(expected))`. This works in both NUnit 3 and 4; the classic `Assert.AreEqual` style moved to a different namespace in NUnit 4.
- **Other NuGet packages**: any third-party package besides NUnit must be brought in through rules_dotnet's paket extension. `PackageReference` in a `.csproj` has no effect on Bazel.

## How `.csproj` and Bazel differ

Bazel does not read `.csproj` files, so these MSBuild features have no effect under Bazel:

| MSBuild feature | Effect under `dotnet build` | How this project handles it |
|---|---|---|
| `<ImplicitUsings>enable</ImplicitUsings>` | Generates `global using System;` and similar | Set to `disable` everywhere; `using` directives are written in code |
| `<Using Include="Xunit" />` | Imports a namespace automatically | Removed; `using` directives are written in code |
| `<Nullable>enable</Nullable>` | Enables nullable checks | The macros set `nullable = "enable"` (rules_dotnet defaults to `disable`) |
| `<TargetFramework>` | Target framework | `TARGET_FRAMEWORKS` in `defs.bzl` |
| `<PackageReference>` | Pulls in NuGet packages | Only NUnit, provided by `csharp_nunit_test`; anything else needs paket |
| `<ProjectReference>` | References between projects | `deps` in BUILD files |

With `ImplicitUsings` disabled, `dotnet build` and Bazel compile exactly the same sources, and a missing `using` fails on both sides.

## Common commands

| Task | Bazel | dotnet (run in `apps/dotnet/`) |
|---|---|---|
| Run | `bazel run //apps/dotnet/Calculator` | `dotnet run --project Calculator` |
| Build everything | `bazel build //apps/dotnet/...` | `dotnet build` |
| Test everything | `bazel test //apps/dotnet/...` | `dotnet test` |
| Single test | `bazel test //apps/dotnet/Utilities.Tests:AdderTests` | `dotnet test --filter FullyQualifiedName~AdderTests` |
| Smoke test | `bazel test //apps/dotnet/Calculator:CalculatorSmokeTest` | No direct equivalent (`dotnet run` exiting normally amounts to a pass) |
| Show test output | add `--test_output=all` | shows a summary by default |

## Key points

- **The SDK version and the target framework are different things**: `global.json` decides which SDK compiles the code; `TARGET_FRAMEWORKS` decides which .NET version the program runs on.
- **Labels are case-sensitive**: `name` must match the directory name's casing for the shorthand label to work.
- **Keep both configurations in sync**: when project references, target frameworks or NuGet packages change, update both `BUILD.bazel` and `.csproj`; the NUnit version must also match the one bundled with rules_dotnet.
