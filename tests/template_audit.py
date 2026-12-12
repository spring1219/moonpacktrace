"""Execute the example workflow's real Bash steps against disposable repositories."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

import yaml

ROOT = Path(__file__).resolve().parents[1]
TEMPLATE = ROOT / "examples/github-action/release-pack-gate.yml"
JOB = yaml.safe_load(TEMPLATE.read_text(encoding="utf-8"))["jobs"]["check-pack"]
ENV = JOB["env"]
STEPS = {step["name"]: step["run"] for step in JOB["steps"] if "run" in step}


def execute(name, cwd, temp, expected):
    result = subprocess.run(
        ["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", STEPS[name]],
        env={**os.environ, **ENV, "RUNNER_TEMP": str(temp)},
        cwd=cwd, text=True, capture_output=True,
    )
    if result.returncode != expected:
        raise RuntimeError(f"{name}: expected {expected}, got {result.returncode}\n"
                           f"{result.stdout}{result.stderr}")


def fixture(tree, case):
    # Same package version and test runner for all three published outcomes.
    tree.mkdir()
    (tree / "moon.mod").write_text('name = "demo/gate"\nversion = "0.1.0"\n')
    (tree / "moon.pkg").touch()
    (tree / "api.mbt").write_text("pub fn reading() -> Int { value() }\n")
    (tree / "value.mbt").write_text("fn value() -> Int { 42 }\n")
    ignored = "value.mbt\n" if case == "missing" else ""
    (tree / ".moonignore").write_text("examples/\n" + ignored)
    consumer = tree / ENV["CONSUMER_FIXTURE"]
    consumer.mkdir(parents=True)
    (consumer / "moon.mod").write_text(
        'name = "demo/client"\nversion = "0.1.0"\nimport { "demo/gate@0.1.0" }\n')
    linked = case != "unimported"
    (consumer / "moon.pkg").write_text('import { "demo/gate" }\n' if linked else "")
    expression = "@gate.reading()" if linked else "40 + 2"
    (consumer / "case_test.mbt").write_text(f'test "reading" {{ assert_eq({expression}, 42) }}\n')


def main(root):
    assert re.fullmatch("[0-9a-f]{40}", ENV["MOONPACKTRACE_REF"])
    execute("Build MoonPackTrace", root, root, 0)
    print(f'Built template pin {ENV["MOONPACKTRACE_REF"]}', flush=True)
    for case, code, status in [
        ("healthy", 0, "ORIGINAL_ALREADY_PASSES"),
        ("missing", 20, "RECOVERED"),
        ("unimported", 2, "INFRA_ERROR"),
    ]:
        tree = root / case
        fixture(tree, case)
        # Match a fresh runner for each invocation while sharing the pinned build.
        temp = root / f"{case}-temp"
        temp.mkdir()
        (temp / "moonpacktrace-tool").symlink_to(root / "moonpacktrace-tool", target_is_directory=True)
        execute("Verify the packaged library in a downstream module", tree, temp, code)
        report = json.loads((temp / "moonpacktrace-report/report.json").read_bytes())
        targets = report["targets"]
        assert [t["target"] for t in targets] == ["wasm-gc", "native", "js"]
        assert all(t["status"] == status for t in targets), targets
        if case == "missing":
            assert all(t["rollback_verified"] and t["recovered_files"] == ["value.mbt"] for t in targets)
        if case == "unimported":
            assert all("no compiled dependency interface" in t["detail"] for t in targets)
        print(f'{case}: {report["pack_status"]} ({code}), all three targets confirmed', flush=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="mpt-template-") as tmp:
        main(Path(tmp))
