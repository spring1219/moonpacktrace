"""Run against a real CLI, moon package and an isolated downstream JS consumer."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
DEMO = ROOT / "examples/cross-target-demo"
CLI = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else (
    ROOT / "_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe"
)


def run(cwd, *args, code=0):
    result = subprocess.run([CLI, *args], cwd=cwd, capture_output=True,
                            text=True, encoding="utf-8", errors="replace")
    assert result.returncode == code, (args, result.returncode, result.stdout, result.stderr)
    return result.stdout


def link(path, target):
    try:
        path.symlink_to(target, target_is_directory=target.is_dir())
        return True
    except OSError as exc:
        if os.name != "nt" or exc.winerror != 1314:
            raise
        print(f"SKIP {path.name}: Windows denied symlink creation (1314)")
        return False


def inputs(root, args):
    for flag, value in (("--consumer-cmd", "moon check --target {target}"), ("--tree", "."),
                        ("--out", "other"), ("--upstream", "https://example.invalid")):
        message = run(root, "check-pack", *args, "--target", "js", "--out", "invalid",
                      flag, value, code=2)
        assert flag in message and "duplicate" in message, message
    assert not (root / "invalid").exists()
    out = root / "out"
    out.mkdir()
    alias = root / "out-alias"
    destinations = [out, "./out"]
    if link(alias, out):
        destinations.append(alias)
    for name in ("report.json", "report.md"):
        archive = out / name
        shutil.copyfile(DEMO / "omitted-ranges.zip", archive)
        before = hashlib.sha256(archive.read_bytes()).digest()
        if os.name == "nt":
            message = run(root, "diagnose", *args, "--target", "js", "--zip", f"OUT/{name.upper()}",
                          "--out", out, code=2)
            assert "--zip" in message and name in message, message
        for dest in destinations:
            message = run(root, "diagnose", *args, "--target", "js", "--zip", f"out/{name}",
                          "--out", dest, "--work-dir", "must-not-run", code=2)
            assert "--zip" in message and name in message, message
            assert hashlib.sha256(archive.read_bytes()).digest() == before
            assert not (root / "must-not-run").exists()
    print("Single-value flags and archive collisions passed")


def package(tree, build):
    subprocess.run(["moon", "package", "--target-dir", build], cwd=tree, check=True)
    archive, = (build / "publish").glob("*.zip")
    return archive


def entries(path):
    with ZipFile(path) as z:
        return {info.filename: z.read(info) for info in z.infolist() if not info.is_dir()}


def packaging(root, tree, consumer, args):
    impl = tree / "impl"
    impl.mkdir()
    (impl / "moon.pkg").touch()
    (impl / "api.mbt").write_text("pub fn reading() -> Int { 42 }\n")
    (consumer / "moon.pkg").write_text('import { "demo/gauge/alias" }\npkgtype(kind: "executable")\n')
    main = consumer / "main.mbt"
    main.write_text(main.read_text().replace("@gauge", "@alias"))
    alias = tree / "alias"
    if link(alias, impl):
        direct = package(tree, root / "linked")
        assert "alias/api.mbt" not in entries(direct)
        refusal = run(root, "check-pack", *args, "--target", "js", "--out", "blocked", code=15)
        assert "alias" in refusal and "directory symlink" in refusal, refusal
        assert not (root / "blocked").exists()
        run(root, "diagnose", *args, "--target", "js", "--zip", direct, "--out", "direct")
        report = json.loads((root / "direct/report.json").read_bytes())
        assert report["targets"][0]["recovered_files"] == ["alias/api.mbt", "alias/moon.pkg"]
        alias.unlink()
        print("Direct ZIP missing linked package confirmed, gate blocked before packaging")

    alias.mkdir()
    (alias / "moon.pkg").touch()
    if not link(alias / "api.mbt", impl / "api.mbt"):
        shutil.copyfile(impl / "api.mbt", alias / "api.mbt")
    (impl / "_build").mkdir()
    (impl / "_build/nested.txt").write_bytes(b"nested")
    (tree / "node_modules").mkdir()
    (tree / "node_modules/data.txt").write_bytes(b"ship me")
    (tree / "Thumbs.db").write_bytes(b"also shipped")
    (tree / "node_modules/ignored.txt").write_bytes(b"ignored")
    (tree / ".moonignore").write_text("node_modules/ignored.txt\n")
    direct = package(tree, root / "ordinary")
    run(root, "diagnose", *args, "--target", "js,wasm-gc", "--zip", direct, "--out", "control", code=10)
    run(root, "check-pack", *args, "--target", "js", "--target", "wasm-gc", "--out", "gate")
    files = entries(direct)
    assert files == entries(root / "gate/packed.zip"), files.keys()
    assert {"alias/api.mbt", "node_modules/data.txt", "Thumbs.db", "impl/_build/nested.txt"} <= files.keys()
    for dest in ("control", "gate"):
        report = json.loads((root / dest / "report.json").read_bytes())
        assert [t["target"] for t in report["targets"]] == ["js", "wasm-gc"]
        assert all(t["status"] == "ORIGINAL_ALREADY_PASSES" for t in report["targets"])
        assert "node_modules/ignored.txt" not in report["missing_candidates"]
    print("Direct and gate ZIP paths, bytes and real consumers agree")
    if os.name != "nt":
        # A literal backslash is a POSIX filename character. Normalizing it
        # would create a different directory structure in the snapshot.
        (tree / r"new\api.mbt").write_bytes(b"")
        refusal = run(root, "check-pack", *args, "--target", "js", "--out", "renamed", code=15)
        assert "cannot preserve path" in refusal and not (root / "renamed").exists()


with TemporaryDirectory(prefix="mpt-") as tmp:
    root = Path(tmp)
    tree = shutil.copytree(DEMO / "library", root / "lib")
    consumer = shutil.copytree(DEMO / "consumer", root / "consumer")
    args = ["--tree", tree, "--consumer", consumer, "--upstream", "offline",
            "--consumer-cmd", "moon run . --target {target}", "--repeat", "1"]
    inputs(root, args)
    packaging(root, tree, consumer, args)

# Exercise the real host's process cancellation and filesystem behavior too.
subprocess.run([sys.executable, ROOT / "tests/ds_regression.py", CLI], check=True)
subprocess.run([sys.executable, ROOT / "tests/legacy_native.py", CLI], check=True)
