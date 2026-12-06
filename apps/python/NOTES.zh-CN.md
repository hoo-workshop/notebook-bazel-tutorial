# Python + Bazel 学习笔记

[English](NOTES.md) | 简体中文

本目录用 Bazel 构建一个简单的 Python 计算器，同时保留 uv 配置，两套工具都能运行。

## 文件结构

```
apps/python/
├── NOTES.md                 英文版笔记
├── NOTES.zh-CN.md           本笔记（中文版）
├── .python-version          uv 使用的 Python 版本（3.12）
├── pyproject.toml           uv 项目配置（应用，不打包）
├── uv.lock                  uv 依赖锁定文件
├── calculator/              可执行程序
│   ├── BUILD.bazel          py_binary + 冒烟测试 py_test
│   └── main.py
└── utilities/               库
    ├── BUILD.bazel          py_library + py_test × 2
    ├── __init__.py          包入口，导出 add 和 subtract
    ├── adder.py
    ├── adder_test.py
    ├── subtractor.py
    └── subtractor_test.py
```

布局采用**平铺布局（flat layout）**：包目录直接放在项目根目录下，没有 `src/`。这是一个不发布到 PyPI 的应用，而且 Bazel 不会"安装"包，所以 src 布局的隔离作用在这里用不上。

`apps/python/` 本身没有 `BUILD.bazel`，它只是一个普通目录，不是 Bazel 包。

## 前提：引入 rules_python

Bazel 9 已经没有内置的 Python 规则，`py_binary`、`py_library`、`py_test` 都由 `rules_python` 提供。

1. **在仓库根目录的 `MODULE.bazel` 里声明依赖和 toolchain**（整个仓库只需写一次）：

   ```python
   bazel_dep(name = "rules_python", version = "2.5.2")

   python = use_extension("@rules_python//python/extensions:python.bzl", "python")
   python.toolchain(
       is_default = True,
       python_version = "3.12",
   )

   python_config = use_extension("@rules_python//python/extensions:config.bzl", "config")
   python_config.explicit_init_py(default = True)
   ```

   - `python.toolchain`：Bazel 会下载一个独立的 Python 3.12，与本机或 `.venv` 里的 Python 无关。
   - `is_default = True`：不写的话，rules_python 会使用它自己内置的默认版本，不一定是 3.12。
   - `explicit_init_py`：关闭"自动补 `__init__.py`"的旧行为（已弃用）。所有 `__init__.py` 都必须自己创建并写进 `srcs`。

2. **在每个 `BUILD.bazel` 开头用 `load` 导入要用的规则**，每个规则一个文件：

   ```python
   load("@rules_python//python:py_library.bzl", "py_library")
   load("@rules_python//python:py_test.bzl", "py_test")
   ```

   用到几个规则就 `load` 几个。漏写时会报 `name 'py_test' is not defined`。

## 各文件说明

### `utilities/BUILD.bazel`

```python
py_library(
    name = "utilities",
    srcs = [
        "__init__.py",
        "adder.py",
        "subtractor.py",
    ],
    imports = [".."],                      # 把 apps/python/ 加进 import 路径
    visibility = ["//visibility:public"],
)

py_test(
    name = "adder_test",          # 与文件名 adder_test.py 相同，不用写 main
    srcs = ["adder_test.py"],
    deps = [":utilities"],
)
# subtractor_test 写法相同
```

- **`imports = [".."]`**：路径相对于本 BUILD 所在目录，`..` 就是 `apps/python/`。rules_python 默认以仓库根目录为 import 起点，不加这一行就必须写 `from apps.python.utilities import add`。
- **`srcs` 不包含测试文件**：如果改用 `glob(["*.py"])`，要加上 `exclude = ["*_test.py"]`。

### `calculator/BUILD.bazel`

```python
py_binary(
    name = "calculator",
    srcs = ["main.py"],
    main = "main.py",          # target 名和文件名不同，必须指定入口
    deps = ["//apps/python/utilities"],
)

py_test(
    name = "calculator_smoke_test",
    srcs = ["main.py"],
    main = "main.py",
    deps = ["//apps/python/utilities"],
)
```

- **冒烟测试（smoke test）**：把 `main.py` 直接当作测试运行，退出码为 0 即 PASSED。它只能验证程序能跑起来，不能验证输出是否正确。
- `py_test` 不能通过 `deps` 依赖 `py_binary`（`deps` 只接受库），所以要把 `main.py` 直接写进 `srcs`。

### `utilities/__init__.py`

```python
from utilities.adder import add
from utilities.subtractor import subtract

__all__ = ["add", "subtract"]
```

作用相当于 Rust 的 `lib.rs`：让调用方可以直接写 `from utilities import add`。

## 常用命令

| 用途 | Bazel | uv（在 `apps/python/` 下执行） |
|---|---|---|
| 运行 | `bazel run //apps/python/calculator` | `uv run python -m calculator.main` |
| 测试全部 | `bazel test //apps/python/...` | `uv run python -m unittest discover -t . -s utilities -p "*_test.py"` |
| 单个测试 | `bazel test //apps/python/utilities:adder_test` | `uv run python -m unittest utilities.adder_test` |

用 uv 运行时要用 `python -m calculator.main`，不能直接 `python calculator/main.py`，否则找不到 `utilities`。

## label 的范围

| 写法 | 指向 |
|---|---|
| `//apps/python/utilities` | 只有 `utilities` 这一个 target（`:utilities` 的简写） |
| `//apps/python/utilities:all` | `utilities` 包里所有 target |
| `//apps/python/...` | `apps/python` 下所有包的所有 target |

- `bazel test //apps/python/utilities` 会报 `No test targets were found`：简写只指向 `py_library`，不包括包里的测试。
- 只要命令覆盖的范围里一个测试 target 都没有，`bazel test` 就会报错，加 `--build_tests_only` 也一样。

## 要点

- **模块名来自目录路径**：这一点和 Rust 不同。Rust 的 crate 名来自 target 的 `name`，Python 的 import 路径由目录结构和 `imports` 决定。
- **测试天然独立**：每个 `*_test.py` 是单独的文件，对应一个 `py_test`，不需要像 Rust 那样用 `args` 过滤。但它们都依赖整个 `utilities` 库，所以改动任意一个源文件，所有测试的缓存都会失效。
- **`py_library` 和 `py_binary` 不要混用**：库用 `py_library`，有入口文件的程序才用 `py_binary`。
- **两套配置要同步**：新增包或调整目录时，`BUILD.bazel` 和 uv 的运行、测试命令都要相应调整。
