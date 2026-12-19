"""Offline acceptance at the CLI boundary. Requires Moon, Node and a native compiler."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZipInfo


def fixture(root):
    # Names have no relationship to the missing symbols. The only hints point
    # at *decoys*. Neither the source nor the consumer is edited between runs.
    library = {
        "moon.mod": 'name = "audit/invoice"\nversion = "0.1.0"\n',
        "moon.pkg": "",
        "total.mbt": "pub fn due(q : Int) -> Int { price(q) + fee() }\n",
        ".moonignore": "# ignore documentation\nnote*.txt\n",
    }
    client = {
        "moon.mod": 'name = "audit/client"\nversion = "0.1.0"\n'
                    'import { "audit/invoice@0.1.0" }\n',
        "moon.pkg": 'import { "audit/invoice" }\noptions("is-main": true)\n',
        "main.mbt": 'fn main {\n  guard @invoice.due(6) == 43 else { abort("wrong amount") }\n'
                    '  println("OK")\n}\n',
    }
    fixed = {"f17.mbt": "fn price(q : Int) -> Int { q * 7 }\n",
             "r84.mbt": "fn fee() -> Int { 1 }\n"}
    noise = {f"note{i:02}.txt": f"Reference {i}\n" for i in range(20)}
    for folder, files in [("lib", {**library, **fixed, **noise}), ("client", client)]:
        (root / folder).mkdir()
        for name, body in files.items():
            (root / folder / name).write_bytes(body.encode())
    for archive in ["missing", "stale"]:
        with ZipFile(root / (archive + ".zip"), "x") as z:
            for name, body in library.items():
                z.writestr(ZipInfo(name), body)
            if archive == "stale":
                z.writestr(ZipInfo("f17.mbt"), "fn price(q : Int) -> Int { q * 6 }\n")
    return set(noise), set(fixed)


def snapshot(root):
    return {p.relative_to(root): sha256(p.read_bytes()).hexdigest()
            for source in ("lib", "client", "missing.zip", "stale.zip")
            for p in [root / source, *(root / source).rglob("*")] if p.is_file()}


def verify_trace(target, original):
    log = target["trial_log"]
    assert target["cold_installs"] == len(log)
    assert all(t["target_zip_fetches"] > 0 and not t["infra_error"] for t in log)
    assert target["rollback_verified"] and target["target_verification"] == "verified"
    assert [t["phase"] for t in log[:2]] == ["original_baseline"] * 2
    assert log[-1]["phase"] == "rollback"
    for trial in [*log[:2], log[-1]]:
        assert not trial["passed"] and trial["zip_sha256"] == original
        assert trial["signature_preview"].splitlines()[0] == target["original_error_signature"].splitlines()[0]
    for phase in ("full_backfill", "reverify"):
        trials = [t for t in log if t["phase"] == phase]
        assert len(trials) == 2 and all(t["passed"] for t in trials)
    assert all(t["zip_sha256"] == target["recovered_zip_sha256"] for t in trials)


def audit(cli, root):
    decoys, fixes = fixture(root)
    before = snapshot(root)
    recovered = set()
    rows = []

    def run(expected, *args):
        result = subprocess.run([cli, *args], cwd=root, capture_output=True, timeout=600,
                                encoding="utf-8", errors="replace",
                                env={**os.environ, "MOON_REGISTRY_API": "1"})
        assert result.returncode == expected, (args, result.returncode, result.stdout, result.stderr)
        return result.stdout

    def measure(label, archive, strategy, code, status, *, budget=40, replace=False):
        out = root / label
        targets = ["wasm-gc", "native"] if archive == "missing" and not code else ["js"]
        run(code, "diagnose", "--tree", "lib", "--consumer", "client",
            "--zip", archive + ".zip", "--target", ",".join(targets),
            "--consumer-cmd", "moon run . --target {target}", "--upstream", "offline",
            "--budget", str(budget), "--repeat", "2", "--strategy", strategy,
            "--out", out, *(["--mode", "missing-or-drifted"] if replace else []))
        path = out / "report.json"
        report = json.loads(path.read_bytes())
        assert (out / "report.md").stat().st_size
        original = before[Path(archive + ".zip")]
        assert report["original_zip_sha256"] == original
        assert report["search_strategy"] == strategy
        stale = {"f17.mbt"} if archive == "stale" else set()
        assert set(report["missing_candidates"]) == (decoys | fixes) - stale
        assert set(report["content_drifted_paths"]) == stale
        assert {c["path"] for c in report["packaging_clues"]
                if c["source_file"] == ".moonignore" and c["line"] == 2} == decoys
        assert [t["target"] for t in report["targets"]] == targets
        for t in report["targets"]:
            assert (t["status"], t["exit_code"]) == (status, code), t["detail"]
            assert t["trials_used"] <= budget
            if not code:
                assert set(t["recovered_files"]) == fixes - stale
                assert set(t["replaced_drifted_files"]) == stale
                verify_trace(t, original)
                recovered.add(t["recovered_zip_sha256"])
            else:
                assert not t["rollback_verified"] and not t["replaced_drifted_files"]
                assert not t["recovered_files"]
            row = [label, t["target"], status, t["trials_used"], t["cold_installs"]]
            print(*row, flush=True)
            rows.append(row)
        if not code:
            text = run(0, "replay", "--report", path, "--repeat", "2", "--upstream", "offline")
            assert "REPLAY PASS" in text and "consumer_binding: matched" in text
            assert all(f"{target}: PASS" in text for target in targets)
        assert snapshot(root) == before, label

    measure("default", "stale", "ddmin", 11, "FULL_BACKFILL_FAILED")
    measure("limited", "missing", "ddmin", 12, "BUDGET_EXHAUSTED", budget=1)
    measure("opt-in", "stale", "adaptive", 0, "RECOVERED", replace=True)
    for strategy in ["ddmin", "guided", "adaptive"]:
        measure(strategy, "missing", strategy, 0, "RECOVERED")
    # All repairs, including a replacement of stale content, yield identical bytes.
    assert len(recovered) == 1, recovered
    print("Identical repaired ZIP:", recovered.pop())
    print("Verified target rows:", len(rows))


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O so verification is enabled.")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix="mpt-dec-") as folder:
        audit(args.cli.resolve(strict=True), Path(folder))
