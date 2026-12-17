# 项目状态 STATE — MoonPackTrace

- 2026-12-17。GitHub 发行版本为 0.6.2，基于冻结 F 1a18d81。上版 v0.6.1 对应 ae6f95c。
- 历史交接见 [docs/05-handoff.md](../docs/05-handoff.md)，任务见 [docs/04-tasks.md](../docs/04-tasks.md)。

## 当前

- T-053 冻结 F 已合并，main 四项 CI 和同版工具链 65 份跨机重放通过。
- T-054 模块和 CLI 版本统一到 0.6.2。保留 dev.2、dev.3、dev.4 的重放上下文检查。仅面向 GitHub 发布。

## 下一步

- 以 [GitHub Releases](https://github.com/spring1219/moonpacktrace/releases) 为发行记录。Mooncakes 发布独立安排。

## 边界

- 编译器诊断正文改变时仍拒绝重放。F 使用 Moon 0.1.20261207 对 CP08 的旧报告通过 62/65。
- 未在 Windows 用 F 重跑全部真实模块，未执行连续 12 小时长稳。
