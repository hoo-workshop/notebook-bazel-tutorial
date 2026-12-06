# Python + Bazel notes

English | [简体中文](NOTES.zh-CN.md)

This directory builds a simple Python calculator with Bazel. The uv configuration is kept as well, so both tools can run it.

## Layout

```
apps/python/
├── NOTES.md                 These notes (English)
├── NOTES.zh-CN.md           Chinese version of these notes
├── .python-version          Python version used by uv (3.12)
├── pyproject.toml           uv project configuration (an application, not packaged)
├── uv.lock                  uv lockfile
├── calculator/              Binary
│   ├── BUILD.bazel          py_binary + smoke test py_test
│   └── main.py
└── utilities/               Library
    ├── BUILD.bazel          py_library + py_test × 2
    ├── __init__.py          Package entry point; exports add and subtract
    ├── adder.py
    ├── adder_test.py
    ├── subtractor.py
    └── subtractor_test.py
```

The project uses the **flat layout**: package directories sit directly in the project root, with no `src/`. This is an application that is not published to PyPI, and Bazel never "installs" packages, so the isolation a `src/` layout provides would add nothing here.

`apps/python/` itself has no `BUILD.bazel`; it is a plain directory, not a Bazel package.

## Prerequisite: bring in rules_python

Bazel 9 no longer has built-in Python rules; `py_binary`, `py_library` and `py_test` all come from `rules_python`.

1. **Declare the dependency and toolchain in `MODULE.bazel` at the repo root** (once for the whole repo):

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

   - `python.toolchain`: Bazel downloads its own Python 3.12, independent of the Python on your machine or in `.venv`.
   - `is_default = True`: without it, rules_python falls back to its own built-in default version, which is not necessarily 3.12.
   - `explicit_init_py`: turns off the deprecated behaviour of creating `__init__.py` files automatically. Every `__init__.py` must be created by hand and listed in `srcs`.

2. **`load` the rules you use at the top of each `BUILD.bazel`**, one file per rule:

   ```python
   load("@rules_python//python:py_library.bzl", "py_library")
   load("@rules_python//python:py_test.bzl", "py_test")
   ```

   Load every rule you use. Forgetting one fails with `name 'py_test' is not defined`.

## Files

### `utilities/BUILD.bazel`

```python
py_library(
    name = "utilities",
    srcs = [
        "__init__.py",
        "adder.py",
        "subtractor.py",
    ],
    imports = [".."],                      # Adds apps/python/ to the import path
    visibility = ["//visibility:public"],
)

py_test(
    name = "adder_test",          # Same as the file name adder_test.py, so no main is needed
    srcs = ["adder_test.py"],
    deps = [":utilities"],
)
# subtractor_test is the same
```

- **`imports = [".."]`**: the path is relative to this BUILD file's directory, so `..` is `apps/python/`. rules_python imports from the repo root by default; without this line you would have to write `from apps.python.utilities import add`.
- **Test files are not in `srcs`**: if you switch to `glob(["*.py"])`, add `exclude = ["*_test.py"]`.

### `calculator/BUILD.bazel`

```python
py_binary(
    name = "calculator",
    srcs = ["main.py"],
    main = "main.py",          # The target name differs from the file name, so the entry point must be given
    deps = ["//apps/python/utilities"],
)

py_test(
    name = "calculator_smoke_test",
    srcs = ["main.py"],
    main = "main.py",
    deps = ["//apps/python/utilities"],
)
```

- **Smoke test**: runs `main.py` itself as a test and passes when it exits with code 0. It only checks that the program runs, not that its output is correct.
- A `py_test` cannot depend on a `py_binary` through `deps` (`deps` only accepts libraries), so `main.py` goes directly into `srcs`.

### `utilities/__init__.py`

```python
from utilities.adder import add
from utilities.subtractor import subtract

__all__ = ["add", "subtract"]
```

It plays the same role as Rust's `lib.rs`: callers can write `from utilities import add` directly.

## Common commands

| Task | Bazel | uv (run in `apps/python/`) |
|---|---|---|
| Run | `bazel run //apps/python/calculator` | `uv run python -m calculator.main` |
| Test everything | `bazel test //apps/python/...` | `uv run python -m unittest discover -t . -s utilities -p "*_test.py"` |
| Single test | `bazel test //apps/python/utilities:adder_test` | `uv run python -m unittest utilities.adder_test` |

With uv, run `python -m calculator.main`, not `python calculator/main.py`; the latter cannot find `utilities`.

## Label scope

| Pattern | Refers to |
|---|---|
| `//apps/python/utilities` | Only the `utilities` target (shorthand for `:utilities`) |
| `//apps/python/utilities:all` | Every target in the `utilities` package |
| `//apps/python/...` | Every target in every package under `apps/python` |

- `bazel test //apps/python/utilities` fails with `No test targets were found`: the shorthand points only at the `py_library`, not at the tests in the package.
- Whenever the pattern covers no test targets at all, `bazel test` fails, even with `--build_tests_only`.

## Key points

- **Module names come from directory paths**: unlike Rust, where the crate name comes from the target's `name`, Python import paths are determined by the directory layout and `imports`.
- **Tests are naturally independent**: each `*_test.py` is its own file with its own `py_test`, so there is no need for `args` filtering as in Rust. They all depend on the whole `utilities` library, though, so changing any source file invalidates every test's cache.
- **Don't mix up `py_library` and `py_binary`**: use `py_library` for libraries and `py_binary` only for programs with an entry point.
- **Keep both configurations in sync**: when adding packages or moving directories, update both `BUILD.bazel` and the uv run/test commands.
