# 教程：从零开始写一个 Bazel 自定义规则集

[English](TUTORIAL.md) | 简体中文

这个教程带你一课一课地亲手写出一个小型 Bazel 规则集 `rules_mytext`。从一个空目录开始，最后得到一个带测试、Go 工具和 toolchain 的独立模块。

这份文档是**学习指南，不是答案**：每一课告诉你要做出什么、需要哪些概念、以及怎么验证。代码由你自己来写。

## 要做出什么

两个规则和一个 Provider：

| 名称 | 类型 | 作用 |
| :--- | :--- | :--- |
| `text_prefix` | 规则 | 读取一个 `.txt` 文件，在开头加上前缀后写出新文件 |
| `MyTextInfo` | Provider | 把元数据（输入文件、输出文件、前缀）从 `text_prefix` 传给依赖它的目标 |
| `text_summary` | 规则 | 依赖一个 `text_prefix` 目标，根据它的 `MyTextInfo` 写出摘要报告 |

```text
hello.txt ──► text_prefix ──► prefixed_hello.out.txt
                   │
                   │ MyTextInfo(src, file, prefix)
                   ▼
              text_summary ──► summary_of_prefixed_hello.summary.txt
```

## 课程列表

| # | 课程 | 关键概念 | 检查点 |
| :--- | :--- | :--- | :--- |
| 0 | [Bazel 是怎么构建的](#第-0-课bazel-是怎么构建的) | 构建阶段、package、label、rule 与 macro | `bazel query '//rules_mytext/...:*'` |
| 1 | [第一个规则：`text_prefix`](#第-1-课第一个规则text_prefix) | `rule()`、`attrs`、`declare_file`、`run_shell`、`args()`、`DefaultInfo` | `bazel build //rules_mytext/example:prefixed_hello` |
| 2 | [规则之间传数据：Provider](#第-2-课规则之间传数据provider) | `provider()`、`providers = [...]`、`ctx.actions.write` | `bazel build //rules_mytext/example:all` |
| 3 | [整理成规则集](#第-3-课整理成规则集) | `defs.bzl` 与 `private/`、`visibility`、`bzl_library` | `bazel build //rules_mytext/...` |
| 4 | [测试 I：检查产物](#第-4-课测试-i检查产物) | `bazel test`、`bazel_dep`、`diff_test`、golden 文件 | `bazel test //rules_mytext/tests:all` |
| 5 | [测试 II：分析测试](#第-5-课测试-ii分析测试) | `analysistest`、`asserts`、检查 Action、失败用例 | `bazel test //rules_mytext/tests:all` |
| 6 | [用 Go 工具替换 Shell](#第-6-课用-go-工具替换-shell) | `rules_go`、`go_binary`、`ctx.actions.run`、`cfg = "exec"` | 测试不改代码直接通过 |
| 7 | [Toolchain](#第-7-课toolchain) | `toolchain_type`、`ToolchainInfo`、`register_toolchains` | 测试不改代码直接通过 |
| 8 | [独立模块（可选）](#第-8-课可选独立模块交叉编译与发布) | 独立的 `MODULE.bazel`、`local_path_override`、`--platforms`、BCR | 两个模块里测试都通过 |

为什么是这个顺序：

- **先用 Shell，后换 Go。** 第 1 课用 `run_shell`，因为这是最直接能跑通的写法。第 6 课再说明它的问题并把它换掉。
- **先写测试，再重构。** 第 4、5 课在第 6、7 课修改规则实现*之前*加上测试。重构完成后，同样的测试照样通过，就证明没有改坏东西。
- **先用普通目录，最后拆成模块。** 第 0 到 7 课里，`rules_mytext/` 只是本仓库根模块下的一个普通目录。第 8 课再把它变成独立模块。

## 学习方式

- 按顺序学，每一课都建立在上一课的代码之上。
- 每课结束时提交一次并打 tag，例如 `git tag mytext-lesson-01`。之后用 `git diff mytext-lesson-03 mytext-lesson-04` 就能看到某一课具体改了什么。
- 每课都有**常见错误**一节。请故意犯一次这些错误，读一读 Bazel 给出的报错：能看懂这些报错，Bazel 就学会了一半。
- 全程会用到的官方文档：[Rules](https://bazel.build/extending/rules)、[Actions](https://bazel.build/rules/lib/builtins/actions)、[Providers](https://bazel.build/extending/rules#providers)、[Testing](https://bazel.build/rules/testing)、[Toolchains](https://bazel.build/extending/toolchains)。

第 7 课结束时的目录结构：

```text
rules_mytext/
├── TUTORIAL.md / TUTORIAL.zh-CN.md
├── BUILD.bazel
├── mytext/
│   ├── BUILD.bazel                 toolchain_type、bzl_library
│   ├── defs.bzl                    公共 API
│   ├── private/
│   │   ├── BUILD.bazel
│   │   ├── text_rules.bzl          规则 + Provider
│   │   ├── toolchain.bzl           toolchain 规则
│   │   └── prefix_tool/
│   │       ├── BUILD.bazel         go_binary
│   │       └── main.go
│   └── toolchains/
│       └── BUILD.bazel             默认 toolchain
├── example/
│   ├── BUILD.bazel
│   └── hello.txt
└── tests/
    ├── BUILD.bazel
    ├── text_rules_test.bzl
    └── *.golden.txt
```

---

## 第 0 课：Bazel 是怎么构建的

### 目标

在写任何 Starlark 之前，先弄懂 Bazel 拿到 `BUILD` 文件后做了什么，并建好空的目录骨架。

### 概念

- **三个阶段。**
  1. *加载（Loading）*：Bazel 读取 `BUILD` 文件以及它们 `load()` 的 `.bzl` 文件，并执行 macro。结果是一组目标（target）。
  2. *分析（Analysis）*：Bazel 执行每个规则的**实现函数**。这一步不读取任何文件内容，只*声明*输出文件，以及生成它们的 **Action**（命令）。结果是 Action 图。
  3. *执行（Execution）*：Bazel 只运行你要求构建的东西所需要的 Action，在沙箱里执行，并缓存结果。

  每一课都请记住：规则的实现函数永远读不到文件内容，因为它运行时还没有任何文件被生成。
- **Package**：含有 `BUILD.bazel` 的目录。**Target**：在 `BUILD` 文件里声明的东西。**Label**：目标的名字，例如 `//rules_mytext/example:hello.txt`。可以参考 [README](../README.zh-CN.md#label-写法速查) 里的 label 写法速查表。
- **Rule 与 macro**：*macro* 是在加载阶段运行的 Starlark 函数，只负责声明其他目标（本仓库的 `terraform/rules/defs.bzl` 就是一个）。*rule* 定义一种新的目标类型，它有自己的实现函数，在分析阶段运行并创建 Action。本教程写的是 rule。

### 任务

1. 建好骨架：`rules_mytext/BUILD.bazel`（空）、`rules_mytext/mytext/BUILD.bazel`（空）、`rules_mytext/example/BUILD.bazel`，以及内容为 `Hello, my own Bazel rules!` 的 `rules_mytext/example/hello.txt`。
2. 在 `example/BUILD.bazel` 里加上 `exports_files(["hello.txt"])`，让这个文件能在查询里显示为目标，也能被其他 package 使用。
3. 用 `bazel query` 探索整个仓库。

### 检查点

```bash
bazel query '//rules_mytext/...:*'
```

```text
//rules_mytext:BUILD.bazel
//rules_mytext/example:BUILD.bazel
//rules_mytext/example:hello.txt
//rules_mytext/mytext:BUILD.bazel
```

注意末尾的 `:*`。`//pkg/...` 和 `//pkg:all` 这两种写法**只匹配规则目标**，所以此时运行 `bazel query //rules_mytext/...` 会输出 `Empty results`：现在还没有规则，只有文件。`:*`（也可以写成 `:all-targets`）会把文件目标也包含进来。两种都试一下，对比结果。

### 常见错误

- 删掉 `rules_mytext/example/BUILD.bazel` 再查询一次：没有 `BUILD` 文件，这个目录就不是 package，里面的 label 也就不存在。

### 练习

- 做完第 1 课后再运行一次 `bazel query //rules_mytext/...`。这次出现了什么？为什么？
- `bazel query //...` 会列出仓库里所有的规则目标。一共有哪些 package？为什么 `terraform/` 本身不是 package？

---

## 第 1 课：第一个规则：`text_prefix`

### 目标

写一个规则：读取一个 `.txt` 文件，把 `<前缀><原内容>` 写到新文件里。

### 概念

- `rule(implementation = ..., attrs = {...})`，以及传给实现函数的 `ctx` 对象。
- 属性：`attr.label(allow_single_file = [".txt"], mandatory = True)` 和 `attr.string()`。分别通过 `ctx.file.src` 和 `ctx.attr.prefix` 读取。
- `ctx.actions.declare_file(name)`：每个输出都必须先声明。用目标名来命名，例如 `ctx.label.name + ".out.txt"`，这样同一个 package 里的两个目标就不会冲突。
- `ctx.actions.run_shell(command = ..., arguments = [...], inputs = [...], outputs = [...])`。
- `ctx.actions.args()`：帮你组装参数列表，含空格或特殊字符的路径和字符串都能安全传递。不要自己把路径拼进命令字符串。
- `DefaultInfo(files = depset([out]))`：`bazel build` 把它当作这个目标的产物。
- **沙箱**：Action 只能看到 `inputs` 里列出的文件，并且必须生成 `outputs` 里的每一个文件。

### 任务

1. 新建 `rules_mytext/mytext/text_rules.bzl`，实现带 `src` 和 `prefix` 两个属性的 `text_prefix`。
2. 在 `example/BUILD.bazel` 里 `load()` 它，声明一个目标 `prefixed_hello`，`src = "hello.txt"`，`prefix = ">>> "`。

提示：用 `run_shell` 时，`arguments` 里的元素在 `command` 中依次是 `$1`、`$2`……。参数按 `prefix, src, out` 的顺序传入，命令写成 `printf '%s' "$1" > "$3" && cat "$2" >> "$3"` 这样就够了。

### 检查点

```bash
bazel build //rules_mytext/example:prefixed_hello
cat bazel-bin/rules_mytext/example/prefixed_hello.out.txt
# >>> Hello, my own Bazel rules!
```

### 常见错误

- `inputs` 里漏掉 `src`：沙箱里看不到这个文件。
- 声明了一个命令根本不会写的输出：Bazel 会判定 Action 失败。
- 用 `echo` 代替 `printf '%s'`：`echo` 可能会多加换行，或者解释前缀里的反斜杠。

### 练习

- 加一个可选的 `suffix` 属性，把它追加到文件末尾。

---

## 第 2 课：规则之间传数据：Provider

### 目标

用自定义 Provider，把结构化数据从 `text_prefix` 传给第二个规则 `text_summary`。

### 概念

- `MyTextInfo = provider(fields = {...})`，给每个字段写上说明。
- 一个规则可以返回多个 Provider：`return [DefaultInfo(...), MyTextInfo(...)]`。
- `attr.label(providers = [MyTextInfo])`：只接受返回了 `MyTextInfo` 的目标，其他目标在分析阶段就会被 Bazel 拒绝。
- 读取依赖的 Provider：`ctx.attr.src[MyTextInfo]`。
- `ctx.actions.write(output, content)`：写出一个内容在分析阶段就已确定的文件。它不启动进程，所以速度快，而且在所有平台上都能用。
- `File.short_path`：文件相对于工作区的路径，适合用在给人看的输出里。

### 任务

1. 定义 `MyTextInfo`，包含三个字段：
   - `src`：原始输入文件（`hello.txt`）
   - `file`：加了前缀的输出文件
   - `prefix`：实际使用的前缀
2. 让 `text_prefix` 返回它。
3. 实现 `text_summary`：只有一个要求 `MyTextInfo` 的属性 `src`，输出 `<name>.summary.txt`。
4. 在 `example/BUILD.bazel` 里加一个目标 `summary_of_prefixed_hello`。

报告里要把两个路径分清楚：原始输入是 *Source File*，`text_prefix` 的输出是 *Prefixed File*。

### 检查点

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

### 常见错误

- 把 `text_summary` 的 `src` 直接指向 `hello.txt`，读一读 `providers` 约束报出的错误。

### 练习

- 给 Provider 加一个你自己选的字段（比如前缀长度），并在摘要里输出它。

---

## 第 3 课：整理成规则集

### 目标

按社区规则集的惯例组织代码：`defs.bzl` 只提供很小的公共 API，实现细节藏在 `private/` 里。用户只从 `defs.bzl` 里 `load()`，你重新组织内部代码时就不会影响到他们。

### 概念

- **公开与私有**：`private/` 下的一切都是实现细节，`defs.bzl` 重新导出允许用户使用的部分。
- Starlark 里的重新导出：在 `defs.bzl` 中 `load()` 这些符号，再赋值给公开的名字。
- `visibility`：哪些 package 可以依赖某个目标。
- `@bazel_skylib//:bzl_library.bzl` 里的 `bzl_library`：声明一个 `.bzl` 文件以及它 load 了哪些文件，文档生成工具和其他 `.bzl` 库会依赖它。这需要在 `MODULE.bazel` 里加上 `bazel_dep(name = "bazel_skylib", version = ...)`（当前版本请查 [Bazel Central Registry](https://registry.bazel.build/modules/bazel_skylib)）。

### 任务

1. 把 `mytext/text_rules.bzl` 移到 `mytext/private/text_rules.bzl`，并给 `mytext/private/` 加一个 `BUILD.bazel`。
2. 新建 `mytext/defs.bzl`，重新导出 `text_prefix`、`text_summary` 和 `MyTextInfo`。
3. 修改 `example/BUILD.bazel`，只从 `//rules_mytext/mytext:defs.bzl` load。
4. 给 `defs.bzl` 和 `private/text_rules.bzl` 加上 `bzl_library` 目标。

### 检查点

```bash
bazel build //rules_mytext/...
```

产物和第 2 课完全一样。

### 常见错误

- 在 `example/BUILD.bazel` 里直接从 `private/` load：能跑，但之后每次调整内部结构都会让用户的代码出错。想一想，这正是 `private/` 存在的原因。

### 练习

- 重命名 `private/text_rules.bzl` 里的某个辅助函数。应该没有任何 `BUILD` 文件需要改动。

---

## 第 4 课：测试 I：检查产物

### 目标

加上把生成的文件和预期文件做对比的测试。它们会成为第 6、7 课的安全网。

### 概念

- `bazel test` 和测试目标；日志在 `bazel-testlogs/` 下，加 `--test_output=errors` 可以直接打印失败信息。
- `@bazel_skylib//rules:diff_test.bzl` 里的 `diff_test`：两个文件完全相同时通过，在 Windows 上也能用。
- **Golden 文件**：提交到仓库里的预期输出。

### 任务

1. 新建 `rules_mytext/tests/`，为两个产物各准备一个 golden 文件。
2. 为 `//rules_mytext/example:prefixed_hello` 和 `//rules_mytext/example:summary_of_prefixed_hello` 各加一个 `diff_test`。

### 检查点

```bash
bazel test //rules_mytext/tests:all
```

### 常见错误

- 修改 `example/BUILD.bazel` 里的前缀，读一读失败测试的输出。
- golden 文件末尾多了一个产物里没有的换行（或者反过来）。

### 练习

- 再加一个例子，前缀里包含空格、引号和 `$`，并为它写一个 `diff_test`。这能证明 `args()` 确实处理好了转义。

---

## 第 5 课：测试 II：分析测试

### 目标

在分析阶段测试规则*声明*了什么（Provider、Action、报错），不执行任何东西。

### 概念

- `@bazel_skylib//lib:unittest.bzl` 里的 `analysistest` 和 `asserts`。
- `analysistest.make(impl)` 创建一个测试规则；在里面用 `analysistest.target_under_test(env)` 拿到被测目标。
- `analysistest.target_actions(env)`：被测目标注册的 Action，可以查看它们的 `mnemonic`、`inputs`、`outputs` 和 `argv`。
- 失败用例：`analysistest.make(impl, expect_failure = True)` 配合 `asserts.expect_failure(env, "报错信息的一部分")`。
- 只为测试而存在的目标要加 `tags = ["manual"]`，这样 `bazel build //...` 会跳过它们。

### 任务

编写 `rules_mytext/tests/text_rules_test.bzl`，包含：

1. **Provider 测试**：`MyTextInfo.prefix`、`src`、`file` 的值符合预期；
2. **Action 测试**：`text_prefix` 注册了一个 Action，输入和输出符合预期；
3. **失败测试**：`text_summary` 的 `src` 传入普通文件时，分析阶段失败。

把它们放进一个 `test_suite`，或者用一个 macro 统一声明。

### 检查点

```bash
bazel test //rules_mytext/tests:all
```

### 常见错误

- 忘了给失败测试中那个故意写错的目标加 `tags = ["manual"]`，然后运行 `bazel build //...`。

### 练习

- 断言 `text_summary` 只注册了写文件的 Action，从不启动进程。（提示：看 Action 的 `mnemonic`。）

---

## 第 6 课：用 Go 工具替换 Shell

### 目标

去掉对 Bash 的依赖：用 `ctx.actions.run` 调用一个小 Go 程序来替换 `run_shell`。第 4、5 课的测试应该继续通过，只有检查旧 Shell Action 的断言可能需要更新。

### 概念

- 为什么 `run_shell` 影响跨平台：在 Windows 上需要 MSYS2 或 Git Bash，而且各平台的 Shell 转义规则不同。
- 用 `bazel_dep` 引入 `rules_go`，再用 `go_sdk` 模块扩展下载 Go SDK。SDK 由 Bazel 管理，本机不需要安装任何东西。
- `@rules_go//go:def.bzl` 里的 `go_binary`。
- `ctx.actions.run(executable = ..., arguments = [...], inputs = [...], outputs = [...], mnemonic = ...)`。
- 私有工具属性：`"_tool": attr.label(default = ..., executable = True, cfg = "exec")`。开头的下划线表示用户不能设置它。**`cfg = "exec"`** 表示按执行 Action 的机器来构建工具，而不是按你要构建的目标平台；缺了它，交叉编译就会出问题。

### 任务

1. 在 `MODULE.bazel` 里加上 `rules_go` 并注册 Go SDK。版本请用 [Bazel Central Registry](https://registry.bazel.build/modules/rules_go) 上的最新版。
2. 编写 `mytext/private/prefix_tool/main.go`：接收 `prefix`、`src`、`out` 三个参数，先写前缀，再写原文件内容。
3. 为它加一个 `go_binary`。
4. 把 `text_prefix` 改成通过 `_tool` 属性和 `ctx.actions.run` 来执行。

### 检查点

```bash
bazel test //rules_mytext/tests:all
grep -r run_shell rules_mytext/mytext   # 应该没有输出
```

### 常见错误

- 漏掉 `cfg = "exec"`，然后想一想为不同 CPU 构建时会发生什么。
- 漏掉 `executable = True`：`ctx.executable._tool` 就不存在。

### 练习

- 给 Go 工具加一个 `--suffix` 参数，并作为规则属性暴露出来（和第 1 课的练习是同一个功能，这次不用 Shell 实现）。

---

## 第 7 课：Toolchain

### 目标

用 Bazel 的 toolchain 机制把工具和规则解耦，让用户不改规则就能换上别的工具。

### 概念

- 什么时候值得用 toolchain：用户需要替换工具，或者不同平台需要不同的二进制。只有一个内部工具时，老实说是过度设计；这里是为了学习这个机制。
- 四个组成部分：
  1. `toolchain_type(name = "toolchain_type")`：相当于"接口"。
  2. 一个 toolchain 规则，返回装着工具的 `platform_common.ToolchainInfo(...)`。
  3. `toolchain(name = ..., toolchain = ..., toolchain_type = ...)`，可以再加 `exec_compatible_with` / `target_compatible_with`。
  4. `MODULE.bazel` 里的 `register_toolchains(...)`。
- 规则这边：声明 `toolchains = ["//rules_mytext/mytext:toolchain_type"]`，再通过 `ctx.toolchains["//rules_mytext/mytext:toolchain_type"]` 取用。
- `--toolchain_resolution_debug=<正则>` 会说明 Bazel 选了哪个 toolchain 以及原因。

### 任务

1. 在 `mytext/BUILD.bazel` 里声明 `toolchain_type`。
2. 编写 `mytext/private/toolchain.bzl`，定义一个对外提供 Go 工具的 `mytext_toolchain` 规则。
3. 新建 `mytext/toolchains/BUILD.bazel`，定义默认 toolchain，并在 `MODULE.bazel` 里注册。
4. 把 `text_prefix` 改成从 toolchain 获取工具，删掉 `_tool`。

### 检查点

```bash
bazel test //rules_mytext/tests:all
bazel build //rules_mytext/example:prefixed_hello \
  --toolchain_resolution_debug='//rules_mytext/mytext:toolchain_type'
```

### 常见错误

- 注释掉 `register_toolchains`，读一读 "no matching toolchains" 报错。

### 练习

- 再写一个 toolchain，让它的工具把文本转成大写。注册它，看看哪个 toolchain 被选中，再用 `--extra_toolchains` 在两者之间切换。

---

## 第 8 课（可选）：独立模块、交叉编译与发布

### 目标

把 `rules_mytext/` 变成一个真正的规则集：拥有自己的模块，本仓库像使用其他外部依赖一样使用它。然后交叉编译工具，并了解发布需要哪些步骤。

### 概念

- **模块边界**：有自己 `MODULE.bazel` 的目录是一个独立模块，有自己的依赖。在模块内部，`//mytext:defs.bzl` 指向它自己的文件；在外部则写成 `@rules_mytext//mytext:defs.bzl`。
- 根模块里的 `bazel_dep(name = "rules_mytext")` 加 `local_path_override(module_name = "rules_mytext", path = "rules_mytext")`。
- `.bazelignore`：让根模块不再把 `rules_mytext/` 当作自己的 package。
- `dev_dependency = True`：只有规则集自己的测试才需要的依赖（例如测试工具），不会强加给用户。
- 非根模块里的 `register_toolchains`，以及根模块如何覆盖它。
- 交叉编译：`--platforms=@rules_go//go/toolchain:windows_amd64` 可以在 macOS 或 Linux 上构建 Windows 版的 Go 工具。
- 发布到 [Bazel Central Registry](https://github.com/bazelbuild/bazel-central-registry)：带版本号的发布包、`source.json`、`presubmit.yml`。

### 任务

1. 新建 `rules_mytext/MODULE.bazel`，写上 `module(name = "rules_mytext", version = "0.1.0")`，并把 `rules_go` / `bazel_skylib` 依赖和 `register_toolchains` 移进去。
2. 把规则集内部的 label 从 `//rules_mytext/...` 改成 `//...`。
3. 在根目录的 `.bazelignore` 里加上 `rules_mytext`，并在根 `MODULE.bazel` 里通过 `local_path_override` 依赖它。
4. 在根模块里加一个使用方目标，从 `@rules_mytext//mytext:defs.bzl` load。
5. 把 Go 工具交叉编译到另一个平台。
6. 写下（不必真的提交）发布 `rules_mytext` 到 BCR 需要准备什么。

### 检查点

```bash
# 在仓库根目录，作为使用方
bazel build //...
# 在独立模块内部
cd rules_mytext && bazel test //...
```

### 常见错误

- 迁移后，没写仓库名的 label 被解析到了错误的仓库。
- 忘了 `.bazelignore`，导致根模块把同一批文件看了两遍。

### 练习

- 把模块版本升到 `0.2.0`，写一条 changelog，记录从第 1 课到现在的变化。
