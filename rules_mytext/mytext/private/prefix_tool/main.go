// Command prefix_tool writes <prefix><content of src><suffix> and a newline to out.
//
// It replaces the shell command that text_prefix used to run, and produces
// the same bytes:
//
//	printf "%s%s%s\n" "$PREFIX" "$(cat "$SRC")" "$SUFFIX" > "$OUT"
//
// Usage:
//
//	prefix_tool --prefix '>>> ' --suffix ' <<<' --src in.txt --out out.txt
package main

import (
	"flag"
	"fmt"
	"os"
	"strings"
)

// decorate returns prefix + content + suffix + "\n".
//
// Trailing newlines of content are removed first, as $(cat file) does in the
// shell. Without this, a file ending in "\n" would put the suffix on its own
// line.
func decorate(prefix, content, suffix string) string {
	return prefix + strings.TrimRight(content, "\n") + suffix + "\n"
}

func run(args []string) error {
	fs := flag.NewFlagSet("prefix_tool", flag.ContinueOnError)
	prefix := fs.String("prefix", "", "text written before the content")
	suffix := fs.String("suffix", "", "text written after the content")
	src := fs.String("src", "", "input file (required)")
	out := fs.String("out", "", "output file (required)")
	if err := fs.Parse(args); err != nil {
		return err
	}
	if *src == "" || *out == "" {
		return fmt.Errorf("--src and --out are required")
	}
	if fs.NArg() > 0 {
		return fmt.Errorf("unexpected arguments: %q", fs.Args())
	}

	content, err := os.ReadFile(*src)
	if err != nil {
		return err
	}
	return os.WriteFile(*out, []byte(decorate(*prefix, string(content), *suffix)), 0o644)
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "prefix_tool:", err)
		os.Exit(1)
	}
}
