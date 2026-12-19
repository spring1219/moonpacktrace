"""Compare the shipping archive and gate ZIP using the CLI built from the former."""

import codecs
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
CLI, DIRECT = (Path(arg).resolve() for arg in sys.argv[1:])
TARGETS = ["wasm-gc", "native", "js"]


def entries(archive):
    with ZipFile(archive) as z:
        members = [item for item in z.infolist() if not item.is_dir()]
        result = {item.filename: z.read(item) for item in members}
        assert len(members) == len(result), "duplicate ZIP entries"
        return result


def check_layout(files):
    required = {"moon.mod", "LICENSE", "README.md", "examples/cross-target-demo/demo.mjs",
                "examples/cross-target-demo/omitted-ranges.zip",
                "examples/cross-target-demo/omitted-ranges.moonignore",
                "examples/cross-target-demo/library/range_wasm.mbt",
                "examples/cross-target-demo/library/range_native.mbt",
                "examples/github-action/release-pack-gate.yml"}
    assert required <= files.keys(), required - files.keys()
    unexpected = [path for path in files if path not in required and
                  not path.startswith(("src/", "examples/cross-target-demo/"))]
    assert not unexpected, unexpected
    for path, data in files.items():
        if not path.endswith(".md"):
            continue
        text = data.decode("utf-8-sig")
        if re.search(r"[一-鿿]", text):
            assert data.startswith(codecs.BOM_UTF8), path
        assert "�" not in text, path
        for link in re.findall(r"\]\(([^)]+)\)", text):
            if not link.startswith(("https://", "#")):
                dest = (Path(path).parent / link.split("#")[0]).as_posix()
                assert dest in files, (path, link)


def manual_demo(root, files):
    # Run the documented command using only distributed inputs, with no
    # fixture preparation by demo.mjs.
    prefix = "examples/cross-target-demo/"
    for path, data in files.items():
        if path.startswith(prefix) and ".." not in Path(path).parts:
            dest = root / path
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(data)
    demo = root / prefix
    out = root / "adaptive-demo"
    subprocess.run([CLI, "diagnose", "--zip", demo / "omitted-ranges.zip",
                    "--tree", demo / "library", "--consumer", demo / "consumer",
                    "--target", "wasm-gc,native", "--consumer-cmd", "moon run . --target {target}",
                    "--strategy", "adaptive", "--upstream", "offline", "--out", out],
                   check=True, cwd=root)
    targets = json.loads((out / "report.json").read_bytes())["targets"]
    assert [(t["target"], t["recovered_files"]) for t in targets] == [
        ("wasm-gc", ["range_wasm.mbt"]), ("native", ["range_native.mbt"])]
    assert all(t["rollback_verified"] for t in targets)


def main(root):
    direct = entries(DIRECT)
    check_layout(direct)
    manual_demo(root, direct)
    version = re.search(r'^version = "([^"]+)"', (ROOT / "moon.mod").read_text(), re.M)[1]
    cli_version = subprocess.check_output([CLI, "--version"], text=True).strip()
    assert cli_version == f"moonpacktrace {version}", (cli_version, version)
    consumer = root / "client"
    consumer.mkdir()
    (consumer / "moon.mod").write_text(
        'name = "demo/verify"\nversion = "0.1.0"\n'
        f'import {{ "spring1219/moonpacktrace@{version}" }}\n')
    (consumer / "moon.pkg").write_text('import { "spring1219/moonpacktrace/core" }\n')
    expected = hashlib.sha256(b"abc").hexdigest()
    (consumer / "check_test.mbt").write_text(
        f'test "packaged core" {{ assert_eq(@core.sha256_hex(b"abc"), "{expected}") }}\n')
    gate = root / "check-pack/packed.zip"
    for command, archive, code in [("check-pack", gate, 0), ("diagnose", DIRECT, 10)]:
        out = root / command
        args = [CLI, command, "--tree", ROOT, "--consumer", consumer, "--upstream", "offline",
                "--target", ",".join(TARGETS), "--out", out]
        if command == "diagnose":
            args.extend(["--zip", archive])
        run = subprocess.run(args, capture_output=True, text=True)
        assert run.returncode == code, (run.stdout, run.stderr)
        report = json.loads((out / "report.json").read_bytes())
        assert report["tool_version"] == report["module_version"] == version, report
        assert report["original_zip_sha256"] == hashlib.sha256(archive.read_bytes()).hexdigest()
        assert [t["target"] for t in report["targets"]] == TARGETS
        assert all(t["status"] == "ORIGINAL_ALREADY_PASSES" for t in report["targets"])
        print(command, report["original_zip_sha256"], "all consumers passed")
    packed = entries(gate)
    different = sorted(k for k in direct.keys() | packed.keys() if direct.get(k) != packed.get(k))
    assert not different, different
    print(f"{len(direct)} distribution paths and file contents agree")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="mpt-dist-") as directory:
        main(Path(directory))
