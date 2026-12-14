# 项目状态 STATE — MoonPackTrace

- 更新于 2026-12-14。GitHub 的 main 与 v0.6.1 指向 ae6f95c，Mooncakes 公开版为 0.6.1。
- 开发分支 `lnx-gpt/mpt-replay-evidence` 基于 17641ad，仍为 0.6.2-dev。临时验证分支仅供 CI，未合并或发布。
- 历史交接见 [docs/05-handoff.md](../docs/05-handoff.md)，任务见 [docs/04-tasks.md](../docs/04-tasks.md)。

## 当前

- T-042 至 T-044 完成。旧格式识别、早期工作区警告兼容、搜索子集与 ZIP 重建、逐件撤回证据核对已加入开发版。
- 本地格式与严格检查、Wasm GC 和 JS 核心各 34/34、Native 65/65、Release 构建、三后端演示、三组审计通过。正常样本退出 0，四份矛盾样本均退出 2。

## 下一步

- 发布前核对同一文件树的验证分支和 Windows 跨机重放，正式发布另行决定。公开模板仍固定到 bd92716，待新版本可公开拉取后更新并复跑模板。
