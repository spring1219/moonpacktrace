# 项目状态 STATE — MoonPackTrace

- 更新于 2026-12-15。主分支基线 972fda3，v0.6.1 指向 ae6f95c，Mooncakes 正式版仍为 0.6.1。
- 本轮分支 `lnx-gpt/mpt-ds01` 继续使用 0.6.2-dev。验证时以完整提交号和分发包摘要区分候选。
- 历史交接见 [docs/05-handoff.md](../docs/05-handoff.md)，任务见 [docs/04-tasks.md](../docs/04-tasks.md)。

## 当前

- T-045 至 T-047 完成。DS-01 的六项发现已分别复验和处理。Windows 特有行为须以验证分支的 Windows 日志为准。
- 本轮追加 26 项离线 CLI 回归。门禁限制三个目标，诊断另支持 wasm。超时强制终止直接启动的进程。

## 下一步

- 另行开展 DS-02 三版本对照，重点补齐真实生态消费、策略配对、长稳与跨机重放。正式发布与合并另行决定。
