# 项目状态 STATE — MoonPackTrace

更新于 2026-12-24。[任务看板](../docs/04-tasks.md) · [交接簿](../docs/05-handoff.md) · [最终验收清单](../checklists/acceptance.md)

## 当前

- T-060 完成验收文档与证据补录。代码冻结在 `v0.6.5`（`9ec3a4e8`），保留发布标签和模块。主干 CI 固定发布工具链 rc2，保留严格检查。[发布后复验](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.5)已完成。
- Windows 从标签重建，Native 86/86，Wasm GC 与 JS 核心各 46/46。专项复验见[交接簿](../docs/05-handoff.md)。未跟踪的旧申报材料保留原状。

## 下一步与限制

- 无进行中的代码任务。rc3 对 `ZipPatcher` 报 0102，冻结代码仍有此兼容性限制。核对实发文件使用标签，查阅新增材料使用主干[复现指南](../docs/reproduce.md)。
- [CP07 与 CP08](../docs/evidence/README.md)分开说明。前者已补充自建输入并在冻结版复跑 540/540。后者有 65 份同版工具链历史重放记录，原始工作目录未公开，不能据清单重放。
