# 交接簿 Handoff — moonpacktrace

> 每次收工在**顶部**追加一节。

## 2026-12-06 — 项目初始化与 P0–P2 文档落地（WIN-AGY）
- **分支 / 基线**：`agy/mpt-01`
- **已完成**：按 `relay-dev` 初始化项目、清理无关模板文件、完成 P0–P2 文档与 ADR、锁定 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4` 依赖、实测确认进程内回环 HTTP 注册表协议（`/user/<owner>/<mod>/<ver>.zip` + `.index` SHA-256 强校验）。
- **下一步**：实现 `src/core` 纯逻辑核心包与单元测试，随后实现 `src/runner` 与 CLI。
