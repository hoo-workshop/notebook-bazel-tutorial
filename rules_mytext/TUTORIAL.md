# Tutorial: build a custom Bazel rule set from scratch

English | [简体中文](TUTORIAL.zh-CN.md)

In this tutorial you write a small Bazel rule set, `rules_mytext`, yourself, one lesson at a time. It starts from an empty directory and ends with a standalone module that has tests, a Go tool and a toolchain.

This document is a **study guide**, not a solution: each lesson tells you what to build, which concepts you need, and how to check your work. The code is yours to write.

## What you will build

Two rules and one provider:

| Name | Kind | What it does |
| :--- | :--- | :--- |
| `text_prefix` | rule | Reads one `.txt` file and writes a new file with a prefix prepended |
| `MyTextInfo` | provider | Carries metadata (input file, output file, prefix) from `text_prefix` to whoever depends on it |
| `text_summary` | rule | Depends on a `text_prefix` target and writes a summary report from its `MyTextInfo` |

```text
hello.txt ──► text_prefix ──► prefixed_hello.out.txt
                   │
                   │ MyTextInfo(src, file, prefix)
                   ▼
              text_summary ──► summary_of_prefixed_hello.summary.txt
```

## Lessons

| # | Lesson | Key concepts | Checkpoint |
| :--- | :--- | :--- | :--- |
| 0 | [How Bazel builds](#lesson-0-how-bazel-builds) | phases, packages, labels, rule vs macro | `bazel query '//rules_mytext/...:*'` |
| 1 | [Your first rule: `text_prefix`](#lesson-1-your-first-rule-text_prefix) | `rule()`, `attrs`, `declare_file`, `run_shell`, `args()`, `DefaultInfo` | `bazel build //rules_mytext/example:prefixed_hello` |
| 2 | [Passing data between rules: providers](#lesson-2-passing-data-between-rules-providers) | `provider()`, `providers = [...]`, `ctx.actions.write` | `bazel build //rules_mytext/example:all` |
| 3 | [Organizing a rule set](#lesson-3-organizing-a-rule-set) | `defs.bzl` vs `private/`, `visibility`, `bzl_library` | `bazel build //rules_mytext/...` |
| 4 | [Testing I: check the outputs](#lesson-4-testing-i-check-the-outputs) | `bazel test`, `bazel_dep`, `diff_test`, golden files | `bazel test //rules_mytext/tests:all` |
| 5 | [Testing II: analysis tests](#lesson-5-testing-ii-analysis-tests) | `analysistest`, `asserts`, action inspection, failure tests | `bazel test //rules_mytext/tests:all` |
| 6 | [Replace the shell with a Go tool](#lesson-6-replace-the-shell-with-a-go-tool) | `rules_go`, `go_binary`, `ctx.actions.run`, `cfg = "exec"` | tests pass unchanged |
| 7 | [Toolchains](#lesson-7-toolchains) | `toolchain_type`, `ToolchainInfo`, `register_toolchains` | tests pass unchanged |
| 8 | [Standalone module (optional)](#lesson-8-optional-standalone-module-cross-compiling-and-publishing) | own `MODULE.bazel`, `local_path_override`, `--platforms`, BCR | tests pass from both modules |

Why this order:

- **Shell first, Go later.** Lesson 1 uses `run_shell` because it is the most direct way to get something working. Lesson 6 shows why it is a problem and replaces it.
- **Tests before refactoring.** Lessons 4 and 5 add tests *before* lessons 6 and 7 change how the rule works. When the refactor is done, the same tests passing is your proof that nothing broke.
- **Plain directory first, module last.** Lessons 0–7 keep `rules_mytext/` as an ordinary directory inside this repo's root module. Lesson 8 turns it into a module of its own.

## How to work through it

- Do the lessons in order; each one builds on the code from the last.
- Commit at the end of every lesson and tag it, e.g. `git tag mytext-lesson-01`. Then `git diff mytext-lesson-03 mytext-lesson-04` shows exactly what a lesson changed.
- Each lesson has a **Common mistakes** section. Make those mistakes on purpose and read the error Bazel gives you: recognising these messages is half of working with Bazel.
- Official references used throughout: [Rules](https://bazel.build/extending/rules), [Actions](https://bazel.build/rules/lib/builtins/actions), [Providers](https://bazel.build/extending/rules#providers), [Testing](https://bazel.build/rules/testing), [Toolchains](https://bazel.build/extending/toolchains).

Final layout after lesson 7:

```text
rules_mytext/
├── TUTORIAL.md / TUTORIAL.zh-CN.md
├── BUILD.bazel
├── mytext/
│   ├── BUILD.bazel                 toolchain_type, bzl_library
│   ├── defs.bzl                    public API
│   ├── private/
│   │   ├── BUILD.bazel
│   │   ├── text_rules.bzl          rules + provider
│   │   ├── toolchain.bzl           toolchain rule
│   │   └── prefix_tool/
│   │       ├── BUILD.bazel         go_binary
│   │       └── main.go
│   └── toolchains/
│       └── BUILD.bazel             default toolchain
├── example/
│   ├── BUILD.bazel
│   └── hello.txt
└── tests/
    ├── BUILD.bazel
    ├── text_rules_test.bzl
    └── *.golden.txt
```

---

## Lesson 0: How Bazel builds

### Goal

Understand what Bazel does with your `BUILD` files before you write any Starlark, and create the empty skeleton.

### Concepts

- **Three phases.**
  1. *Loading*: Bazel reads `BUILD` files and the `.bzl` files they `load()`, and evaluates macros. The result is a set of targets.
  2. *Analysis*: Bazel runs each rule's **implementation function**. It does not touch file contents; it only *declares* outputs and the **actions** (commands) that will produce them. The result is the action graph.
  3. *Execution*: Bazel runs the actions that are needed for what you asked to build, in a sandbox, and caches the results.

  Keep this in mind for every lesson: a rule implementation can never read a file's contents, because it runs before any file is produced.
- **Package**: a directory with a `BUILD.bazel` file. **Target**: something declared in a `BUILD` file. **Label**: a target's name, e.g. `//rules_mytext/example:hello.txt`. See the label cheat sheet in the [README](../README.md#label-cheat-sheet).
- **Rule vs macro**: a *macro* is a Starlark function that runs at loading time and just declares other targets (`terraform/rules/defs.bzl` in this repo is one). A *rule* defines a new kind of target with its own implementation function that runs at analysis time and creates actions. In this tutorial you write rules.

### Tasks

1. Create the skeleton: `rules_mytext/BUILD.bazel` (empty), `rules_mytext/mytext/BUILD.bazel` (empty), `rules_mytext/example/BUILD.bazel`, and `rules_mytext/example/hello.txt` containing `Hello, my own Bazel rules!`.
2. In `example/BUILD.bazel`, add `exports_files(["hello.txt"])`, so the file shows up as a target in queries and can be used from other packages.
3. Explore the repo with `bazel query`.

### Checkpoint

```bash
bazel query '//rules_mytext/...:*'
```

```text
//rules_mytext:BUILD.bazel
//rules_mytext/example:BUILD.bazel
//rules_mytext/example:hello.txt
//rules_mytext/mytext:BUILD.bazel
```

Note the `:*`. The patterns `//pkg/...` and `//pkg:all` match **rule targets only**, so `bazel query //rules_mytext/...` prints `Empty results` at this point: there are no rules yet, only files. `:*` (also spelled `:all-targets`) includes file targets too. Try both and compare.

### Common mistakes

- Delete `rules_mytext/example/BUILD.bazel` and query again: without a `BUILD` file the directory is not a package, so its labels do not exist.

### Exercise

- Run `bazel query //rules_mytext/...` again after lesson 1. What appears now, and why?
- `bazel query //...` lists every rule target in the repo. Which packages are there, and why is `terraform/` itself not one of them?

---

## Lesson 1: Your first rule: `text_prefix`

### Goal

Write a rule that reads one `.txt` file and writes `<prefix><original content>` to a new file.

### Concepts

- `rule(implementation = ..., attrs = {...})` and the `ctx` object passed to the implementation.
- Attributes: `attr.label(allow_single_file = [".txt"], mandatory = True)` and `attr.string()`. Read them as `ctx.file.src` and `ctx.attr.prefix`.
- `ctx.actions.declare_file(name)`: every output must be declared. Name it after the target, e.g. `ctx.label.name + ".out.txt"`, so two targets in one package never clash.
- `ctx.actions.run_shell(command = ..., arguments = [...], inputs = [...], outputs = [...])`.
- `ctx.actions.args()`: builds the argument list for you, so paths and strings with spaces or special characters are passed safely. Never paste paths into the command string yourself.
- `DefaultInfo(files = depset([out]))`: what `bazel build` treats as the target's output.
- **Sandboxing**: the action can only see the files listed in `inputs`, and must create every file in `outputs`.

### Tasks

1. Create `rules_mytext/mytext/text_rules.bzl` and implement `text_prefix` with attributes `src` and `prefix`.
2. In `example/BUILD.bazel`, `load()` it and declare a target `prefixed_hello` with `src = "hello.txt"` and `prefix = ">>> "`.

Hint: with `run_shell`, the items in `arguments` are available to `command` as `$1`, `$2`, ... A command shaped like `printf '%s' "$1" > "$3" && cat "$2" >> "$3"` with arguments `prefix, src, out` is enough.

### Checkpoint

```bash
bazel build //rules_mytext/example:prefixed_hello
cat bazel-bin/rules_mytext/example/prefixed_hello.out.txt
# >>> Hello, my own Bazel rules!
```

### Common mistakes

- Leave `src` out of `inputs`: the sandbox cannot see the file.
- Declare an output that the command never writes: Bazel fails the action.
- Use `echo` instead of `printf '%s'`: `echo` may add a newline or interpret backslashes in the prefix.

### Exercise

- Add an optional `suffix` attribute that is appended at the end of the file.

---

## Lesson 2: Passing data between rules: providers

### Goal

Pass structured data from `text_prefix` to a second rule, `text_summary`, with your own provider.

### Concepts

- `MyTextInfo = provider(fields = {...})`, with a doc string for each field.
- A rule can return several providers: `return [DefaultInfo(...), MyTextInfo(...)]`.
- `attr.label(providers = [MyTextInfo])`: only targets that return `MyTextInfo` are accepted. Bazel rejects anything else at analysis time.
- Reading a dependency's provider: `ctx.attr.src[MyTextInfo]`.
- `ctx.actions.write(output, content)`: writes a file whose content is known at analysis time. No process is started, so it is fast and works on every platform.
- `File.short_path`: the file's path relative to the workspace, useful in human-readable output.

### Tasks

1. Define `MyTextInfo` with three fields:
   - `src`: the original input file (`hello.txt`)
   - `file`: the prefixed output file
   - `prefix`: the applied prefix
2. Return it from `text_prefix`.
3. Implement `text_summary` with one attribute, `src`, that requires `MyTextInfo`, and writes `<name>.summary.txt`.
4. Add a target `summary_of_prefixed_hello` in `example/BUILD.bazel`.

Keep the two paths clearly apart in the report: the original input is the *source file*, the output of `text_prefix` is the *prefixed file*.

### Checkpoint

```bash
bazel build //rules_mytext/example:all
cat bazel-bin/rules_mytext/example/summary_of_prefixed_hello.summary.txt
```

```text
Summary Report
Source File: rules_mytext/example/hello.txt
Prefixed File: rules_mytext/example/prefixed_hello.out.txt
Applied Prefix: >>> 
```

### Common mistakes

- Point `text_summary`'s `src` at `hello.txt` directly and read the error from the `providers` constraint.

### Exercise

- Add a field of your choice to the provider (for example, the prefix length) and print it in the summary.

---

## Lesson 3: Organizing a rule set

### Goal

Lay out the code the way community rule sets do: a small public API in `defs.bzl`, with the implementation hidden in `private/`. Users then only `load()` from `defs.bzl`, so you can reorganize the internals without breaking them.

### Concepts

- **Public vs private**: everything under `private/` is an implementation detail. `defs.bzl` re-exports what users may use.
- Re-exporting in Starlark: `load()` the symbols in `defs.bzl` and assign them to public names.
- `visibility`: which packages may depend on a target.
- `bzl_library` from `@bazel_skylib//:bzl_library.bzl`: declares a `.bzl` file and what it loads. Doc generators and other `.bzl` libraries depend on it. This means adding `bazel_dep(name = "bazel_skylib", version = ...)` to `MODULE.bazel` (check the [Bazel Central Registry](https://registry.bazel.build/modules/bazel_skylib) for the current version).

### Tasks

1. Move `mytext/text_rules.bzl` to `mytext/private/text_rules.bzl` and give `mytext/private/` a `BUILD.bazel`.
2. Create `mytext/defs.bzl` that re-exports `text_prefix`, `text_summary` and `MyTextInfo`.
3. Change `example/BUILD.bazel` to load only from `//rules_mytext/mytext:defs.bzl`.
4. Add `bzl_library` targets for `defs.bzl` and `private/text_rules.bzl`.

### Checkpoint

```bash
bazel build //rules_mytext/...
```

The outputs are identical to lesson 2.

### Common mistakes

- Load from `private/` in `example/BUILD.bazel`: it works, but every internal move now breaks users. Explain to yourself why that is the reason `private/` exists.

### Exercise

- Rename a helper function inside `private/text_rules.bzl`. No `BUILD` file should need to change.

---

## Lesson 4: Testing I: check the outputs

### Goal

Add tests that compare the generated files with expected ones. These tests become the safety net for lessons 6 and 7.

### Concepts

- `bazel test` and test targets; logs live under `bazel-testlogs/`, and `--test_output=errors` prints failures.
- `diff_test` from `@bazel_skylib//rules:diff_test.bzl`: passes when two files are identical, and works on Windows too.
- **Golden files**: the expected outputs, checked into the repo.

### Tasks

1. Create `rules_mytext/tests/` with golden files for both outputs.
2. Add a `diff_test` for `//rules_mytext/example:prefixed_hello` and one for `//rules_mytext/example:summary_of_prefixed_hello`.

### Checkpoint

```bash
bazel test //rules_mytext/tests:all
```

### Common mistakes

- Change the prefix in `example/BUILD.bazel` and read the failing test's output.
- A trailing newline in the golden file that is not in the output (or the other way round).

### Exercise

- Add a second example whose prefix contains spaces, quotes and `$`, with its own `diff_test`. This proves `args()` really handles quoting.

---

## Lesson 5: Testing II: analysis tests

### Goal

Test what a rule *declares* (providers, actions, errors) at analysis time, without running anything.

### Concepts

- `analysistest` and `asserts` from `@bazel_skylib//lib:unittest.bzl`.
- `analysistest.make(impl)` creates a test rule; inside it, `analysistest.target_under_test(env)` gives the target being tested.
- `analysistest.target_actions(env)`: the actions the target registered, with their `mnemonic`, `inputs`, `outputs` and `argv`.
- Failure tests: `analysistest.make(impl, expect_failure = True)` plus `asserts.expect_failure(env, "part of the message")`.
- Targets that exist only to be tested get `tags = ["manual"]`, so `bazel build //...` skips them.

### Tasks

Write `rules_mytext/tests/text_rules_test.bzl` with:

1. a **provider test**: `MyTextInfo.prefix`, `src` and `file` have the expected values;
2. an **action test**: `text_prefix` registers one action with the expected inputs and outputs;
3. a **failure test**: `text_summary` with a plain file as `src` fails analysis.

Group them in a `test_suite`, or a macro that declares all of them.

### Checkpoint

```bash
bazel test //rules_mytext/tests:all
```

### Common mistakes

- Forget `tags = ["manual"]` on the intentionally broken target from the failure test, then run `bazel build //...`.

### Exercise

- Assert that `text_summary` registers only a file-write action and never starts a process. (Hint: look at the action's `mnemonic`.)

---

## Lesson 6: Replace the shell with a Go tool

### Goal

Remove the need for Bash. Replace `run_shell` with a small Go program run through `ctx.actions.run`. Your tests from lessons 4 and 5 should keep passing; only assertions that check the old shell action may need updating.

### Concepts

- Why `run_shell` hurts portability: on Windows it needs MSYS2 or Git Bash, and shell quoting differs between platforms.
- Adding `rules_go` with `bazel_dep`, and downloading a Go SDK with the `go_sdk` module extension. Bazel manages the SDK; nothing needs to be installed on your machine.
- `go_binary` from `@rules_go//go:def.bzl`.
- `ctx.actions.run(executable = ..., arguments = [...], inputs = [...], outputs = [...], mnemonic = ...)`.
- A private tool attribute: `"_tool": attr.label(default = ..., executable = True, cfg = "exec")`. The leading underscore means users cannot set it. **`cfg = "exec"`** builds the tool for the machine that runs the action, not for the platform you are building for; without it, cross-compiling breaks.

### Tasks

1. Add `rules_go` to `MODULE.bazel` and register a Go SDK. Use the current versions from the [Bazel Central Registry](https://registry.bazel.build/modules/rules_go).
2. Write `mytext/private/prefix_tool/main.go`: it takes `prefix`, `src` and `out` as arguments and writes the prefix followed by the file's content.
3. Add a `go_binary` for it.
4. Change `text_prefix` to use `ctx.actions.run` with a `_tool` attribute.

### Checkpoint

```bash
bazel test //rules_mytext/tests:all
grep -r run_shell rules_mytext/mytext   # no matches
```

### Common mistakes

- Leave out `cfg = "exec"`, then think through what would happen when building for a different CPU.
- Leave out `executable = True`: `ctx.executable._tool` does not exist.

### Exercise

- Give the Go tool a `--suffix` flag and expose it as a rule attribute (the same feature as the exercise in lesson 1, implemented without a shell).

---

## Lesson 7: Toolchains

### Goal

Decouple the tool from the rule with Bazel's toolchain mechanism, so a user can plug in a different tool without changing the rules.

### Concepts

- When toolchains are worth it: when users need to swap the tool, or when different platforms need different binaries. For a single internal tool they are honestly overkill; here you learn the mechanism.
- The four pieces:
  1. `toolchain_type(name = "toolchain_type")`: the "interface".
  2. A toolchain rule that returns `platform_common.ToolchainInfo(...)` with the tool in it.
  3. `toolchain(name = ..., toolchain = ..., toolchain_type = ...)`, optionally with `exec_compatible_with` / `target_compatible_with`.
  4. `register_toolchains(...)` in `MODULE.bazel`.
- In the rule: `toolchains = ["//rules_mytext/mytext:toolchain_type"]`, then `ctx.toolchains["//rules_mytext/mytext:toolchain_type"]`.
- `--toolchain_resolution_debug=<regex>` explains which toolchain Bazel picked and why.

### Tasks

1. Declare `toolchain_type` in `mytext/BUILD.bazel`.
2. Write `mytext/private/toolchain.bzl` with a `mytext_toolchain` rule exposing the Go tool.
3. Create `mytext/toolchains/BUILD.bazel` with a default toolchain, and register it in `MODULE.bazel`.
4. Change `text_prefix` to get the tool from the toolchain and remove `_tool`.

### Checkpoint

```bash
bazel test //rules_mytext/tests:all
bazel build //rules_mytext/example:prefixed_hello \
  --toolchain_resolution_debug='//rules_mytext/mytext:toolchain_type'
```

### Common mistakes

- Comment out `register_toolchains` and read the "no matching toolchains" error.

### Exercise

- Write a second toolchain whose tool upper-cases the text. Register it, see which toolchain wins, and switch between them with `--extra_toolchains`.

---

## Lesson 8 (optional): Standalone module, cross-compiling and publishing

### Goal

Turn `rules_mytext/` into a real rule set: its own module, consumed by this repo like any external dependency. Then cross-compile the tool and learn what publishing involves.

### Concepts

- **Module boundary**: a directory with its own `MODULE.bazel` is a separate module with its own dependencies. Inside it, `//mytext:defs.bzl` refers to its own files; from outside it is `@rules_mytext//mytext:defs.bzl`.
- `bazel_dep(name = "rules_mytext")` + `local_path_override(module_name = "rules_mytext", path = "rules_mytext")` in the root module.
- `.bazelignore`: stop the root module from also treating `rules_mytext/` as its own packages.
- `dev_dependency = True`: dependencies only the rule set's own tests need (such as test helpers) are not forced on users.
- `register_toolchains` in a non-root module, and how the root module can override it.
- Cross-compiling: `--platforms=@rules_go//go/toolchain:windows_amd64` builds the Go tool for Windows from macOS or Linux.
- Publishing to the [Bazel Central Registry](https://github.com/bazelbuild/bazel-central-registry): versioned release archives, `source.json`, `presubmit.yml`.

### Tasks

1. Add `rules_mytext/MODULE.bazel` with `module(name = "rules_mytext", version = "0.1.0")`, and move the `rules_go` / `bazel_skylib` dependencies and `register_toolchains` into it.
2. Rewrite labels inside the rule set from `//rules_mytext/...` to `//...`.
3. Add `rules_mytext` to the root `.bazelignore`, and depend on it from the root `MODULE.bazel` with `local_path_override`.
4. Add a consumer target in the root module that loads from `@rules_mytext//mytext:defs.bzl`.
5. Cross-compile the Go tool for another platform.
6. Write down (do not submit) what a BCR release of `rules_mytext` would need.

### Checkpoint

```bash
# From the repo root, as a consumer
bazel build //...
# Inside the standalone module
cd rules_mytext && bazel test //...
```

### Common mistakes

- A label without a repository name that resolves against the wrong repository after the move.
- Forgetting `.bazelignore`, so the root module sees the same files twice.

### Exercise

- Bump the module to `0.2.0` and write a changelog entry for what changed since lesson 1.
