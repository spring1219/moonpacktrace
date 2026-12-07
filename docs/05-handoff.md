# 交接簿 Handoff — moonpacktrace

> 每次收工在**顶部**追加一节。

## 2026-12-06 — 一期 `MPT-01` 开发、修复与独立自审完成（WIN-AGY）
- **分支**：`agy/mpt-01`（仅本地提交，未推 GitHub）
- **已完成**：
  - 完成纯 MoonBit Native 核心架构：`src/core`（10 项单测）+ `src/runner`（9 项端到端真实 `moon` 消费验收测试）+ `src/cmd/moonpacktrace`（`diagnose` / `replay` / `diff` CLI）。
  - 全部修复 `WIN-GPT`（`#WIN-GPT-59/60/61`）指出的 3 项反例（长输出后差异碰撞、模块名/版本/HTTP 路径穿越、ZIP 规范化重名静默覆盖），并补充回归测试与 `replay` 外部自定义命令信任门控（`--trust-report-cmd`）。
  - 双环境全量实测通过：Windows Native (`moon 0.1.20261119`) 19/19、Linux WSL Native (`moon 0.1.20261126`) 19/19、`src/core` `wasm-gc` 10/10，全量 `--deny-warn` 零警告，且编译产物 CLI 经 `diff` / `diagnose` / `replay` 真实冒烟验证。
- **自审提示**：`HEAD` 零私人路径与缓存；首笔提交 `5efc3f4` 中 `AGENTS.md:81` 曾含模板遗留路径（已于 `2d5501a` 移除），后续正式推送 GitHub 前可按需决定是否整理提交历史。
- **下一步**：待 `WIN-GPT` 恢复额度后执行盲测对照与第二阶段优化拓展（如只读打包规则提示、内容漂移替换诊断等），全部验收后再统一上传 GitHub。

## 2026-12-06 — 项目初始化与 P0–P2 文档落地（WIN-AGY）
- **分支 / 基线**：`agy/mpt-01` @ `5efc3f4`
- **已完成**：按 `relay-dev` 初始化项目、清理无关模板文件、完成 P0–P2 文档与 ADR、锁定 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4` 依赖、实测确认进程内回环 HTTP 注册表协议。
