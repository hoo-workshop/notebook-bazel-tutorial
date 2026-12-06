"""apps/dotnet 下各项目共用的常量和宏。

宏统一设置目标框架（TARGET_FRAMEWORKS）和 nullable，避免在每个 BUILD 文件中重复：

- dotnet_library：包装 csharp_library，默认对所有包可见。
- dotnet_binary：包装 csharp_binary。
- dotnet_test：包装 csharp_nunit_test，用于 NUnit 单元测试。
- dotnet_smoke_test：包装 csharp_test，把程序本身作为冒烟测试运行。
"""

load("@rules_dotnet//dotnet:defs.bzl", "csharp_binary", "csharp_library", "csharp_nunit_test", "csharp_test")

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

def dotnet_binary(name, srcs, deps = [], nullable = "enable", **kwargs):
    csharp_binary(
        name = name,
        srcs = srcs,
        target_frameworks = TARGET_FRAMEWORKS,
        nullable = nullable,
        deps = deps,
        **kwargs
    )

def dotnet_test(name, srcs, deps = [], nullable = "enable", **kwargs):
    csharp_nunit_test(
        name = name,
        srcs = srcs,
        target_frameworks = TARGET_FRAMEWORKS,
        nullable = nullable,
        deps = deps,
        **kwargs
    )

def dotnet_smoke_test(name, srcs, deps = [], nullable = "enable", **kwargs):
    csharp_test(
        name = name,
        srcs = srcs,
        target_frameworks = TARGET_FRAMEWORKS,
        nullable = nullable,
        deps = deps,
        **kwargs
    )
