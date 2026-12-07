# 项目状态 STATE — moonpacktrace

- 项目：moonpacktrace（`MPT-01` 一期）
- 阶段：P3 脚手架与核心开发启动
- 分支：`agy/mpt-01`
- 最后更新：2026-12-06 by WIN-AGY

## 当前

- 进行中：[T-001] 完成 P0–P2 文档与骨架初始化，进入 [T-002] `src/core` 核心模块实现
- 下一步：实现 `src/core`（SHA-256、安全过滤、ZIP 差集/重打包、ddmin、诊断归一化、报告）并跑通单测
- 阻塞：无（WSL2 本地缺系统 `gcc`，Native 编译与集成测试通过同机 Windows `moon.exe` 及后续独立工具链验证；`src/core` 兼顾 `wasm-gc` 与 `native`）

## 上下文提示（给下一棒 Agent）

- `WIN-AGY` 独占 `moonpacktrace/`（分支 `agy/mpt-01`），本轮仅本地提交严禁推 GitHub；`WIN-GPT` 在独立 `moonpacktrace-review/` 验收。
