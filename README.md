# notebook-bazel-tutorial

English | [简体中文](README.zh-CN.md)

A learning project for managing a multi-language monorepo with Bazel. The same simple calculator (`add` / `subtract`) and its unit tests are implemented in Rust, Python and .NET, and all of them can be built and tested with a single Bazel command. Each language also keeps its native tooling (Cargo, uv, dotnet) working.

`terraform/` adds Terraform: `plan` / `apply` for managing a GitHub organization, simulated with a mock provider and local resources so it needs no token or cloud account.

`rules_mytext/` is a step-by-step tutorial for writing your own Bazel rule set from scratch: rules, providers, tests, a Go tool and toolchains. See [rules_mytext/TUTORIAL.md](rules_mytext/TUTORIAL.md).

## Layout

```
.
├── .bazelversion       Pins the Bazel version (9.3.3)
├── MODULE.bazel        Bazel module: brings in each language's rule set and toolchain
├── MODULE.bazel.lock   Lockfile for external dependencies
├── BUILD.bazel         Root package (empty)
└── apps/
    ├── rust/           Rust: calculator (binary) + utilities (library)
    ├── python/         Python: calculator (binary) + utilities (library)
    └── dotnet/         .NET: Calculator (binary) + Utilities (library) + Utilities.Tests (tests)
└── terraform/
    ├── rules/          Terraform binary (per platform) + terraform_root macro
    ├── github/         GitHub repositories, tested with a mock provider
    └── demo/           Local stand-in you can really plan / apply
└── rules_mytext/
    └── TUTORIAL.md     Lesson plan for writing a custom rule set (you write the code)
```

Each language directory has a `NOTES.md` that explains its file layout and Bazel setup in detail:

- [apps/rust/NOTES.md](apps/rust/NOTES.md)
- [apps/python/NOTES.md](apps/python/NOTES.md)
- [apps/dotnet/NOTES.md](apps/dotnet/NOTES.md)
- [terraform/NOTES.md](terraform/NOTES.md) (Terraform)
- [rules_mytext/TUTORIAL.md](rules_mytext/TUTORIAL.md) (custom rule set tutorial)

## Rule sets

| Language | Rule set | Version | Toolchain |
|---|---|---|---|
| Rust | `rules_rust` | 0.75.0 | rules_rust's default version |
| Python | `rules_python` | 2.5.2 | Python 3.12 |
| .NET | `rules_dotnet` | 0.23.0 | .NET SDK 10.0.401 (set in `apps/dotnet/global.json`) |
| Terraform | none (`http_archive` + a small macro) | — | Terraform 1.17.3 (set in `MODULE.bazel`) |

Bazel downloads and manages every toolchain; they are independent of any `cargo`, `python`, `dotnet` or `terraform` installed on your machine.

## Requirements

- **Bazel 9.3.3**, pinned by `.bazelversion` in the repo root. Install it through [bazelisk](https://github.com/bazelbuild/bazelisk), which reads `.bazelversion` and downloads the matching Bazel automatically.
- **Optional: `buildifier`**, for formatting and linting Bazel files.

Building with Bazel alone needs no language tooling installed; you only need it to use the native tools (Cargo, uv, dotnet).

### macOS (Homebrew)

The commands are the same on Intel and Apple Silicon. Only the Homebrew install location differs.

**Intel** (Homebrew lives in `/usr/local`):

```bash
brew install bazelisk buildifier
```

**Apple Silicon** (Homebrew lives in `/opt/homebrew`; make sure it is on your `PATH` first):

```bash
eval "$(/opt/homebrew/bin/brew shellenv)"
brew install bazelisk buildifier
```

The `bazelisk` formula installs the `bazel` command for you. It conflicts with Homebrew's `bazel` formula, so run `brew uninstall bazel` first if you have it.

### Windows (Scoop)

```powershell
scoop install bazelisk
```

Scoop installs the command as **`bazelisk`**, not `bazel`. Use `bazelisk` wherever this README says `bazel`, e.g. `bazelisk test //...`. (Scoop's separate `bazel` package is plain Bazel and ignores `.bazelversion`.)

buildifier is not in Scoop's official buckets. Download it from the buildtools releases instead:

```powershell
New-Item -ItemType Directory -Force "$HOME\bin" | Out-Null
Invoke-WebRequest https://github.com/bazelbuild/buildtools/releases/download/v10.2.0/buildifier-windows-amd64.exe -OutFile "$HOME\bin\buildifier.exe"
# Then add $HOME\bin to your PATH
```

> This project has only been tested on macOS and Linux (CI). On Windows, building Rust also requires Visual Studio Build Tools with the C++ workload.

### Check the installation

Run this from the repo root. It should report `Build label: 9.3.3` (use `bazelisk version` on Windows):

```bash
bazel version
```

## Build and test everything from the root

`//...` means every package in the repository. Bazel dispatches each target to the matching language's rule set:

```bash
# Build all targets (all three languages)
bazel build //...

# Run all tests
bazel test //...

# List all targets
bazel query //...
```

`bazel test //...` currently runs 10 test targets:

| Language | Test targets |
|---|---|
| Rust | `//apps/rust/utilities:adder_test`, `//apps/rust/utilities:subtractor_test` |
| Python | `//apps/python/utilities:adder_test`, `//apps/python/utilities:subtractor_test`, `//apps/python/calculator:calculator_smoke_test` |
| .NET | `//apps/dotnet/Utilities.Tests:AdderTests`, `//apps/dotnet/Utilities.Tests:SubtractorTests`, `//apps/dotnet/Calculator:CalculatorSmokeTest` |
| Terraform | `//terraform/github:test`, `//terraform/demo:test` |

Targets with "smoke" in their name are smoke tests: they run the binary itself as a test and pass when it exits with code 0. They only check that the program runs.

Anything that has not changed is served from the cache and shows up as `(cached) PASSED`. Add `--test_output=all` to see each test's full output.

## Run the apps

`bazel run` runs exactly one executable target at a time, so `//...` cannot be used:

```bash
bazel run //apps/rust/calculator
bazel run //apps/python/calculator
bazel run //apps/dotnet/Calculator
```

All three print `1 + 1 = 2`.

The Terraform demo is also driven with `bazel run` (see [terraform/NOTES.md](terraform/NOTES.md)):

```bash
bazel run //terraform/demo:plan
bazel run //terraform/demo:apply
```

To list every executable target:

```bash
bazel query 'kind(".*_binary", //...)'
```

## Work on a single language

```bash
bazel test //apps/rust/...
bazel test //apps/python/...
bazel test //apps/dotnet/...
```

## Label cheat sheet

| Pattern | Meaning |
|---|---|
| `//apps/rust/utilities:adder_test` | A single target |
| `//apps/rust/utilities` | Shorthand for `//apps/rust/utilities:utilities` (works when the target name matches the directory name) |
| `//apps/rust/utilities:all` | Every target in that package |
| `//apps/rust/...` | Every target in that directory and all its subpackages |
| `//...` | The whole repository |
| `...` (without `//`) | Relative to the current directory |

Labels starting with `//` are absolute, so they mean the same thing from any directory in the repository.

## Formatting Bazel files

```bash
# Check formatting and lint (does not modify files)
buildifier -mode=check -lint=warn -r .

# Format and auto-fix lint issues
buildifier -lint=fix -r .
```
