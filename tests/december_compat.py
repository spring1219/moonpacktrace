"""Compare the public CLI with Moon using only local JS and Wasm GC fixtures."""

import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(text.encode("utf-8"))


def run(cwd, *args, **env):
    return subprocess.run(args, cwd=cwd, capture_output=True, timeout=120,
                          env={**os.environ, "MOON_WORK": "off", **env},
                          encoding="utf-8", errors="replace")


def package(folder):
    result = run(folder, "moon", "package")
    if result.returncode:
        raise RuntimeError(result.stdout + result.stderr)
    archive, = (folder / "_build/publish").glob("*.zip")
    return archive


def seed(registry, name, version, archive):
    data = archive.read_bytes()
    record = dict(name=name, version=version, checksum=sha256(data).hexdigest(),
                  deps={}, yanked=False)
    write(registry / "index/user" / (name + ".index"), json.dumps(record) + "\n")
    dest = registry / "cache" / name / (version + ".zip")
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(data)


def entries(archive):
    with ZipFile(archive) as z:
        return {name: z.read(name) for name in z.namelist()}


class ConsumerCompatibility(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory(prefix="mpt-compat-")
        self.addCleanup(tmp.cleanup)
        self.fixture(Path(tmp.name).resolve())

    def fixture(self, root):
        self.root = root
        self.lib = self.root / "lib"
        self.client = self.root / "client"
        self.registry = self.root / "registry"
        self.registry.mkdir(parents=True)

    def invoke(self, action, archive, *options):
        out = self.root / action
        inputs = ["--zip", archive] if action == "diagnose" else []
        result = run(self.root, CLI, action, "--tree", self.lib, "--consumer", self.client,
                     "--upstream", "offline", "--upstream-cache", self.registry,
                     "--out", out, *inputs, *options)
        return result, out

    def healthy(self, module="audit/calc", version="0.1.0", client="audit/client",
                client_version=True, extra=False):
        write(self.lib / "moon.mod", f'name = "{module}"\nversion = "{version}"\n')
        write(self.lib / "moon.pkg", "")
        write(self.lib / "calc.mbt", "pub fn score(a : Int) -> Int { a + 12 }\n")
        archive = package(self.lib)
        deps, imports = [f"{module}@{version}"], [module]
        check = "@calc.score(5) == 17"
        if extra:
            # This dependency belongs solely to the unpublished client.
            fee = self.root / "fee"
            write(fee / "moon.mod", 'name = "audit/fee"\nversion = "0.1.0"\n')
            write(fee / "moon.pkg", "")
            write(fee / "fee.mbt", "pub fn amount() -> Int { 3 }\n")
            seed(self.registry, "audit/fee", "0.1.0", package(fee))
            deps.append("audit/fee@0.1.0")
            imports.append("audit/fee")
            check += " && @fee.amount() == 3"
        client_ver = 'version = "0.1.0"\n' if client_version else ""
        write(self.client / "moon.mod", f'name = "{client}"\n{client_ver}'
              'import { ' + ", ".join(map(json.dumps, deps)) + ' }\n')
        write(self.client / "moon.pkg",
              'import { ' + ", ".join(map(json.dumps, imports)) + ' } for "test"\n')
        write(self.client / "app_test.mbt", 'test "score" { assert_true(' + check + ') }\n')

        self.check_consumption(module, version, archive, ["js", "wasm-gc"])

    def check_consumption(self, module, version, archive, targets):
        # Direct Moon control uses the same archive in a separate local cache.
        # The CLI gets only the extra dependency and must serve its own target ZIP.
        home = self.root / "home"
        stock = self.root / "direct"
        shutil.copytree(self.client, stock)
        shutil.copytree(self.registry, home / "registry")
        seed(home / "registry", module, version, archive)
        base = "http://127.0.0.1:1"
        write(home / "config.json", json.dumps(dict(
            api=base, index=base + "/git/index", download=base)))
        for target in targets:
            direct = run(stock, "moon", "test", "--target", target, "--deny-warn",
                         MOON_HOME=str(home), MOON_REGISTRY_API="0")
            self.assertEqual(direct.returncode, 0, direct.stdout + direct.stderr)
            self.assertIn("Total tests: 1, passed: 1, failed: 0", direct.stdout + direct.stderr)

        for action, expected in [("diagnose", 10), ("check-pack", 0)]:
            with self.subTest(action=action):
                result, out = self.invoke(action, archive, "--target", ",".join(targets))
                self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
                report = json.loads((out / "report.json").read_bytes())
                if action == "check-pack":
                    self.assertEqual(report["pack_status"], "PACK_VERIFIED")
                    self.assertEqual(entries(out / "packed.zip"), entries(archive))
                self.assertEqual([t["target"] for t in report["targets"]], targets)
                for t in report["targets"]:
                    self.assertEqual(t["status"], "ORIGINAL_ALREADY_PASSES")
                    self.assertEqual(t["target_verification"], "verified")
                    self.assertTrue(t["trial_log"])
                    for row in t["trial_log"]:
                        self.assertTrue(row["passed"] and row["target_zip_fetches"] > 0)

    def test_manifest_layouts(self):
        root = self.root
        layouts = {
            "inline": 'name = "audit/calc"; version = "0.1.0"\n',
            "split": 'name =\n  "audit/calc"\nversion = "0.1.0"\n',
        }
        for label, text in layouts.items():
            for formatted in (False, True):
                with self.subTest(layout=label, formatted=formatted):
                    # Keep the cache, source and output of each control independent.
                    self.fixture(root / f"{label}-{formatted}")
                    manifest = self.lib / "moon.mod"
                    write(manifest, text)
                    write(self.lib / "moon.pkg", "")
                    write(self.lib / "calc.mbt", "pub fn score() -> Int { 17 }\n")
                    write(self.client / "moon.mod", 'name = "audit/client"\n'
                          'import { "audit/calc@0.1.0" }\n')
                    write(self.client / "moon.pkg", 'import { "audit/calc" } for "test"\n')
                    write(self.client / "app_test.mbt", 'test "score" { assert_eq(@calc.score(), 17) }\n')
                    if formatted:
                        fmt = run(self.lib, "moon", "fmt")
                        self.assertEqual(fmt.returncode, 0, fmt.stdout + fmt.stderr)
                        self.assertNotEqual(manifest.read_text(encoding="utf-8"), text)
                    expected = manifest.read_bytes()
                    check = run(self.lib, "moon", "check", "--target", "js", "--deny-warn")
                    self.assertEqual(check.returncode, 0, check.stdout + check.stderr)
                    archive = package(self.lib)
                    self.assertEqual(entries(archive)["moon.mod"], expected)
                    self.check_consumption("audit/calc", "0.1.0", archive, ["js"])

    def test_plain(self):
        self.healthy()

    def test_prerelease(self):
        self.healthy(version="0.1.0-rc.1")

    def test_build_metadata(self):
        self.healthy(version="0.1.0+build.1")

    def test_nested_module(self):
        self.healthy(module="audit/math/calc")

    def test_extra_dependency(self):
        self.healthy(extra=True)

    def test_consumer_without_version(self):
        self.healthy(extra=True, client_version=False)

    def test_consumer_with_local_name(self):
        self.healthy(extra=True, client="myapp")

    def failure(self, *, missing, unstable):
        write(self.lib / "moon.mod", 'name = "audit/gauge"\nversion = "0.1.0"\n')
        write(self.lib / "moon.pkg", "")
        write(self.lib / "reading.mbt", "pub fn reading() -> Int { helper() }\n")
        write(self.lib / "helper.mbt", "fn helper() -> Int { 42 }\n")
        if missing:
            write(self.lib / ".moonignore", "helper.mbt\n")
        archive = package(self.lib)
        self.assertEqual("helper.mbt" not in entries(archive), missing)
        write(self.client / "moon.mod", 'name = "audit/client"\nversion = "0.1.0"\n'
              'import { "audit/gauge@0.1.0" }\n')
        write(self.client / "moon.pkg", 'import { "audit/gauge" }\npkgtype(kind: "executable")\n')
        # Only the runtime failure changes. A missing helper always fails at compile time.
        marker = "process.pid" if unstable else "3"
        write(self.client / "main.mbt", 'extern "js" fn marker() -> Int =\n  #| () => ' +
              marker + '\n\nfn main {\n  println(@gauge.reading())\n'
              '  abort("failure-" + marker().to_string())\n}\n')
        for action in ("diagnose", "check-pack"):
            with self.subTest(action=action):
                result, out = self.invoke(action, archive, "--target", "js", "--repeat", "2",
                                          "--consumer-cmd", "moon run . --target {target}")
                self.assertTrue((out / "report.json").is_file(), result.stdout + result.stderr)
                report = json.loads((out / "report.json").read_bytes())
                target, = report["targets"]
                rows = target["trial_log"]
                phases = ["original_baseline"] * 2 + (["full_backfill"] * 2 if missing else [])
                self.assertEqual([row["phase"] for row in rows], phases)
                self.assertTrue(all(row["target_zip_fetches"] > 0 and not row["passed"]
                                    and not row["infra_error"] for row in rows))
                self.assertEqual(rows[-2]["zip_sha256"], rows[-1]["zip_sha256"])
                signatures = [row["signature_preview"].splitlines()[0] for row in rows]
                if missing:
                    self.assertEqual(signatures[0], signatures[1])
                self.assertEqual(signatures[-2] != signatures[-1], unstable)
                self.assertFalse(target["recovered_files"] or target["rollback_verified"])
                code, status = (13, "FLAKY_ORACLE") if unstable else (11, "FULL_BACKFILL_FAILED")
                self.assertEqual(result.returncode, code)
                self.assertEqual((target["exit_code"], target["status"]), (code, status))
                if action == "check-pack":
                    self.assertEqual(report["pack_exit_code"], code)

    def test_stable_backfill_failure(self):
        self.failure(missing=True, unstable=False)

    def test_unstable_baseline(self):
        self.failure(missing=False, unstable=True)

    def test_unstable_backfill(self):
        self.failure(missing=True, unstable=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    CLI = parser.parse_args().cli.resolve(strict=True)
    unittest.main(argv=[__file__], verbosity=2)
