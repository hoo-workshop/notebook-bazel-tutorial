# Rust + Bazel 学习笔记

[English](NOTES.md) | 简体中文

本目录用 Bazel 构建一个简单的 Rust 计算器，同时保留 Cargo 配置，两套工具都能构建。

## 文件结构

```
apps/rust/
├── NOTES.md                 英文版笔记
├── NOTES.zh-CN.md           本笔记（中文版）
├── Cargo.toml               Cargo workspace，列出成员 crate
├── Cargo.lock               Cargo 自动生成的依赖锁定文件
├── calculator/              crate：可执行程序
│   ├── BUILD.bazel          rust_binary
│   ├── Cargo.toml
│   └── src/
│       └── main.rs
└── utilities/               crate：库
    ├── BUILD.bazel          rust_library + rust_test
    ├── Cargo.toml
    └── src/
        ├── lib.rs           crate 入口，声明并导出各模块
        ├── adder.rs         add() 及其测试
        └── subtractor.rs    subtract() 及其测试
```

布局原则：**一个 crate 一个目录**。每个 crate 目录里放一个 `BUILD.bazel` 和一个 `Cargo.toml`，源码放在 `src/` 下。

`apps/rust/` 本身没有 `BUILD.bazel`，它只是一个普通目录，不是 Bazel 包。

## 前提：引入 rules_rust

Bazel 本身不认识 Rust。`rust_binary`、`rust_library`、`rust_test` 这些规则和 Rust 编译器都由 `rules_rust` 提供，所以要先做两件事：

1. **在仓库根目录的 `MODULE.bazel` 里声明依赖**（整个仓库只需写一次）：

   ```python
   bazel_dep(name = "rules_rust", version = "0.75.0")
   ```

   Bazel 会从 Bazel Central Registry 下载 rules_rust，并使用它自带的 Rust toolchain，与本机安装的 `cargo` / `rustc` 无关。

2. **在每个 `BUILD.bazel` 的开头用 `load` 导入要用的规则**：

   ```python
   load("@rules_rust//rust:defs.bzl", "rust_library", "rust_test")
   ```

   - `@rules_rust`：外部仓库名，就是 `MODULE.bazel` 里 `bazel_dep` 的 `name`。
   - `//rust:defs.bzl`：该仓库里定义规则的文件。
   - 后面的字符串：要导入的规则名，用到哪个写哪个。没有 `load` 的规则不能使用。

## 各文件说明

### `calculator/BUILD.bazel`

```python
load("@rules_rust//rust:defs.bzl", "rust_binary")

rust_binary(
    name = "calculator",               # target 名，也是 crate 名
    srcs = ["src/main.rs"],            # 放进沙箱编译的源文件
    edition = "2021",
    deps = ["//apps/rust/utilities"],  # 依赖 utilities 库（简写 label）
)
```

### `utilities/BUILD.bazel`

```python
rust_library(
    name = "utilities",
    srcs = glob(["src/**/*.rs"]),  # src/ 下所有 .rs 文件
    crate_root = "src/lib.rs",     # rustc 从这个文件开始编译
    edition = "2021",
    visibility = ["//visibility:public"],  # 允许其他包依赖
)

rust_test(
    name = "adder_test",
    crate = ":utilities",   # 以测试模式编译 utilities 的源码
    args = ["adder::"],     # 只运行 adder:: 开头的测试
)
# subtractor_test 写法相同，args = ["subtractor::"]
```

### `utilities/src/lib.rs`

```rust
pub mod adder;        // 声明子模块，对应 adder.rs
pub mod subtractor;

pub use adder::add;   // 重新导出，让调用方可以直接写 utilities::add
pub use subtractor::subtract;
```

### Cargo 文件

- `apps/rust/Cargo.toml`：workspace，`members = ["calculator", "utilities"]`。
- `calculator/Cargo.toml`：通过 `utilities = { path = "../utilities" }` 依赖库。
- `utilities/Cargo.toml`：`src/lib.rs` 是 Cargo 的默认库入口，不需要额外配置。

## 常用命令

| 用途 | Bazel | Cargo（在 `apps/rust/` 下执行） |
|---|---|---|
| 运行 | `bazel run //apps/rust/calculator` | `cargo run` |
| 构建全部 | `bazel build //apps/rust/...` | `cargo build` |
| 测试全部 | `bazel test //apps/rust/...` | `cargo test` |
| 单个测试 | `bazel test //apps/rust/utilities:adder_test` | `cargo test adder::` |
| 显示测试输出 | 加 `--test_output=all` | 默认显示 |

### 一次执行 `apps/rust/` 下的全部 target

| 命令 | 能否一次全部执行 | 说明 |
|---|---|---|
| `bazel build //apps/rust/...` | ✅ | 构建全部 4 个 target |
| `bazel test //apps/rust/...` | ✅ | 运行全部测试 target |
| `bazel query //apps/rust/...` | ✅ | 列出全部 target |
| `bazel run //apps/rust/...` | ❌ | 报错 `Only a single target can be run` |

`bazel run` 一次只能运行一个可执行 target，这样程序可以独占终端的输入输出；库（`rust_library`）本身也不能运行。日常和 CI 中最常用的是 `build` 和 `test` 这两条。

如果以后需要一次运行多个程序，可以：

- 使用第三方规则集 `rules_multirun`，把多个可执行 target 组合成一个 target；
- 或写一个 `sh_binary` 脚本依次调用各个程序，再 `bazel run` 这个脚本。

## 要点

- **包（package）**：一个 `BUILD.bazel` 所在的目录，加上它下面所有还没有自己 `BUILD.bazel` 的子目录。一个包里的 target 只能直接使用本包内的文件，跨包只能通过 label 依赖。
- **label**：`//包路径:target名`。target 名和目录名相同时可以简写，例如 `//apps/rust/utilities` 就等于 `//apps/rust/utilities:utilities`。
- **`/...` 和 `:all` 的区别**：`//apps/rust/...` 包括所有子包；`//x:all` 只包括 `x` 这一个包。
- **`srcs` 和 `crate_root` 的分工**：`srcs` 决定哪些文件放进沙箱，`crate_root` 决定 rustc 从哪个文件开始编译。入口文件和 `mod` 声明引用的文件都必须在 `srcs` 里。
- **crate 名**：默认等于 target 的 `name`，和目录名无关。代码里 `use` 的第一段就是 crate 名。
- **visibility**：target 默认只对本包可见，被其他包依赖时必须声明 `visibility`。
- **`rust_test` 的 `crate` 会继承库的配置**：指定 `crate = ":utilities"` 后，源码和 edition 都直接取自 `utilities`，在 `rust_test` 里再写 `edition` 也会被忽略。
- **测试分组的局限**：`adder_test` 和 `subtractor_test` 编译的是同一个 crate，改动任何一个源文件，两个测试的缓存都会失效。要做到真正独立，需要把 adder 和 subtractor 拆成各自的 `rust_library`。
- **两套配置要同步**：crate 名、文件位置、依赖关系有变化时，`BUILD.bazel` 和 `Cargo.toml` 都要改。
