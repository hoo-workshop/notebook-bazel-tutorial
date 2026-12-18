"""Rules for rules_mytext."""

def _text_prefix_impl(ctx):
    # Analysis phase: nothing is read or written here. We only declare the
    # output and the action that will produce it during the execution phase.
    src = ctx.file.src

    # Name the output after the target so two targets in one package never clash.
    out = ctx.actions.declare_file(ctx.label.name + ".out.txt")

    # args() quotes values safely. Files are turned into their paths.
    # In the shell command below they become $1, $2, $3 and $4.
    args = ctx.actions.args()
    args.add(ctx.attr.prefix)
    args.add(src)
    args.add(ctx.attr.suffix)
    args.add(out)

    # "$(cat "$2")" drops the file's trailing newlines, so the suffix lands on
    # the same line as the last line of text. printf then adds exactly one
    # newline at the end. ("\\n" in Starlark reaches the shell as "\n".)
    ctx.actions.run_shell(
        command = 'printf "%s%s%s\\n" "$1" "$(cat "$2")" "$3" > "$4"',
        arguments = [args],
        inputs = [src],
        outputs = [out],
        mnemonic = "TextPrefix",
        progress_message = "Decorating %{input}",
    )

    return [DefaultInfo(files = depset([out]))]

text_prefix = rule(
    implementation = _text_prefix_impl,
    attrs = {
        "prefix": attr.string(
            default = "",
            doc = "Text to put before the file's content.",
        ),
        "src": attr.label(
            allow_single_file = [".txt"],
            mandatory = True,
            doc = "The text file to decorate.",
        ),
        "suffix": attr.string(
            default = "",
            doc = "Text to put after the file's content, on the same line as its last line.",
        ),
    },
    doc = """Writes `<prefix><content of src><suffix>` to `<name>.out.txt`.

    Trailing newlines of `src` are dropped before the suffix is added, and the
    output always ends with exactly one newline.
    """,
)
