"""Public API of rules_mytext."""

load(
    "//rules_mytext/mytext/private:text_rules.bzl",
    _MyTextInfo = "MyTextInfo",
    _text_prefix = "text_prefix",
    _text_summary = "text_summary",
)

MyTextInfo = _MyTextInfo
text_prefix = _text_prefix
text_summary = _text_summary
