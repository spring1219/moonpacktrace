# MoonPackTrace

[![CI](https://github.com/spring1219/moonpacktrace/actions/workflows/ci.yml/badge.svg)](https://github.com/spring1219/moonpacktrace/actions/workflows/ci.yml)

MoonPackTrace（仓库：[spring1219/moonpacktrace](https://github.com/spring1219/moonpacktrace)）是一个面向 MoonBit 库维护者的 **MoonBit Native** 独立依赖消费漏件与漂移诊断、隔离复验工具，专门解决「源码本地构建正常，但发布 ZIP 作为依赖被下游安装消费却失败」的问题。

> **安全提醒（重要）**：`diagnose` 与 `replay` 会在隔离的临时工作目录中执行消费端命令（`--consumer-cmd` 或报告中记录的 `consumer_cmd`）。请**仅运行可信的消费端代码与可信的诊断报告**。对于包含非标准 `moon` 命令或 Shell 操作符的外部报告，`replay` 默认拒绝自动执行，除非调用方在确认可信后显式传入 `--trust-report-cmd`。

## 核心能力（`v0.2.0`）

- **纯 MoonBit Native 主导**：CLI、ZIP 解析/差集/ZIP STORE 确定性重打（基于 `bobzhang/zip`）、纯 MoonBit SHA-256、安全路径过滤、只读打包规则线索（`packaging_clues`）、ddmin 缩减搜索、进程内回环 HTTP 注册表（基于 `moonbitlang/async`）、隔离消费编排、JSON/Markdown 报告与独立 `replay` 复验全部由 MoonBit 实现（零 Python / Shell 主控胶水）。
- **真实依赖语义**：每轮试验创建独立绝对路径 `MOON_HOME`、独立 `TEMP`/`TMP`/`TMPDIR` 与干净消费副本，强锁 `MOON_REGISTRY_API=0` 与 `NO_PROXY=127.0.0.1,localhost`，经 `127.0.0.1:0` 回环注册表真实下载目标 ZIP 并由 `moon` 工具链校验 SHA-256；支持传递依赖（本地缓存优先、上游转发兜底）；显式计量目标包拉取次数，区分「基础设施/未实际消费目标包」与「用例失败」。
- **逐目标独立证据**：显式支持 `--target wasm-gc` 与 `--target native`（可重复或逗号分隔指定），每个目标独立执行「原包稳定失败 → 全量回填通过 → ddmin 缩减 → 独立复跑通过 → 撤回至原包重现去除临时路径后的同特征故障」。
- **只读打包规则线索（`packaging_clues`）**：对候选/恢复文件输出只读规则线索（命中 `.gitignore`/`.moonignore` 含 `!` 反转规则、`moon.pkg` `pre-build` 与 `native-stub` 声明、目标后缀提示），严格保持线索级别、不武断宣称上游根因。
- **双模式与诚实边界**：
  - 默认 `--mode missing-only` 仅回填缺失文件，同路径字节漂移仅记录于 `content_drifted_paths` 作为负对照绝不覆盖；可选 `--mode missing-or-drifted` 支持诊断并恢复 ZIP 内同路径字节过期的生成物（并在报告与 `replay` 中显式区分 `recovered_files` 与 `replaced_drifted_files`）；
  - 结论严格限定于固定下游用例与指定目标下经复验足够恢复的文件组，**不宣称全局最小解或上游代码根因**；
  - ZIP 重复/规范化碰撞路径、`..` 穿越、绝对路径或逃逸符号链接默认严格拒绝（`UNSAFE_PATH_REJECTED`，退出码 `15`）；
  - 预算耗尽、非确定性抖动或撤回未重现原错均明确返回非零失败状态，**严禁报 `RECOVERED`**。

## 构建与测试

```bash
# 纯逻辑包双后端单测（无需系统 C 编译器也可在 wasm-gc 上运行，12 项）
moon test src/core --target wasm-gc --deny-warn

# 全量 Native 检查、单测与端到端验收测试（12 核心 + 12 端到端 = 24 项）
moon check --target native --deny-warn
moon test --target native --deny-warn

# 构建 Native Release 可执行文件
moon build src/cmd/moonpacktrace --target native --release --deny-warn
```

产物位于 `_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe`（Windows 与 Linux 均可用该路径或通过 `moon run --target native src/cmd/moonpacktrace -- ...` 调用）。

## CLI 用法

### 1. 只读差集、规则线索与安全预检（`diff`）

```bash
moonpacktrace diff --zip path/to/pkg.zip --tree path/to/source-tree --json
```

### 2. 独立依赖消费漏件 / 漂移诊断（`diagnose`）

```bash
moonpacktrace diagnose \
  --zip path/to/pkg.zip \
  --tree path/to/source-tree \
  --consumer path/to/consumer \
  --target wasm-gc \
  --target native \
  --mode missing-only \
  --consumer-cmd "moon run . --target {target}" \
  --budget 40 \
  --repeat 2 \
  --out path/to/report-dir
```

主要可选参数：
- `--mode <missing-only|missing-or-drifted>`：诊断模式（默认 `missing-only`；传入 `missing-or-drifted` 显式允许替换 ZIP 内同路径字节漂移文件）。
- `--consumer-cmd <cmd>`：消费端验证命令模板，`{target}` 会替换为当前目标（默认 `"moon test --target {target}"`）。
- `--budget <N>`：单目标 ddmin 最大探测次数预算（默认 `40`）。
- `--repeat <K>`：基线与恢复集独立重复验证次数（默认 `2`）。
- `--upstream <url|offline>`：传递依赖上游注册表基地址（默认 `https://mooncakes.io`，传 `offline` 强制纯离线）。
- `--upstream-cache <dir>`：本地注册表缓存/索引根目录（默认自动探测 `$MOON_HOME/registry` 或 `~/.moon/registry`）。
- `--work-dir <dir>`：隔离试验工作根目录（默认系统临时目录，不可写时自动回退至 `<out>/.mpt_work`）。
- `--timeout-ms <ms>`：单次试验超时毫秒数（默认 `120000`）。

### 3. 独立复验已保存报告（`replay`）

```bash
moonpacktrace replay --report path/to/report-dir/report.json --repeat 2
```

- 强校验输入 ZIP 的 `original_zip_sha256` 及重建补包的 `recovered_zip_sha256`，拒绝空恢复集及模式不一致报告（退出码 `2`）。
- 报告中的相对路径按当前工作目录解析；若报告含自定义非标准 `moon` 命令，需在确认报告可信后显式附加 `--trust-report-cmd`。

## 退出码约定

| 退出码 | 状态 | 含义 |
| :--- | :--- | :--- |
| `0` | `RECOVERED` / `OK` | 全部指定目标均经复跑与撤回验证恢复（或 `replay` / `diff` 通过） |
| `10` | `ORIGINAL_ALREADY_PASSES` | 原发布包在指定用例下已通过，未复现故障 |
| `11` | `FULL_BACKFILL_FAILED` | 全量回填后仍未恢复（不武断宣称非漏件根因） |
| `12` | `BUDGET_EXHAUSTED` | 搜索试验预算耗尽，未完成收敛（不报成功） |
| `13` | `FLAKY_ORACLE` | 同一输入重复运行结果或签名不一致 |
| `14` | `ROLLBACK_CHECK_FAILED` | 撤回至原包后未能重现去除临时路径后的同特征故障 |
| `15` | `UNSAFE_PATH_REJECTED` | 输入归档或树中检测到穿越、碰撞或逃逸符号链接等不安全路径 |
| `2` | `ERROR` / `INFRA_ERROR` | 参数错误、报告摘要不符、未信任自定义命令、基础设施故障或目标包未被实际消费 |

## 文档与申报材料

- [黑客松十二月赛项目申报书（详版）](HACKATHON_PROPOSAL.md)
- [飞书申报表对应版（8 栏目）](docs/moonpacktrace_项目申报书.md)
- [完整验收清单](checklists/acceptance.md) · [项目踩坑笔记](playbooks/troubleshooting.md)

## 许可证

本项目采用 [Apache-2.0](LICENSE) 开源许可证。
