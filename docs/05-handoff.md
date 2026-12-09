# 交接簿 Handoff — moonpacktrace

> 每次收工在**顶部**追加一节。

## 2026-12-09 — `MPT-05` `v0.4.0` 补审候选

- **基线 / 分支** `86571db` / `lnx-gpt/mpt-05`。公开基线为 `v0.3.0`。
- **目标校验** 诊断、门禁与重放统一核对直接 Moon 命令的后端。门禁拒绝冲突、重复、缺失或无法确认的目标；诊断可记录不透明脚本的结果及未验证标签。
- **用例证据** 对隔离试验实际复制的消费树记录相对路径和逐文件 SHA-256。精确重放、显式换用例再验证和旧报告未绑定均有独立状态。
- **策略证据** 复测无提示、误导线索和低预算。默认仍为 `ddmin`，见[实测记录](december-validation.md)。
- **下一步** 按候选 SHA 完成 Windows/Linux 独审与终审，再按授权集成。

## 2026-12-08 — `MPT-04` `v0.4.0` 终验候选

- **基线 / 分支** `81c94cb` / `lnx-gpt/mpt-04`。第一轮已公开发布并通过双平台 CI。
- **交付** 统一临时路径分隔符，旧报告按完整摘要兼容复验。新增 `--strategy guided`、只读上游索引快照、包规则线索、工作区隔离提示和边界回归。
- **证据** Ubuntu Native、核心 Wasm GC、三目标 CLI 演示，Typst 与两套 22 候选等预算对照，Moonspec 真实归档和 `bobzhang/zip` 受控删件实测。见[验证记录](december-validation.md)。
- **下一步** 在 Windows 生成原包诊断报告，再到 Linux 重定位复跑，完成双平台独立签收。

## 2026-12-08 — `MPT-03` 发布前门禁与跨目标终验候选（LNX-GPT）

- **基线 / 分支** `aa229e10` / `lnx-gpt/mpt-03`。
- **交付** `check-pack` 在源树快照上调用 `moon package`。健康 ZIP 退出 `0`，混合目标中已定位所有失败目标的缺件时退出 `20`，同时保留原始包及可重放报告。加入 JS 消费实测、ZIP STORE 未修改成员复用、`replay` 路径覆盖与原创三目标演示。
- **复验命令** `moon check --target native --deny-warn`、`moon test src/core --target wasm-gc --deny-warn`、`moon test --target native --deny-warn`、`node examples/cross-target-demo/demo.mjs`。测试时应保留宿主 `MOON_REGISTRY_API=1`，验证隔离覆盖正常。
- **下一步** WIN-AGY 双平台独立审查。MPT-04 从通过审查的提交继续。

## 2026-12-07 — 二期 `MPT-02`（`v0.2.0`）代码拓展、大文件/环境修复与双稿申报书完成（WIN-AGY）
- **分支**：`agy/mpt-02`（基于 `origin/main` @ `0a058d6a`，仅本地提交待独审）
- **已完成**：
  - 修复 独立验收捕获的两项实战问题：① `MOON_REGISTRY_API=0` + `NO_PROXY=127.0.0.1,localhost` 隔离并补 `acceptance 10`；② `src/core/archive.mbt` 全量切为 `File::stored_of_bytes`（ZIP STORE）规避大文件 `corrupt deflate stream`，补 400KB 回归测试并在 `sandbox.mbt` 识别归档流损坏为基础设施错误。
  - 新增 A1 只读打包规则线索引擎（`src/core/clues.mbt`）与 A2 可选 `--mode missing-or-drifted` 漂移替换及 `replay` 强校验（`acceptance 11`/`12`）。
  - 落地双稿申报书：`HACKATHON_PROPOSAL.md`（6 栏目详版）与 `docs/moonpacktrace_项目申报书.md`（8 栏目飞书格式），完整区分公开版 `v0.1.0` 与二期 `v0.2.0`，客观记录 `typst@0.1.2` 与两套三方案对照实证。
  - 双平台（Linux WSL Native + Windows Native，均在宿主 `MOON_REGISTRY_API=1` 下）全量 **24/24**（12 核心 + 12 端到端）及 `src/core` `wasm-gc` **12/12** 全绿通过，`v0.2.0` Release CLI 构建验证通过。
- **下一步**：交付 `agy/mpt-02` 最新 SHA 给接替 Linux 端的 `WIN-GPT` 执行独立审查、Typst 复验与双稿核对，签收后再按人类授权合入 `main` 并推送 GitHub。

## 2026-12-06 — 一期 `MPT-01` 开发、修复与独立自审完成（WIN-AGY）
- **分支**：`agy/mpt-01`（仅本地提交，未推 GitHub）
- **已完成**：
  - 完成纯 MoonBit Native 核心架构：`src/core`（10 项单测）+ `src/runner`（9 项端到端真实 `moon` 消费验收测试）+ `src/cmd/moonpacktrace`（`diagnose` / `replay` / `diff` CLI）。
  - 全部修复 独立验收指出的 3 项反例（长输出后差异碰撞、模块名/版本/HTTP 路径穿越、ZIP 规范化重名静默覆盖），并补充回归测试与 `replay` 外部自定义命令信任门控（`--trust-report-cmd`）。
  - 双环境全量实测通过：Windows Native (`moon 0.1.20261119`) 19/19、Linux WSL Native (`moon 0.1.20261126`) 19/19、`src/core` `wasm-gc` 10/10，全量 `--deny-warn` 零警告，且编译产物 CLI 经 `diff` / `diagnose` / `replay` 真实冒烟验证。
- **自审提示**：`HEAD` 零私人路径与缓存；首笔提交 `5efc3f4` 中 `AGENTS.md:81` 曾含模板遗留路径（已于 `2d5501a` 移除），后续正式推送 GitHub 前可按需决定是否整理提交历史。
- **下一步**：待 `WIN-GPT` 恢复额度后执行盲测对照与第二阶段优化拓展（如只读打包规则提示、内容漂移替换诊断等），全部验收后再统一上传 GitHub。

## 2026-12-06 — 项目初始化与 P0–P2 文档落地（WIN-AGY）
- **分支 / 基线**：`agy/mpt-01` @ `5efc3f4`
- **已完成**：按 `relay-dev` 初始化项目、清理无关模板文件、完成 P0–P2 文档与 ADR、锁定 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4` 依赖、实测确认进程内回环 HTTP 注册表协议。
