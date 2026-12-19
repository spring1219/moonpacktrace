"""Check real transitive imports with separate index and ZIP caches."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

CLI = Path(sys.argv[1]).resolve()
REGISTRY = Path(os.getenv("MOON_HOME") or Path.home() / ".moon") / "registry"


def check(root, case, expected, message, offline=True):
    out = root / case
    args = [CLI, "check-pack", "--tree", root / "lib", "--consumer", root / "client",
            "--target", "js", "--consumer-cmd", "moon test --target {target}",
            "--upstream-cache", root / "registry", "--out", out]
    if offline:
        args.extend(["--upstream", "offline"])
    result = subprocess.run(args, capture_output=True, text=True)
    assert result.returncode == expected, (case, result.stdout, result.stderr)
    report = json.loads((out / "report.json").read_bytes())
    target, = report["targets"]
    assert message in target["detail"], target["detail"]
    if expected == 2:
        assert target["status"] == "INFRA_ERROR" and target["cold_installs"] == 1
    else:
        assert report["pack_status"] == "PACK_VERIFIED"
    print(f'{case}: {report["pack_status"]} ({expected}), {message}')


def main(root):
    lib, client = root / "lib", root / "client"
    lib.mkdir()
    client.mkdir()
    (lib / "moon.mod").write_text(
        'name = "demo/lib"\nversion = "0.1.0"\nimport { "bobzhang/zip@0.1.4" }\n')
    (lib / "moon.pkg").write_text('import { "bobzhang/zip" }\n')
    (lib / "api.mbt").write_text(
        "pub fn empty() -> Bool { @zip.Archive::empty().is_empty() }\n")
    (client / "moon.mod").write_text(
        'name = "demo/app"\nversion = "0.1.0"\nimport { "demo/lib@0.1.0" }\n')
    (client / "moon.pkg").write_text('import { "demo/lib" }\n')
    (client / "case_test.mbt").write_text('test "empty" { assert_true(@lib.empty()) }\n')

    index = Path("index/user/bobzhang/zip.index")
    archive = Path("cache/bobzhang/zip/0.1.4.zip")
    if not (REGISTRY / index).is_file():
        raise SystemExit(f"Missing {REGISTRY / index}. Run moon update with MOON_REGISTRY_API=0 first.")
    cache = root / "registry"
    for rel in (index, archive):
        (cache / rel).parent.mkdir(parents=True)
    shutil.copyfile(REGISTRY / archive, cache / archive)
    check(root, "zip-only", 2, index.as_posix())
    check(root, "default-upstream", 2, index.as_posix(), offline=False)
    (cache / archive).unlink()
    shutil.copyfile(REGISTRY / index, cache / index)
    check(root, "index-only", 2, "bobzhang/zip/0.1.4.zip")
    shutil.copyfile(REGISTRY / archive, cache / archive)
    check(root, "complete", 0, "compiled dependency")
    (client / "moon.pkg").write_text("")
    (client / "case_test.mbt").write_text('test "unrelated" { assert_true(true) }\n')
    check(root, "unused", 2, "no compiled dependency interface")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="mpt-cache-") as directory:
        main(Path(directory))
