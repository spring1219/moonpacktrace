"""Exercise old native reports with real cold installs on both CI platforms."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZipFile

CLI = Path(sys.argv[1]).resolve()
WARNING = ("Warning: \x60MOON_NO_WORKSPACE\x60 is deprecated and ignored because \x60MOON_WORK\x60 "
           "is set. Use \x60MOON_WORK=off\x60 to disable workspace mode.\n")


def invoke(root, expected, *args):
    run = subprocess.run([CLI, *args, "--upstream", "offline", "--repeat", "1"],
                         cwd=root, capture_output=True, timeout=120)
    text = (run.stdout + run.stderr).decode(errors="replace")
    assert run.returncode == expected, text
    return text


def check(root, stub):
    lib, consumer = root / "lib", root / "consumer"
    lib.mkdir()
    consumer.mkdir()
    omitted = "data.c" if stub else "helper.mbt"
    for path, body in {
        lib / "moon.mod": 'name = "example/probe"\nversion = "0.1.0"',
        lib / "moon.pkg": 'options("native-stub": ["data.c"])' if stub else "options()",
        lib / "lib.mbt": "pub fn value() -> Int { " + ("42" if stub else "answer()") + " }",
        lib / omitted: "int sample(void) { return 42; }" if stub else "fn answer() -> Int { 42 }",
        consumer / "moon.mod": 'name = "example/app"\nimport { "example/probe@0.1.0" }',
        consumer / "moon.pkg": 'import { "example/probe" }\npkgtype(kind: "executable")',
        consumer / "main.mbt": "fn main { println(@probe.value()) }",
    }.items():
        path.write_bytes((body + "\n").encode())
    with ZipFile(root / "missing.zip", "w") as z:
        for path in sorted(lib.iterdir()):
            if path.name != omitted:
                z.writestr(path.name, path.read_bytes())

    invoke(root, 0, "diagnose", "--zip", "missing.zip", "--tree", "lib", "--consumer",
           "consumer", "--consumer-cmd", "moon run . --target {target}", "--target",
           "native", "--out", "new")
    # Build a log-free legacy fixture without touching the current report.
    report = json.loads((root / "new/report.json").read_bytes())
    for key in list(report):
        if key.startswith("consumer_tree") or key in ("replay_argv", "replay_context_sha256"):
            del report[key]
    report.update(schema_version="1.0" if stub else "1.1", tool_version="0.1.0" if stub else "0.4.0")
    target = report["targets"][0]
    target["trial_log"] = []
    message = target["original_error_signature"].split("\n", 1)[1]
    assert "truncated" not in message

    def replay(code, body, expected):
        digest = hashlib.sha256(body.encode()).hexdigest()
        target.update(original_exit_code=code,
                      original_error_signature=f"exit={code};sha256={digest}\n{body}")
        (root / "legacy.json").write_bytes(json.dumps(report).encode())
        output = invoke(root, expected, "replay", "--report", "legacy.json")
        assert ("REPLAY PASS" if expected == 0 else "did not reproduce") in output, output

    if stub:
        plain = message.replace("\\\\?\\<TMP>", "<TMP>")
        assert "@BuildCStub_" in plain and "data.c missing" in plain, plain
        replay(255, plain, 0)
        replay(-1, plain.replace("<TMP>", "\\\\?\\<TMP>"), 0)
        replay(1, plain, 2)
        replay(255, plain.replace("data.c", "other.c"), 2)
    else:
        assert message.startswith("Error: ["), message
        replay(1, WARNING + message, 0)
        replay(1, WARNING * 2 + message, 0)
        replay(1, WARNING * 2 + message + "\nextra error", 2)
    print("Legacy native replay passed:", omitted, flush=True)


for is_stub in (True, False):
    with TemporaryDirectory(prefix="mpt-old-") as tmp:
        check(Path(tmp), is_stub)


def check_main_import(root):
    """Create a real native warning and an old Windows-style signature."""
    lib, consumer = root / "lib", root / "consumer"
    lib.mkdir()
    consumer.mkdir()
    for path, body in {
        lib / "moon.mod": 'name = "example/entry"\nversion = "0.1.0"',
        lib / "moon.pkg": 'pkgtype(kind: "executable")',
        lib / "value.mbt": "pub fn value() -> Int { 42 }",
        lib / "main.mbt": "fn main { println(value()) }",
        consumer / "moon.mod": 'name = "example/caller"\nimport { "example/entry@0.1.0" }',
        consumer / "moon.pkg": 'import { "example/entry" }',
        consumer / "value_test.mbt": 'test "value" { assert_eq(@entry.value(), 42) }',
    }.items():
        path.write_bytes((body + "\n").encode())
    with ZipFile(root / "missing.zip", "w") as z:
        for path in sorted(lib.iterdir()):
            if path.name != "main.mbt":
                z.writestr(path.name, path.read_bytes())
    invoke(root, 0, "diagnose", "--zip", "missing.zip", "--tree", "lib", "--consumer",
           "consumer", "--consumer-cmd", "moon test --target {target}", "--target",
           "native", "--out", "new")
    report = json.loads((root / "new/report.json").read_bytes())
    target = report["targets"][0]
    message = target["original_error_signature"].split("\n", 1)[1]
    assert 'in package directory "<TMP>"' in message and "truncated" not in message, message
    assert "REPLAY PASS" in invoke(root, 0, "replay", "--report", "new/report.json")

    def replay(body, expected):
        digest = hashlib.sha256(body.encode()).hexdigest()
        sig = f"exit=1;sha256={digest}\n{body}"
        target["original_error_signature"] = sig
        for trial in target["trial_log"]:
            if trial["phase"] in ("original_baseline", "rollback"):
                trial["signature_preview"] = sig
        (root / "import.json").write_text(json.dumps(report), encoding="utf-8")
        output = invoke(root, expected, "replay", "--report", "import.json")
        assert ("REPLAY PASS" if expected == 0 else "did not reproduce") in output, output

    extended = message.replace('"<TMP>"', r'"\\?\<TMP>"')
    replay(extended, 0)
    replay(extended.replace('example/entry', 'example/other'), 2)
    replay(extended.replace('<TMP>"', '<TMP>/sub"'), 2)
    replay(extended + "\nextra diagnostic", 2)
    print("Native main package warning and negative controls passed", flush=True)


with TemporaryDirectory(prefix="mpt-import-") as tmp:
    check_main_import(Path(tmp))
