# 历史实验材料

[回到本版复现指南](../reproduce.md) · [本版验收清单](../../checklists/acceptance.md) · [原始实验环境与统计](../december-acceptance.md)

2026-12-24 补录。这两批实验用于追溯早期结论，均不计入 v0.6.5 的 86 项 Native 测试。公布范围仅限项目自建样本、测试期望和筛选后的结果字段。发布模块与冻结标签未追加文件。

## CP07 · 从样本复跑三种策略

[输入包](cp07-inputs.zip) 内有 180 组独立的合成库、缺件 ZIP 与消费端，另有事先封存的可行解 `batch/sealed_truth.json` 和参考表 `D-y-540.csv`。包内每个 `input.zip` 均与对应库的同名文件逐字节核对过。解压后不要让编辑器转换换行符。

- 输入包 SHA-256 为 `c5ff67af072cc1c9dba19d9f99e207734bb310d1a1509e2e88fd35b863540665`。
- [修复版 540 行结果](cp07-results.csv) 来自 Windows 上的 `da3e5ff`。按 `group + strategy` 与参考表的 `key`（例如 `y000@D@ddmin`）对应。参考表与复测表的报告来自不同运行，各自的 `report_sha256` 只标识当时原件。
- 历史结果中，恢复 283 次、全补失败 180 次、预算耗尽 77 次，共 5,165 次冷安装。540 表示与预期相符的行数。一个输入试三种策略，不能将 283 当作独立样本数。

### v0.6.5 独立复验（2026-12-24）

Windows 从标签 `9ec3a4e8` 重建 CLI，使用 Moon 0.1.20261207、moonc 1.0.0-rc2+ca74ebe6d。先抽查六类共 18 行，再按组分成五批并行复跑全部 540 行。每一行都核对了退出码、状态、搜索次数、冷安装次数、恢复集和补包摘要。成功行另核对撤回与封存的可行解。结果与参考表 **540/540 一致**，其中 283 行恢复、180 行全补失败、77 行预算耗尽。抽查行不重复计数。下方 `all` 模式顺序执行同一批用例。

### 验证输入与运行

使用 Python 3.10+，将下段保存到仓库外的 `matrix.py`。从含本目录的主干仓库根执行。脚本使用 Python 标准库，先核验整个输入包及所有行，只有指定运行范围才会执行可信样本里的消费命令。Windows 可将 `python3` 替换为 `python`。请勿启用 `-O`。

```sh
python3 ../matrix.py
python3 ../matrix.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe sample
```

第二条使用按[指南](../reproduce.md)构建的 CLI。可改为它的绝对路径。`sample` 每类取首组、每组三种策略，共 18 行。可换为单组如 `y000`，或 `all` 顺序跑 540 行，耗时较长。脚本为每次诊断创建独立输出，退出时清理临时文件。它比较退出码、状态、搜索次数、冷安装次数、恢复集与补包摘要，差异会中止并显示行号标识。原实验使用 Wasm GC、`--repeat 1` 和每行自己的预算。不同版本的搜索行为可能变化，跨版本对照请记录实际 CLI、编译器与平台。

```python
import csv, hashlib, json, subprocess, sys, tempfile, zipfile
from collections import Counter
from pathlib import Path

if not __debug__ or len(sys.argv) not in (1, 3):
    raise SystemExit("python matrix.py [CLI sample|y000|all] (without -O)")
src = Path("docs/evidence")
digest = lambda data: hashlib.sha256(data).hexdigest()
archive = src / "cp07-inputs.zip"
assert digest(archive.read_bytes()) == "c5ff67af072cc1c9dba19d9f99e207734bb310d1a1509e2e88fd35b863540665"
def read_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    with zipfile.ZipFile(archive) as z:
        z.extractall(root)
    groups = json.loads((root / "batch/sealed_truth.json").read_bytes())["groups"]
    rows = read_csv(root / "D-y-540.csv")
    saved = read_csv(src / "cp07-results.csv")
    hist = {(r["group"], r["strategy"]): r for r in saved}
    expected = {(i, s) for i in groups for s in ("ddmin", "guided", "adaptive")}
    assert len(rows) == len(saved) == len(hist) == 540 and set(hist) == expected
    first, inputs, cases = {}, {}, {}
    states = {"0": "RECOVERED", "11": "FULL_BACKFILL_FAILED", "12": "BUDGET_EXHAUSTED"}
    for i, g in sorted(groups.items()):
        first.setdefault(g["category"], i)
        folder = root / "batch/fixtures" / i
        names = sorted(p.relative_to(folder).as_posix() for p in folder.rglob("*") if p.is_file())
        listing = "".join(n + "\0" + digest((folder / n).read_bytes()) + "\n" for n in names)
        inputs[i] = digest(listing.encode())
    assert len(first) == 6
    for r in rows:
        i, _, s = r["key"].split("@")
        h = hist[i, s]
        assert inputs[i] == r["input_sha256"] and int(r["budget"]) == groups[i]["budget"]
        assert all(h[k] == r[k] for k in ("exit_code", "trials", "cold_installs"))
        assert h["status"] == states[r["exit_code"]]
        cases[i, s] = r
    assert set(cases) == expected
    print("Verified", len(cases), Counter(r["exit_code"] for r in rows))
    if len(sys.argv) == 1:
        sys.exit(0)
    cli, mode = Path(sys.argv[1]).resolve(strict=True), sys.argv[2]
    chosen = set(groups) if mode == "all" else set(first.values()) if mode == "sample" else {mode}
    assert chosen <= set(groups), mode
    for (i, s), r in cases.items():
        if i not in chosen:
            continue
        base, out = root / "batch/fixtures" / i, root / (i + "-" + s)
        p = subprocess.run([cli, "diagnose", "--zip", base / "input.zip", "--tree", base / "library",
                            "--consumer", base / "consumer", "--target", "wasm-gc",
                            "--consumer-cmd", "moon run . --target {target}", "--strategy", s,
                            "--repeat", "1", "--budget", r["budget"], "--out", out,
                            "--upstream", "offline"], stdout=subprocess.DEVNULL)
        t, = json.loads((out / "report.json").read_bytes())["targets"]
        actual = (p.returncode, t["status"], t["trials_used"], t["cold_installs"],
                  ";".join(sorted(t["recovered_files"])), t["recovered_zip_sha256"])
        want = (int(r["exit_code"]), states[r["exit_code"]], int(r["trials"]),
                int(r["cold_installs"]), r["recovered"], r["zip_sha256"])
        assert actual == want and t["exit_code"] == p.returncode, (r["key"], actual, want)
        if p.returncode == 0:
            assert t["rollback_verified"] and sorted(t["recovered_files"]) in [
                sorted(x) for x in groups[i]["minimalSubsets"]], r["key"]
        print(r["key"], t["status"], flush=True)
```

## CP08 · 核对历史报告清单

[来源清单](cp08-sources.csv) 列出 16 个被测模块、30 个依赖条目与 4 个额外缓存条目的版本及原始包摘要。[报告清单](cp08-reports.csv) 保留 81 个编号、目标、退出码、重放状态与摘要。`original_zip_sha256` 对应送检 ZIP，故障样本经过删件，摘要可与上游源码包不同。`report_sha256` 标识历史报告原件，无法从 CSV 反推出报告内容。

在仓库根运行下段 Python。预期 16 行原包通过（`NA`），其余 65 行恢复并重放通过（Wasm GC 41、Native 18、JS 6）。当时 Linux 复核使用 Moon 0.1.20261126。下面只校验清单内部的一致性。

```python
import csv
from collections import Counter
with open("docs/evidence/cp08-reports.csv", encoding="ascii", newline="") as f:
    rows = list(csv.DictReader(f))
assert len(rows) == len({r["report_sha256"] for r in rows}) == 81
assert len({r["module"] for r in rows}) == 16
assert Counter(r["replay"] for r in rows) == {"NA": 16, "PASS": 65}
assert Counter(r["target"] for r in rows if r["replay"] == "PASS") == {"wasm-gc": 41, "native": 18, "js": 6}
print("81 reports, 65 replay receipts")
```

原报告含本机路径与执行参数，历史消费树和删件包涉及第三方内容。未确认整套材料的再分发授权，故不附原始报告、源码包、缓存或日志。仅凭这两张表无法逐份重放。要验证当前跨机能力，请查看 [CI 在同一提交下生成并重放 Windows 报告的步骤](../../.github/workflows/ci.yml)。
