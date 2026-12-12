#!/usr/bin/env python3
"""Compare search strategies against deterministic MoonBit fixtures."""

import argparse
import json
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
import time
from zipfile import ZipFile, ZipInfo


def build_fixture(root, *, misleading=False, declarations=False, sparse=False, dense=False):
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
    if declarations:
        original["reading.mbt"] = "pub fn reading() -> Int { first_value() + second_value() }\n"
    # The required files sort early. The misleading case gives unrelated files
    # real packaging clues, even though their contributions are zero.
    if misleading:
        original[".moonignore"] = "\n".join(f"piece_{n:02d}.mbt" for n in range(8, 22)) + "\n"
    with ZipFile(archive, "w") as output:
        for name, text in original.items():
            (tree / name).write_bytes(text.encode())
            output.writestr(ZipInfo(name), text)
    pieces = (7, 58) if sparse else (1, 3)
    if dense:
        pieces = tuple(range(16))
    count = 16 if dense else (64 if sparse else 22)
    for n in range(count):
        contribution = 1 if dense else {pieces[0]: 1, pieces[1]: 2}.get(n, 0)
        if declarations:
            name = {1: "first_value", 3: "second_value"}.get(n, f"decoy_{n}")
            source = f"fn {name}() -> Int {{ {contribution} }}\n"
        else:
            source = f"fn init {{ contribute({contribution}) }}\n"
        (tree / f"piece_{n:02d}.mbt").write_bytes(source.encode())
    (consumer / "moon.mod").write_bytes(b'name = "audit/strategy_client"\nimport { "audit/guidance@0.1.0" }\n')
    (consumer / "moon.pkg").write_bytes(b'import { "audit/guidance" }\npkgtype(kind: "executable")\n')
    expected = 16 if dense else 3
    program = 'fn main { if @guidance.reading() != %d { abort("unexpected aggregate") } }\n'
    (consumer / "main.mbt").write_bytes((program % expected).encode())
    return archive, tree, consumer, [f"piece_{n:02d}.mbt" for n in pieces]


def trial(cli, fixture, output, strategy, budget):
    archive, tree, consumer, expected = fixture
    rss_file = output.with_suffix(".rss")
    args = [
        str(cli),
        "diagnose", "--zip", str(archive), "--tree", str(tree), "--consumer", str(consumer),
        "--target", "wasm-gc", "--consumer-cmd", "moon run . --target {target}",
        "--upstream", "offline", "--strategy", strategy, "--repeat", "1",
        "--budget", str(budget), "--out", str(output),
    ]
    if Path("/usr/bin/time").is_file() and sys.platform.startswith("linux"):
        args = ["/usr/bin/time", "-q", "-f", "%M", "-o", str(rss_file), *args]
    start = time.perf_counter()
    result = subprocess.run(args, text=True, capture_output=True, timeout=180)
    elapsed = time.perf_counter() - start
    if result.returncode not in (0, 12):
        raise RuntimeError(result.stdout + result.stderr)
    report = json.loads((output / "report.json").read_text())
    target, = report["targets"]
    assert report["search_strategy"] == strategy
    assert target["trials_used"] <= budget
    assert target["cold_installs"] == len(target["trial_log"])
    assert target["cold_installs"] == target["trials_used"] + (4 if result.returncode == 0 else 2)
    assert all(t["target_zip_fetches"] > 0 for t in target["trial_log"])
    if result.returncode == 0:
        assert target["rollback_verified"]
        assert target["recovered_files"] == expected
    else:
        assert target["status"] == "BUDGET_EXHAUSTED" and not target["recovered_files"]
    if strategy == "adaptive":
        checks = target["removal_checks"]
        assert [c["path"] for c in checks] == target["recovered_files"]
        for check in checks:
            probe = target["trial_log"][check["trial_index"]]
            assert not probe["passed"] and not probe["infra_error"]
            assert probe["exit_code"] == check["exit_code"]
            assert probe["added_files"] == [p for p in expected if p != check["path"]]
    return {
        "status": target["status"], "search": target["trials_used"],
        "cold_installs": target["cold_installs"], "seconds": elapsed,
        "peak_rss_kib": int(rss_file.read_text()) if rss_file.exists() else None,
        "recovered_zip_sha256": target["recovered_zip_sha256"],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("executable", type=Path)
    parser.add_argument("--runs", type=int, default=3)
    cases = {
        "no-hints": ({}, 40),
        "misleading": ({"misleading": True}, 40),
        "low-budget": ({"misleading": True}, 23),
        "budget-exhaustion": ({"misleading": True}, 6),
        "declarations": ({"declarations": True}, 40),
        "sparse": ({"sparse": True}, 40),
        "dense": ({"dense": True}, 40),
    }
    parser.add_argument("--case", choices=cases, action="append")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be at least 1")
    results = []
    with tempfile.TemporaryDirectory(prefix="moonpacktrace benchmark ") as temp:
        root = Path(temp)
        for name in dict.fromkeys(args.case or cases):
            options, budget = cases[name]
            print(f"Running {name} ({args.runs} runs per strategy)", file=sys.stderr, flush=True)
            fixture = build_fixture(root / name, **options)
            measurements = {"ddmin": [], "guided": [], "adaptive": []}
            for run in range(args.runs):
                order = list(measurements)
                offset = run % len(order)
                strategies = order[offset:] + order[:offset]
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
                    "max_peak_rss_kib": max((row["peak_rss_kib"] for row in rows if row["peak_rss_kib"] is not None), default=None),
                    "recovered_zip_sha256": next((row["recovered_zip_sha256"] for row in rows if row["status"] == "RECOVERED"), None),
                })
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
