# Cross-target release example

With `moon`, a native C toolchain and Node.js on `PATH`, run from the repository root:

```text
moon build src/cmd/moonpacktrace --target native --release --deny-warn
node examples/cross-target-demo/demo.mjs
```

The demo accepts an optional CLI executable path as its first argument. It writes packages and reports to a new temporary directory and prints the location. It works offline once MoonPackTrace is built. The example modules have no external dependencies.

The original example library returns 42 on all three backends. The checked-in `omitted-ranges.zip` was produced by `moon package` with `omitted-ranges.moonignore` copied to `.moonignore` in a temporary library. The compiler checks JS during packaging, and the ZIP omits the range files needed by `wasm-gc` and `native`. Each failing backend needs a different file. The script exercises `diff`, `diagnose`, and `replay`, then runs the release gate twice. `diagnose` exits `10` because JS already passes, even though the other two targets report `RECOVERED`. Check each entry in `report.json` under `targets`. For a release decision, use `check-pack`. It blocks the defective archive with exit `20`. In a temporary copy with both files included, all three targets pass and the gate exits `0`.

The defective gate uses `--strategy adaptive` with six unrelated files. For each failing backend, the demo checks that one probe locates the missing file and that its removal check points to the failed rollback. The healthy JS target has no removal checks.

Both the repository and the 0.6.2+ distributions (including 0.6.5) include the complete library. The demo copies the ignore rules into a temporary directory so they only affect the intended package. For the older 0.6.1 distribution, use its bundled demo script to restore the missing inputs. To test a distributed ZIP, extract it and run its demo with the path to a built CLI. Set `MPT_REPLAY_EXPORT` to a new directory to retain a portable copy of the defective package, source tree, consumer and report for offline replay on another host.
