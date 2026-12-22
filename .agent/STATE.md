# 项目状态 STATE — MoonPackTrace

更新于 2026-12-22。[任务看板](../docs/04-tasks.md) · [交接簿](../docs/05-handoff.md) · [十二月验收记录](../docs/december-acceptance.md)

## 当前

- T-059，`0.6.5` 发布源码。基线 `v0.6.4`（`e74b266b`），模板固定到 `447ee35e2cde521f03e503f42d3ac74b491bc825`。修复 Windows 反复替换输出后偶发的锁清理错误，保留锁冲突拦截。
- Windows moonc 1.0.0-rc2 共 320 次回滚与替换，随后 Native 86/86、Wasm GC 和 JS 核心各 46/46 通过。未跟踪申报材料保留原状。
- T-058 的 [0.6.4 发布回执](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.4) 含两份 48 文件比对、双平台安装及 Windows 异常复现记录。

## 下一步与阻塞

- 以 [0.6.5 发布回执](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.5) 的标签、主干 CI、双端公开包摘要和安装结果为准。发布后应从实发包复跑锁清理专项及完整 Native 测试。

## 边界

- 编译器诊断正文改变时仍拒绝重放。同版工具链（Moon 0.1.20261126）在修复版上已通过 CP08 65/65 离线重放。
- 独立隔离 Windows 环境的收尾压测队列（旧主干对照、`1b978c3f` 5 轮连跑/70 路径/65/540、48 文件包 90 组零 panic、公开 `0.6.2` 匿名消费 + 15 生态包与 5 纯库三策略）已全部完结并验真，因驱动未入仓且部分依赖在线包，严格作为外部附加佐证单列，不替代仓库内一键复现测试。
