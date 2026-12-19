"""Reproduce the proposal using pinned public packages. Runs third-party code."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from urllib.request import urlopen
from zipfile import ZipFile

from december_acceptance import verify_trace


# Version, ZIP digest, dependency edges from the corresponding Mooncakes index.
DEPS = {
    "moonbitlang/x": ("0.5.5", "eb7ddddea2c871ac823d210c4a9fdf5efc75d2c1fe9965292760669f15041dc4", {}),
    "moonbitlang/async": ("0.22.4", "2ffdb85cb229cfe9219161a7f2b959215a79a0d75b7e642cb346713f168a1457", {}),
    "moonbit-community/flate": ("0.8.5", "3986817ddc23dcbdeda92b85d5760fd4ef6a131591714cd7591ca1ccf2427332", {}),
    "moonbitlang/pdflite": ("0.3.6", "4ed63a87f74225a630a62d1e46dd2f30e44759eee0a0d935b0a47ecfe15e9899",
                           {"moonbitlang/x": "0.5.5", "moonbitlang/async": "0.22.4",
                            "moonbit-community/flate": "0.8.5"}),
}
ORIGINAL = "b80667e1dfd9539690b165da66c07d73e30866a7fb91cf6eeb774f110f6ed892"
REFERENCE = "95404b684e3c39a2066926e289dff69b0f97b0d78d532e29800a40f956731130"
EXPECTED = {
    "wasm-gc": ("typst_assets/fonts/fonts_wasm_gen.mbt",
                "195bdbace040d03cdef40f600ad49fc1b1a503395dbf85d13ca1bd9a2c72be12"),
    "native": ("typst_assets/fonts/fonts_gen.c",
               "e3a0d4c414d230f91fa2c7bcf39806b1aa0042e062f2b43d89a11fe0b85762b0"),
}


def prepare(root, cache, fetch):
    def package(name, version, digest):
        key = f"{name}/{version}.zip"
        path = cache / key
        if not path.exists() and fetch:
            with urlopen("https://download.mooncakes.io/user/" + key, timeout=90) as response:
                data = response.read()
            if sha256(data).hexdigest() != digest:
                raise ValueError("Unexpected download digest for " + key)
            path.parent.mkdir(parents=True, exist_ok=True)
            with path.open("xb") as stream:
                stream.write(data)
        if not path.is_file():
            raise FileNotFoundError(f"Missing {path}. Supply a populated cache or use --fetch.")
        if sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError("Unexpected cache digest for " + key)
        return path

    # Construct a local, version-limited test index. Keep the historical deprecation.
    for name, (version, checksum, deps) in DEPS.items():
        source = package(name, version, checksum)
        dest = root / "registry/cache" / name / source.name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(source.read_bytes())
        index = root / "registry/index/user" / (name + ".index")
        index.parent.mkdir(parents=True, exist_ok=True)
        record = dict(name=name, version=version, checksum=checksum, deps=deps, yanked=False)
        if name == "moonbit-community/flate":
            record.update(yanked=True, yanked_reason="Use the compression APIs in moonbitlang/core instead.")
        index.write_bytes((json.dumps(record) + "\n").encode())
    original = package("moonbitlang/typst", "0.1.2", ORIGINAL)
    reference = package("moonbitlang/typst", "0.1.3", REFERENCE)
    (root / "original.zip").write_bytes(original.read_bytes())
    tree = root / "tree"
    with ZipFile(original) as old, ZipFile(reference) as new:
        old.extractall(tree)
        # Reconstruct the original tree plus only the two generated files.
        for path, _ in EXPECTED.values():
            assert path not in old.namelist()
            (tree / path).write_bytes(new.read(path))
    client = root / "client"
    client.mkdir()
    (client / "moon.mod").write_bytes(
        b'name = "local/glyphcheck"\nversion = "0.1.0"\nimport { "moonbitlang/typst@0.1.2" }\n')
    (client / "moon.pkg").write_bytes(
        b'import { "moonbitlang/typst/typst_assets/fonts" }\npkgtype(kind: "executable")\n')
    (client / "main.mbt").write_bytes(
        b'fn main {\n let f = @fonts.fonts()\n'
        b' guard f.length() == 17 && f[0].length() == 337132 else { abort("unexpected fonts") }\n'
        b' println("17 / 337132")\n}\n')


def check(cli, root):
    def run(*args):
        result = subprocess.run([cli, *args, "--upstream", "offline", "--upstream-cache", "registry",
                                 "--repeat", "2"], cwd=root, capture_output=True, timeout=1200,
                                encoding="utf-8", errors="replace")
        text = result.stdout + result.stderr
        (root / (args[0] + ".log")).write_bytes(text.encode())
        print(text, flush=True)
        result.check_returncode()
        return text

    run("diagnose", "--zip", "original.zip", "--tree", "tree", "--consumer", "client",
        "--consumer-cmd", "moon run . --target {target}", "--target", "wasm-gc,native",
        "--budget", "40", "--strategy", "ddmin", "--out", "result")
    report = json.loads((root / "result/report.json").read_bytes())
    assert report["original_zip_sha256"] == ORIGINAL
    assert report["content_drifted_paths"] == []
    assert set(report["missing_candidates"]) == {p for p, _ in EXPECTED.values()}
    assert [t["target"] for t in report["targets"]] == list(EXPECTED)
    for target in report["targets"]:
        path, digest = EXPECTED[target["target"]]
        assert target["status"] == "RECOVERED" and target["recovered_files"] == [path]
        assert not target["replaced_drifted_files"] and target["recovered_zip_sha256"] == digest
        assert any(c["path"] == path and c["clue_kind"] == "pre_build_output"
                   and c["line"] == 29 for c in report["packaging_clues"])
        verify_trace(target, ORIGINAL)
    replay = run("replay", "--report", "result/report.json")
    assert "REPLAY PASS" in replay and "consumer_binding: matched" in replay
    assert all(f"{name}: PASS" in replay for name in EXPECTED)


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O so verification is enabled.")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    parser.add_argument("--out", type=Path, required=True, help="new directory for inputs and evidence")
    parser.add_argument("--cache", type=Path, required=True, help="owner/module/version.zip cache")
    parser.add_argument("--fetch", action="store_true", help="download missing public ZIPs")
    args = parser.parse_args()
    exe = args.cli.resolve(strict=True)
    args.out.mkdir(parents=True)
    prepare(args.out, args.cache, args.fetch)
    check(exe, args.out)
