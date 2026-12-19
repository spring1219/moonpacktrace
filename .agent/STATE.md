# 项目状态 STATE — MoonPackTrace

- 2026-12-19。前序公开版本为 **0.6.2**（GitHub 标签 `v0.6.2` 与 Mooncakes `0.6.2`，提交 `03482cf`，48 文件逐字节一致），公开主干 `main` 位于 `a773cd99`，本地终审基线 `1b978c3f`。现执行 T-056 `v0.6.3` 全量整改与两阶段发布准备。
- 历史交接见 [docs/05-handoff.md](../docs/05-handoff.md)，任务见 [docs/04-tasks.md](../docs/04-tasks.md)。

## 当前

- T-054 已完成 `v0.6.2`（`03482cf`）在 GitHub 与 Mooncakes 的公开发布；公开主干 `a773cd99` 补充了 EOCD 注释长度校验、语义版本重放上下文比对与示例模板固定至 `03482cf`。
- T-055 已完成十二月验收前全量复核与本地集成冻结（`0fb916ce` / 报告修订 `1b978c3f`），三端联合审查确认无本地 P0 阻断。
- T-056 阶段 1（PR #6）已合入 `main` @ `62aa2eddc2627d1138264cec3ca3c9116c2d0c61`（CI `50481814888` 四项全绿，含双端 `december_paths.py` 77/77、`december_acceptance.py` 9/9、Ubuntu `december_typst.py` 与跨机重放）；现正推进阶段 2 PR，将 `examples/github-action/release-pack-gate.yml` 固定至 `62aa2ed` 并将发布后回执指针明确指向 GitHub Release `v0.6.3` 说明与主干终验补录。

## 下一步

- 阶段 2 PR 跑绿四项 CI 并合入 `main` 后，以该提交同步打标/发布 GitHub Release `v0.6.3` 与 Mooncakes `0.6.3`，再执行双平台未登录匿名终验并在 Release 说明及主干补录最终回执。

## 边界

- 编译器诊断正文改变时仍拒绝重放。同版工具链（Moon 0.1.20261126）在修复版上已通过 CP08 65/65 离线重放。
- 独立隔离 Windows 环境的收尾压测队列（旧主干对照、`1b978c3f` 5 轮连跑/70 路径/65/540、48 文件包 90 组零 panic、公开 `0.6.2` 匿名消费 + 15 生态包与 5 纯库三策略）已全部完结并验真，因驱动未入仓且部分依赖在线包，严格作为外部附加佐证单列，不替代仓库内一键复现测试。
