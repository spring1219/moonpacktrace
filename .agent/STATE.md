# 项目状态 STATE — MoonPackTrace

- 2026-12-19。已公开发布版本为 **0.6.2**（GitHub 标签 `v0.6.2` 与 Mooncakes `0.6.2` 均已公开，提交 `03482cf`，48 文件逐字节一致）。公开主干 `main` 位于 `a773cd99`。上版 `v0.6.1` 对应 `ae6f95c`。
- 历史交接见 [docs/05-handoff.md](../docs/05-handoff.md)，任务见 [docs/04-tasks.md](../docs/04-tasks.md)。

## 当前

- T-054 已完成 `v0.6.2`（`03482cf`）在 GitHub 与 Mooncakes 的公开发布；公开主干 `a773cd99` 补充了 EOCD 注释长度校验、语义版本重放上下文比对与示例模板固定至 `03482cf`。
- T-055 已完成十二月验收前全量复核与本地集成冻结（集成提交 `0fb916ce`，含核心修复 `da3e5ff`、文档对齐 `34488d23` 及三份验收脚本 `tests/december_{acceptance,typst,paths}.py`，暂未推送或发布）：
  - Mooncakes `0.6.2` 匿名下载/三后端消费/`moon install` 通过，与 GitHub `v0.6.2` 48 文件逐字节一致；
  - `0fb916ce` 双平台通过严检、Wasm GC/JS 核心各 44/44、Native 78/78、34 项离线 CLI、三目标演示、分发 48 文件、注册表 5 项、70 项路径对抗、Typst 复现与 `december_acceptance.py` 9/9；Linux 实跑模板审计 3/3、CP08 离线重放 65/65 及 11 组 22 目标 261 次冷装对照通过；Windows 实跑两套原始 22 候选盲排及 540/540 独立矩阵（283 恢复、180 全补失败、77 预算不足，5,165 次冷装）全匹配。

## 下一步

- 源码与 48 文件分发包已冻结于 `0fb916ce`，最终验收报告 [`docs/december-acceptance.md`](../docs/december-acceptance.md)（`923f935`）已完成落盘，待获明确发布授权后再决定推送与发版。

## 边界

- 编译器诊断正文改变时仍拒绝重放。F 使用 Moon 0.1.20261207 对 CP08 的旧报告通过 62/65；同版工具链（Moon 0.1.20261126）在修复版 `da3e5ff` 上已通过 65/65 离线重放。
- 已发布 `0.6.2` 包内自带的 Action 模板仍固定 `bd92716e`，公开主干 `a773cd99` 与集成版 `0fb916ce` 模板均已固定 `03482cf`。
- 独立隔离 Windows 环境针对公开主干 `a773cd99` 的附加基线对照已通过 Release 构建与三目标演示（因无 Python 退出 9009 跳过 `ds_regression.py`），其 65/540 附加对照尚未交卷，不计入 `0fb916ce` 候选验证数。
