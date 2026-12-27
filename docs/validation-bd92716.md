# 0.6.0-dev 成品审查整改回执

> 历史记录，结论仅适用于下文标注的版本或提交。本版请查阅[验收清单](../checklists/acceptance.md)和[复现指南](reproduce.md)。

2026-12-12 UTC · [原审查](product-audit-d603022.md) · [运行时 bd92716](https://github.com/spring1219/moonpacktrace/commit/bd92716e18f0fcbc2b9f0a1401eaef5e9534ef07) · [双平台运行](https://github.com/spring1219/moonpacktrace/actions/runs/48995350147)

以审查提交 `2a5d91a` 和后续修复 `692ba69` 为基础。模板固定到 `bd92716`。模板、分发测试与文档的后续提交沿用同一份运行时代码。这里记录开发分支的验收，正式标签仍为 `v0.5.0`。

## 逐项复验

| 原审查项 | 结果和复验入口 |
| --- | --- |
| 1. 打包语义 | [真实打包对照](../tests/release_audit.py)中，直接包缺少目录链接下的两个文件，下游无法导入，仅补回这两件即可恢复。门禁在打包前指出链接并返回 15。普通目录、库内文件链接、可见噪声文件与嵌套构建目录在两个包中的路径和内容相同，下游 JS、Wasm GC 均通过。 |
| 2. 归档保护 | 试验前和发布锁内两次核对实际路径。JSON、Markdown、相对路径、目录别名冲突返回 2，输入摘要不变。Windows 另测大小写别名。 |
| 3. 参数 | [三后端演示](../examples/cross-target-demo/demo.mjs)验证空值、空白项、首尾和连续逗号、重复目标、重复单值参数及数值越界。有效的逗号列表和重复指定不同目标都能工作。 |
| 4. 发布模板 | [模板测试](../tests/template_audit.py)执行示例 YAML 中的构建和验证脚本，实际获取固定提交、打包并运行下游测试。三个后端分别覆盖健康 0、缺件 20、仅声明依赖 2。工作流额外核对请求目标、报告状态和 ZIP 摘要。 |
| 5. 依赖索引 | [真实依赖对照](../tests/registry_audit.py)调用 `bobzhang/zip@0.1.4`。只有 ZIP 时，默认及离线上游都指出具体文件索引。仅有索引时指出缓存 ZIP。完整缓存返回 0，未导入返回 2。 |
| 6. 报告 | 格式 1.2 的矛盾汇总、错误目标退出码、重复恢复路径、不完整日志、虚假撤回、试验阶段或次数异常、跳过的健康目标与历史矛盾均被拒绝。旧格式缺失日志仍可实跑并提示。混合报告标明部分复验。 |
| 7. 首次安装 | 全新 HOME 和仅含工具链的 MOON_HOME，API 模式更新后安装两项依赖，测试并构建 Release，安装 CLI 后核对版本。再以文件模式单独生成下游所需索引。 |
| 8. 内置帮助 | 演示校验 `check-pack` 的打包提示、`PACK_VERIFIED` 和重放超时参数。 |

## 交付验证

- [Windows](https://github.com/spring1219/moonpacktrace/actions/runs/48995350147/job/150699107832) 和 [Ubuntu](https://github.com/spring1219/moonpacktrace/actions/runs/48995350147/job/150699108048) 都通过 Wasm GC 34/34、Native 65/65、Release 构建、真实打包对照和三后端演示。Native 已包含核心测试。两个宿主均实际创建了测试链接，权限不足的 Windows 环境会明确打印跳过原因。
- [Windows 原始移交包](https://github.com/spring1219/moonpacktrace/actions/runs/48995350147/artifacts/16625653838) 的 SHA-256 为 `fee925adef601ea388d7427cfbaedbe1ab22d3d2f9f8928de69fd819f46e4bb4`。下载核对后在 Debian 13 离线重放，消费端摘要匹配，Wasm GC 和 Native 各复跑两次，JS 原本通过并明确标为跳过。见[独立跨机作业](https://github.com/spring1219/moonpacktrace/actions/runs/48995350147/job/150700642103)。
- 本地解压 Moon 模块 ZIP 后在解压目录运行 Native 65/65、重建 Release 并使用重建的 CLI 完成演示和真实传递依赖测试。[分发对照](../tests/distribution_audit.py)从独立下游导入本项目的 `core` 并断言 SHA-256。直接分发包和门禁包逐项比对文件，两者都需在三个后端通过。最终提交的 CI 保留实际测试的开发 ZIP 和摘要。
- [生态脚本](../examples/ecosystem-audit/README.md)的九组固定归档均符合预期。八个正例在三后端消费，受控删件的 24 组均成功恢复、撤回并重放。INI 保留为预期编译失败负例。

## 判读边界

正式发布需单独决定。工作流使用实际门禁退出码，不能用重放成功替代门禁通过。独立下游要覆盖关键 API。这些试验只确认列出的工具链、文件和用例，未测试不可信代码隔离、断电恢复或任意文件系统的并发替换。
