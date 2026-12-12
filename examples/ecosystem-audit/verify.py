"""Verify pinned Mooncakes archives and controlled omissions using the release CLI."""
import argparse
from copy import copy
import hashlib
import json
import platform
import shutil
import subprocess
import sys
import urllib.request
import zipfile
from pathlib import Path

CASES = json.loads(Path(__file__).with_name("cases.json").read_text(encoding="utf-8"))
TARGETS = ["wasm-gc", "js", "native"]


def require(ok, message):
    if not ok:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def archive_for(case, args):
    rel = f"{case['module']}/{case['version']}.zip"
    archive = args.cache / rel
    if not archive.exists() and args.fetch:
        url = "https://download.mooncakes.io/user/" + rel
        with urllib.request.urlopen(url, timeout=90) as response:
            data = response.read()
        require(hashlib.sha256(data).hexdigest() == case["sha256"], f"checksum mismatch: {rel}")
        archive.parent.mkdir(exist_ok=True, parents=True)
        with archive.open("xb") as dest:
            dest.write(data)
    require(digest(archive) == case["sha256"], f"checksum mismatch: {rel}")
    return archive


def prepare(name, case, root, original):
    consumer = root / "consumer"
    consumer.mkdir()
    files = {
        "moon.mod": f'name = "audit/check_{name}"\nimport {{ "{case["module"]}@{case["version"]}" }}\n',
        "moon.pkg": f'import {{ "{case["package"]}" @lib }}\npkgtype(kind: "executable")\n',
        "main.mbt": "fn main {\n  " + case["body"] + "\n}\n",
    }
    for filename, text in files.items():
        (consumer / filename).write_bytes(text.encode())
    with zipfile.ZipFile(original) as source:
        source.extractall(root / "tree")


def omit_one(original, broken, omit):
    with zipfile.ZipFile(original) as source:
        require(source.namelist().count(omit) == 1, f"expected one member: {omit}")
        with zipfile.ZipFile(broken, "x") as dest:
            for item in source.infolist():
                if item.filename != omit:
                    # writestr changes ZipInfo offsets. Keep the original readable for comparison.
                    dest.writestr(copy(item), source.read(item))
        with zipfile.ZipFile(broken) as check:
            require(set(check.namelist()) == set(source.namelist()) - {omit}, "wrong ZIP members")
            require(all(check.read(p) == source.read(p) for p in check.namelist()), "member changed")


def run(cli, root, stage, args, expected):
    log = root / (stage + ".log")
    with log.open("wb") as stream:
        result = subprocess.run([cli, *args], cwd=root, stdout=stream,
                                stderr=subprocess.STDOUT, timeout=900)
    require(result.returncode == expected, f"{stage}: exit {result.returncode}, expected {expected} ({log})")
    return log.read_text(encoding="utf-8", errors="replace")


def diagnose(cli, root, stage, archive, case, repeat):
    broken = stage == "omitted"
    negative = "expected_error" in case
    status, code = (("FULL_BACKFILL_FAILED", 11) if negative else
                    ("RECOVERED", 0) if broken else ("ORIGINAL_ALREADY_PASSES", 10))
    run(cli, root, stage, [
        "diagnose", "--zip", archive, "--tree", "tree", "--consumer", "consumer",
        "--target", ",".join(TARGETS), "--strategy", "adaptive", "--repeat", str(repeat),
        "--consumer-cmd", "moon run . --target {target}", "--upstream", "offline", "--out", stage,
    ], code)
    report = json.loads((root / stage / "report.json").read_text(encoding="utf-8"))
    require(report["original_zip_sha256"] == digest(archive), "wrong input digest")
    require(report["module_name"] == case["module"] and report["module_version"] == case["version"],
            "unexpected module identity")
    require(report["repeat"] == repeat and report["search_strategy"] == "adaptive", "wrong settings")
    require([t["target"] for t in report["targets"]] == TARGETS, "target list mismatch")
    paths = [case["omit"]] if broken else []
    require(report["missing_candidates"] == paths and not report["content_drifted_paths"],
            "unexpected source difference")
    results = {}
    for target in report["targets"]:
        backend = target["target"]
        trials = target["trial_log"]
        require(target["status"] == status and target["target_verification"] == "verified",
                f"{backend}: {target['status']}, expected {status}")
        require(len(trials) == target["cold_installs"] and len(trials) >= repeat, "missing trial logs")
        require(all(t["target_zip_fetches"] > 0 and not t["infra_error"] for t in trials),
                "missing dependency fetch or infrastructure failure")
        require(target["recovered_files"] == paths and not target["replaced_drifted_files"],
                "incorrect recovery")
        if negative:
            require(all(case["expected_error"] in t["signature_preview"] for t in trials),
                    "unexpected baseline error")
        if broken:
            require(target["rollback_verified"] and len(target["removal_checks"]) == 1,
                    "missing rollback or removal evidence")
            check = target["removal_checks"][0]
            require(check["path"] == paths[0] and check["change"] == "add" and
                    trials[check["trial_index"]]["phase"] == "rollback" and
                    not trials[check["trial_index"]]["passed"], "invalid omission evidence")
        results[backend] = {k: target[k] for k in ("status", "cold_installs", "recovered_files",
                                                   "rollback_verified", "recovered_zip_sha256")}
    return {"sha256": report["original_zip_sha256"], "targets": results}


def check_case(name, args):
    case = CASES[name]
    root = args.out / name
    root.mkdir()
    archive = archive_for(case, args)
    prepare(name, case, root, archive)
    result = {"original": diagnose(args.cli, root, "original", archive, case, args.repeat)}
    if "omit" in case:
        broken = root / "omitted.zip"
        omit_one(archive, broken, case["omit"])
        result["omitted"] = diagnose(args.cli, root, "omitted", broken, case, args.repeat)
        moved = root / "relocated inputs"
        moved.mkdir()
        for path in ("consumer", "tree"):
            shutil.copytree(root / path, moved / path)
        shutil.copy2(broken, moved)
        shutil.copy2(root / "omitted/report.json", moved)
        output = run(args.cli, moved, "replay", [
            "replay", "--report", "report.json", "--tree", "tree", "--zip", "omitted.zip",
            "--consumer", "consumer", "--upstream", "offline",
        ], 0)
        require("REPLAY PASS" in output and "consumer_binding: matched" in output and
                all(f"{t}: PASS" in output for t in TARGETS), "incomplete replay")
        result["replay"] = TARGETS
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    parser.add_argument("--out", type=Path, required=True, help="new evidence directory")
    parser.add_argument("--cache", type=Path, required=True, help="directory containing owner/module/version.zip")
    parser.add_argument("--fetch", action="store_true", help="fetch missing pinned ZIPs before offline trials")
    parser.add_argument("--case", choices=sorted(CASES), action="append")
    parser.add_argument("--repeat", type=int, default=2)
    args = parser.parse_args()
    if args.repeat < 1:
        parser.error("--repeat must be positive")
    args.cli = args.cli.resolve(strict=True)
    args.cache = args.cache.resolve()
    args.out = args.out.resolve()
    args.out.mkdir(parents=True)
    summary = {"cli_sha256": digest(args.cli), "system": platform.system(),
               "repeat": args.repeat, "cases": {}, "errors": {}}
    for command in [[args.cli, "--version"], ["moon", "version"], ["node", "--version"]]:
        summary[Path(command[0]).stem] = subprocess.check_output(command, text=True).strip()
    for name in dict.fromkeys(args.case or CASES):
        print(f"Testing {name}", flush=True)
        try:
            summary["cases"][name] = check_case(name, args)
        except (OSError, ValueError, KeyError, IndexError, subprocess.SubprocessError, zipfile.BadZipFile) as exc:
            summary["errors"][name] = str(exc)
            print(f"{name}: {exc}", file=sys.stderr, flush=True)
        (args.out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
    print(f"{len(summary['cases'])} cases matched expectations, {len(summary['errors'])} failed")
    return int(bool(summary["errors"]))


if __name__ == "__main__":
    sys.exit(main())
