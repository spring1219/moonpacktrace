#!/usr/bin/env python3
"""Compare search strategies against three deterministic MoonBit fixtures."""

import argparse
import json
from pathlib import Path
import statistics
import subprocess
import tempfile
import time
from zipfile import ZipFile, ZipInfo


def build_fixture(root, *, misleading):
    tree = root / "library"
    consumer = root / "consumer"
    tree.mkdir(parents=True)
    consumer.mkdir()
    archive = root / "release.zip"
    original = {
        "moon.mod": 'name = "audit/guidance"\nversion = "0.1.0"\n',
        "moon.pkg": "",
        "reading.mbt": """let received : Ref[Int] = { val: 0 }
fn contribute(n : Int) -> Unit { received.val = received.val + n }
pub fn reading() -> Int { received.val }
""",
    }
    # The required files sort early. The misleading case gives unrelated files
    # real packaging clues, even though their contributions are zero.
    if misleading:
        original[".moonignore"] = "\n".join(f"piece_{n:02d}.mbt" for n in range(8, 22)) + "\n"
    with ZipFile(archive, "w") as output:
        for name, text in original.items():
            (tree / name).write_bytes(text.encode())
            output.writestr(ZipInfo(name), text)
    for n in range(22):
        contribution = {1: 1, 3: 2}.get(n, 0)
        (tree / f"piece_{n:02d}.mbt").write_bytes(f"fn init {{ contribute({contribution}) }}\n".encode())
    (consumer / "moon.mod").write_bytes(b'name = "audit/strategy_client"\nimport { "audit/guidance@0.1.0" }\n')
    (consumer / "moon.pkg").write_bytes(b'import { "audit/guidance" }\npkgtype(kind: "executable")\n')
    (consumer / "main.mbt").write_bytes(b'fn main { if @guidance.reading() != 3 { abort("unexpected aggregate") } }\n')
    return archive, tree, consumer


def trial(cli, fixture, output, strategy, budget):
    archive, tree, consumer = fixture
    rss_file = output.with_suffix(".rss")
    args = [
        "/usr/bin/time", "-q", "-f", "%M", "-o", str(rss_file), str(cli),
        "diagnose", "--zip", str(archive), "--tree", str(tree), "--consumer", str(consumer),
        "--target", "wasm-gc", "--consumer-cmd", "moon run . --target {target}",
        "--upstream", "offline", "--strategy", strategy, "--repeat", "1",
        "--budget", str(budget), "--out", str(output),
    ]
    start = time.perf_counter()
    result = subprocess.run(args, text=True, capture_output=True, timeout=180)
    elapsed = time.perf_counter() - start
    if result.returncode not in (0, 12):
        raise RuntimeError(result.stdout + result.stderr)
    report = json.loads((output / "report.json").read_text())
    target, = report["targets"]
    if result.returncode == 0:
        assert target["rollback_verified"]
        assert target["recovered_files"] == ["piece_01.mbt", "piece_03.mbt"]
    else:
        assert target["status"] == "BUDGET_EXHAUSTED" and not target["recovered_files"]
    return {
        "status": target["status"], "search": target["trials_used"],
        "cold_installs": target["cold_installs"], "seconds": elapsed,
        "peak_rss_kib": int(rss_file.read_text()),
        "recovered_zip_sha256": target["recovered_zip_sha256"],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be at least 1")
    results = []
    with tempfile.TemporaryDirectory(prefix="moonpacktrace benchmark ") as temp:
        root = Path(temp)
        no_hints = build_fixture(root / "no-hints", misleading=False)
        misleading = build_fixture(root / "misleading", misleading=True)
        for name, fixture, budget in [
            ("no-hints", no_hints, 40), ("misleading", misleading, 40),
            ("low-budget", misleading, 23), ("budget-exhaustion", misleading, 6),
        ]:
            measurements = {"ddmin": [], "guided": []}
            for run in range(args.runs):
                strategies = ["ddmin", "guided"] if run % 2 == 0 else ["guided", "ddmin"]
                for strategy in strategies:
                    path = root / f"{name}-{strategy}-{run}"
                    measurements[strategy].append(trial(args.executable.resolve(), fixture, path, strategy, budget))
            hashes = {row["recovered_zip_sha256"] for rows in measurements.values() for row in rows if row["status"] == "RECOVERED"}
            assert len(hashes) <= 1
            for strategy, rows in measurements.items():
                results.append({
                    "case": name, "strategy": strategy, "budget": budget, "runs": args.runs,
                    "successes": sum(row["status"] == "RECOVERED" for row in rows),
                    "median_search": statistics.median(row["search"] for row in rows),
                    "median_cold_installs": statistics.median(row["cold_installs"] for row in rows),
                    "median_seconds": round(statistics.median(row["seconds"] for row in rows), 3),
                    "max_peak_rss_kib": max(row["peak_rss_kib"] for row in rows),
                    "recovered_zip_sha256": next((row["recovered_zip_sha256"] for row in rows if row["status"] == "RECOVERED"), None),
                })
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
