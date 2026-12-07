# MoonPackTrace

MoonPackTrace 是一个面向 MoonBit 库维护者的 **MoonBit Native** 独立依赖消费漏件诊断与复验工具，专门解决「源码本地构建正常，但发布 ZIP 作为依赖被下游安装消费却失败」的问题。

> **安全提醒**：`diagnose` 与 `replay` 会在隔离的临时工作目录中执行传入的消费端命令（`--consumer-cmd`）。请**仅运行可信的消费端代码与命令**，切勿对来历不明的不可信项目直接执行自动诊断。

## 核心能力（一期 `MPT-01`）

- **纯 MoonBit Native 主导**：CLI、ZIP 解析/差集/确定性重打、安全路径过滤、ddmin 缩减搜索、进程内回环注册表、隔离消费编排、JSON/Markdown 报告与独立 `replay` 复验均由 MoonBit 实现。
- **真实依赖语义**：每轮使用独立 `MOON_HOME` 与干净消费副本，经进程内回环 HTTP 注册表真实安装目标包并校验实际 ZIP SHA-256（支持传递依赖缓存/上游转发），显式区分“基础设施/未实际消费目标包”与“用例失败”。
- **逐目标独立证据**：显式支持 `--target wasm-gc` 与 `--target native`（可重复指定），每个目标独立执行「原包稳定失败 → 全量仅缺件回填通过 → ddmin 缩减 → 独立复跑通过 → 撤回重现原错」。
- **诚实边界**：结论严格限定于固定下游用例与指定目标下经复验足够恢复的文件组，不宣称全局最小解或上游根因；一期仅回填缺失文件，同路径内容漂移仅在报告 `content_drifted_paths` 如实列示而不替换；预算耗尽、非确定性抖动、撤回未复现原错或越界路径均明确返回非零状态，绝不报成功。

## 快速开始

```bash
moon build --target native --release
```

### 1. 只读差集与安全预检（`diff`）

```bash
moonpacktrace diff --zip path/to/pkg.zip --tree path/to/source-tree --json
```

### 2. 独立依赖消费漏件诊断（`diagnose`）

```bash
moonpacktrace diagnose \
  --zip path/to/pkg.zip \
  --tree path/to/source-tree \
  --consumer path/to/consumer \
  --target wasm-gc \
  --target native \
  --consumer-cmd "moon run . --target {target}" \
  --budget 40 \
  --repeat 2 \
  --out path/to/report-dir
```

### 3. 独立复验已保存报告（`replay`）

```bash
moonpacktrace replay --report path/to/report-dir/report.json --repeat 2
```

## 退出码约定

| 退出码 | 状态 | 含义 |
| :--- | :--- | :--- |
| `0` | `RECOVERED` / `OK` | 全部指定目标均经复跑与撤回验证恢复（或 `replay` / `diff` 通过） |
| `10` | `ORIGINAL_ALREADY_PASSES` | 原发布包在指定用例下已通过，未复现故障 |
| `11` | `FULL_BACKFILL_FAILED` | 缺失文件全量回填后仍未恢复（不武断宣称非漏件根因） |
| `12` | `BUDGET_EXHAUSTED` | 搜索试验预算耗尽，未完成收敛 |
| `13` | `FLAKY_ORACLE` | 同一输入重复运行结果不一致 |
| `14` | `ROLLBACK_CHECK_FAILED` | 撤回至原包后未能重现去除临时路径后的同特征故障 |
| `15` | `UNSAFE_PATH_REJECTED` | 输入归档或树中检测到越界/逃逸不安全路径（严格模式） |
| `2` | `ERROR` | 参数错误、报告摘要不符、基础设施故障或目标包未被实际消费 |

## 许可证

本项目采用 [Apache-2.0](LICENSE) 开源许可证。
