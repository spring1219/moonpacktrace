# 项目状态 STATE — MoonPackTrace

更新于 2026-12-27。[任务看板](../docs/04-tasks.md) · [交接簿](../docs/05-handoff.md) · [最终验收清单](../checklists/acceptance.md)

## 当前

- T-063 完成 `v0.6.7` 源码与发布准备。模板固定核心 `68c93bb4`。清单可以同一行写多个声明或在等号后换行，诊断和门禁保留原有退出码。
- Linux `moonc v1.0.0-rc3+59b6157b9` 严格检查与发布构建通过，Native 90/90、Wasm GC 与 JS 核心各 50/50。详见[十二月验收记录](../docs/december-acceptance.md)。

## 交付核对与限制

- [复现指南](../docs/reproduce.md)列出标签与发布包核验方法。实发摘要和匿名安装结果见 [GitHub Release](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.7)。比赛取 12 月 31 日 23:59 的仓库快照。
- [CP07 与 CP08](../docs/evidence/README.md)分开说明。前者已补充自建输入并在历史 `v0.6.5` 复跑 540/540。后者有 65 份同版工具链历史重放记录，原始工作目录未公开，不能据清单重放。
