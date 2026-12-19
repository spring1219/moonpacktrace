"""Distinguish unsafe ZIP paths from invalid manifests using the public CLI."""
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


def audit_manifests(cli, root):
    tree = root / "module"
    tree.mkdir()
    consumer = root / "consumer"
    consumer.mkdir()
    (consumer / "moon.mod").write_text(
        'name = "audit/client"\nversion = "0.1.0"\nimport { "audit/lib@0.1.0" }\n',
        encoding="utf-8",
    )
    # A bad consumer or a missing compiler can also give exit 2. Require the
    # manifest-specific diagnostic before counting a refusal as successful.
    cases = [
        ("owner", "sample", "0.1.0", "", "invalid module name"),
        ("version", "audit/lib", "1 0", "", "invalid character in version"),
        ("dependency", "audit/lib", "0.1.0", "bad name/lib@0.1.0", "invalid dependency"),
        ("owner-path", "audit/../lib", "0.1.0", "", "invalid module name"),
        ("version-path", "audit/lib", "../0.1.0", "", "invalid version"),
        ("dependency-path", "audit/lib", "0.1.0", "audit/../lib@0.1.0", "invalid dependency"),
        ("collision", "audit/lib", "0.1.0", "", "UNSAFE_PATH_REJECTED"),
    ]
    for label, name, version, dependency, reason in cases:
        manifest = f'name = "{name}"\nversion = "{version}"\n'
        if dependency:
            manifest += f'import {{ "{dependency}" }}\n'
        collision = label == "collision"
        files = {"moon.mod": manifest.encode(), "moon.pkg": b""}
        zip_path = root / f"{label}.zip"
        with ZipFile(zip_path, "w") as archive:
            for path, data in files.items():
                (tree / path).write_bytes(data)
                archive.writestr(path, data)
            if collision:
                archive.writestr("./moon.pkg", b"")
        inputs = ["--zip", zip_path, "--tree", tree]
        diff = subprocess.run([cli, "diff", *inputs, "--json"], capture_output=True, timeout=30)
        rejected = json.loads(diff.stdout)["rejected_unsafe_paths"]
        if diff.returncode != (15 if collision else 0) or bool(rejected) != collision:
            raise RuntimeError(f"{label}: unexpected diff result {diff.returncode}, {rejected}")
        diag = subprocess.run(
            [cli, "diagnose", *inputs, "--consumer", consumer, "--target", "js",
             "--upstream", "offline", "--out", root / f"report-{label}"],
            capture_output=True, timeout=30,
        )
        output = diag.stdout + diag.stderr
        if diag.returncode != (15 if collision else 2) or reason.encode() not in output:
            raise RuntimeError(f"{label}: unexpected diagnose result {diag.returncode}, {output!r}")
    print("Verified six manifest refusals (diff 0, diagnose 2) and a ZIP collision (both 15)")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="mpt-path-") as folder:
        cli = args.cli.resolve(strict=True)
        audit(cli, Path(folder))
        audit_manifests(cli, Path(folder))
