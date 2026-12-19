"""Exercise the public diff --json contract without extracting the test ZIPs."""
import argparse
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile


def audit(cli, root):
    tree = root / "lib"
    tree.mkdir()
    manifest = b'name = "audit/paths"\nversion = "0.1.0"\n'
    (tree / "moon.mod").write_bytes(manifest)
    zip_path = root / "sample.zip"
    # zipfile truncates names at NUL. Exercise U+0000 in MoonBit unit tests.
    controls = [*range(1, 32), *range(127, 160)]
    ordinary = [32, 126, 160, 0xE9, 0x6587, 0x1F319]
    failures = []
    for cp in controls + ordinary:
        with ZipFile(zip_path, "w") as archive:
            archive.writestr("moon.mod", manifest)
            archive.writestr(f"part{chr(cp)}a.txt", b"example")
        result = subprocess.run([cli, "diff", "--zip", zip_path, "--tree", tree, "--json"],
                                capture_output=True, timeout=30)
        expected = 15 if cp in controls else 0
        try:
            rejected = json.loads(result.stdout)["rejected_unsafe_paths"]
        except (ValueError, KeyError) as err:
            raise RuntimeError(f"U+{cp:04X}: no JSON evidence: {result.stderr!r}") from err
        if result.returncode != expected or bool(rejected) != bool(expected):
            failures.append(f"U+{cp:04X} expected={expected} exit={result.returncode} rejected={bool(rejected)}")
    if failures:
        raise SystemExit("\n".join(failures))
    print(f"Verified {len(controls)} rejected control characters and {len(ordinary)} valid names")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="mpt-path-") as folder:
        audit(args.cli.resolve(strict=True), Path(folder))
