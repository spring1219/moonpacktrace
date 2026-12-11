# Cross-target release example

With `moon`, a native C toolchain and Node.js on `PATH`, run from the repository root:

```text
moon build src/cmd/moonpacktrace --target native --release --deny-warn
node examples/cross-target-demo/demo.mjs
```

The demo accepts an optional CLI executable path as its first argument. It writes packages and reports to a new temporary directory and prints the location. It works offline once MoonPackTrace is built. The example modules have no external dependencies.

The original example library returns 42 on all three backends. The checked-in `omitted-ranges.zip` was produced by `moon package` with the supplied `.moonignore`. The compiler checks JS during packaging, and the ZIP omits the range files needed by `wasm-gc` and `native`. Each failing backend needs a different file. The script exercises `diff`, `diagnose`, and `replay`, then runs the release gate twice. `check-pack` blocks the defective archive with exit `20`. In a temporary copy with both files included, all three targets pass and the gate exits `0`.

The defective gate uses `--strategy adaptive` with six unrelated files. For each failing backend, the demo checks that one probe locates the missing file and that its removal check points to the failed rollback. The healthy JS target has no removal checks.
