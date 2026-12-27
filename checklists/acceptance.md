# MoonPackTrace v0.6.6 最终验收清单

验收代码基于 `v0.6.6` 核心提交 [`efdb49e0`](https://github.com/spring1219/moonpacktrace/commit/efdb49e0b0142f820852bd3cd987da994d750764)（2026-12-27 针对正式验收指南 `moonc >= 1.0.0-rc3` 门槛完成最小适配并重新冻结）。下表记录项目自验，赛事结论由主办方给出。

[公开复现指南](../docs/reproduce.md) · [发布后复验](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6) · [项目复盘](../docs/06-retro.md)

## 九项要求与证据

| 要求 | v0.6.6 自验结果 | 核对入口 |
| --- | --- | --- |
| 1. 主要语言与编译器 | 核心、执行器、CLI 均为 MoonBit。全量验证与 CI 均使用 `moonc >= 1.0.0-rc3`（实测 `moonc v1.0.0-rc3+59b6157b9`），`--deny-warn` 零警告 | [源码](../src) · `moon version --all` |
| 2. 公开仓库与提交 | 匿名检出仓库与标签成功，提交记录与发布 PR 清晰可追溯 | [提交历史](https://github.com/spring1219/moonpacktrace/commits/main/) · [发布说明](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6) |
| 3. 核心功能 | `diff` 比较归档，`diagnose` 按目标定位，`replay` 核验，`check-pack` 阻止缺件包发布 | [核心](../src/core) · [执行器](../src/runner) · [CLI](../src/cmd/moonpacktrace) |
| 4. README | 提供目标、安装、源码构建、示例、退出码与执行风险；`moonc >= 1.0.0-rc3` 下零警告可复现 | [使用说明](../README.md) |
| 5. 持续集成 | Windows 和 Ubuntu 最新 `moonc >= 1.0.0-rc3` 下运行 `moon fmt --check`、严格检查、三后端测试、构建、发行契约和 Windows 到 Linux 的跨机重放 | [工作流](../.github/workflows/ci.yml) · [Actions](https://github.com/spring1219/moonpacktrace/actions) |
| 6. 可运行示例 | 原包 JS 通过，另两目标各缺一件。门禁对故障包返回 20，修复后返回 0；另附最小 `moon add` 库例 | [三目标演示](../examples/cross-target-demo/README.md) |
| 7. 核心路径测试 | `moonc v1.0.0-rc3` 下 Native **87/87**，Wasm GC 和 JS 核心各 **47/47**。专项覆盖兼容性、路径、恢复、撤回、重放、注册表、分发、Typst 与输出锁 | [十二月验收记录](../docs/december-acceptance.md) · [专项脚本](../tests) |
| 8. Mooncakes | `spring1219/moonpacktrace@0.6.6` 可匿名安装与消费。两渠道模块各 48 个文件，路径与内容逐字节匹配标签 | [Mooncakes](https://mooncakes.io/docs/spring1219/moonpacktrace) · [公开 ZIP](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.6.zip) |
| 9. 开源许可 | Apache-2.0。Unicode 数据的版本、来源与许可随源码保留，申报书列出依赖和参考项目 | [许可证](../LICENSE) · [Unicode 声明](../src/core/path_case.mbt) · [申报书](../docs/moonpacktrace_项目申报书.md) |

Native 已含核心测试。不同后端、专项脚本、压力轮次和[历史实验](../docs/evidence/README.md)分开计数。Windows 发布前本地审计受权限限制跳过三项符号链接检查，Linux CI 另执行相同审计。

## 历次验收记录

以下各项保留当时的版本、数量和用例编号。早期数字仅用于追溯。

### 一期至 v0.2.0

- [x] **双漏件 + 高噪诱饵**：未知双漏件（仅报未绑定符号，不泄露路径）+ 20 诱饵 + `_build` 噪声，在 `wasm-gc` 与 `native` 双目标下自动恢复并经复跑与撤回校验通过（退出码 `0`）—— `runner_wbtest.mbt` `acceptance 1`
- [x] **正常包基线**：原 ZIP 本身通过消费，立即返回 `ORIGINAL_ALREADY_PASSES`（退出码 `10`），0 次搜索探测 —— `runner_wbtest.mbt` `acceptance 2`
- [x] **全补仍失败**：缺失文件全量回填后仍失败，返回 `FULL_BACKFILL_FAILED`（退出码 `11`），不宣称非漏件根因 —— `runner_wbtest.mbt` `acceptance 3`
- [x] **同路径漂移不替换**：ZIP 内同路径内容过期时仅在 `content_drifted_paths` 列出，不覆盖原 ZIP 成员 —— `core_wbtest.mbt` + `runner_wbtest.mbt` `acceptance 4`
- [x] **路径与清单拒收**　ZIP 路径穿越、规范化后重名和树中逃逸符号链接返回 `15`。仅清单中的模块名、版本或依赖含非法路径时，`diagnose` 返回 `2`，`diff` 只比较文件、返回 `0`。回环服务对无效请求路径返回 HTTP 404。见 `tests/december_paths.py`、`src/core/core_wbtest.mbt` 和 `src/runner/runner_wbtest.mbt`。
- [x] **预算耗尽诚实返回**：极小 `--budget 1` 中止时返回 `BUDGET_EXHAUSTED`（退出码 `12`），`recovered_files` 为空，绝不报 `RECOVERED` —— `core_wbtest.mbt` + `runner_wbtest.mbt` `acceptance 6`
- [x] **非确定性抖动拦截**：同一包多次运行结果不一致时返回 `FLAKY_ORACLE`（退出码 `13`），绝不报 `RECOVERED` —— `runner_wbtest.mbt` `acceptance 7`
- [x] **撤回校验失败拦截与特征归一化**：撤回至原包后未重现原错返回 `ROLLBACK_CHECK_FAILED`（退出码 `14`）；完整输出哈希覆盖 45+ 行后差异、保留含耗时错误行、自动去除临时路径与 MSVC 并行 `.c` 噪声 —— `core_wbtest.mbt` + `runner_wbtest.mbt` `acceptance 7`
- [x] **基础设施/未消费目标包区分**：目标 ZIP 未被消费返回 `INFRA_ERROR`（退出码 `2`） —— `runner_wbtest.mbt` `acceptance 8`
- [x] **真实依赖与传递依赖**：进程内回环 HTTP 注册表真实安装并由 `moon` 强校验 SHA-256，支持传递依赖缓存/转发与显式 `wasm-gc`/`native` 逐目标报告 —— `runner_wbtest.mbt` `acceptance 1, 9`
- [x] **`replay` 独立复验、摘要拒假与自定义命令信任门控**：正常报告 `REPLAY PASS`；篡改摘要或含未信任自定义命令时明确拒绝（退出码 `2`） —— `runner_wbtest.mbt` `acceptance 1`
- [x] **v0.2.0 历史构建与仓库卫生**：Windows Native (`moon 0.1.20261119`) 24/24 与 Linux WSL Native (`moon 0.1.20261126`) 24/24（均含宿主 `MOON_REGISTRY_API=1` 隔离回归）+ `src/core` `wasm-gc` 12/12 均通过 `--deny-warn`；双端 Release CLI (`0.2.0`) 可直接运行；`README.md` 含安全提醒且仓库零私人路径/缓存
- [x] **二期扩展验证（`MPT-02`）**：ZIP STORE（`File::stored_of_bytes`）400KB 大文件往返无损坏；`packaging_clues` 覆盖 `.gitignore`/`.moonignore`/`pre-build`/`native-stub`/目标后缀；可选 `--mode missing-or-drifted` 漂移+漏件联合恢复与 `replay` 通过；真实历史包 `typst@0.1.2` 与两套三方案对照已由 Linux 独立验证完成并写入申报书

### 后续候选与双平台验证

- [x] **发布门禁和异地复验**：原包全部通过返回 `0`，诊断并撤回验证通过的坏包返回 `20`，尚未恢复沿用已有失败码。三目标演示经 CLI 验证。
- [x] **搜索策略与只读镜像**：默认字典序、可选确定性引导，范围和验证守卫一致。各试验写入独立索引副本，共用只读依赖索引快照。
- [x] **模块规则与对抗边界**：覆盖非根源目录、旧式打包字段、目标限定、工作区串味、空或截断 ZIP、CRLF 字节变化、目录软链接环。
- [x] **Linux 完整签名验证**：真实 CLI 在 Linux 接受完整 Windows 风格旧摘要，并拒绝被改动的错误文本。Typst 与公开版补包摘要一致。
- [x] **第二轮独立双平台终验**：从 Windows 生成原始报告，在 Linux 重定位后重放，记录实际系统和工具链。见[同一候选的三项运行回执](../docs/validation-bbe57d4.md)。

[v0.4.0 实测记录](../docs/december-validation.md)

### 补审候选

- [x] **目标一致性**：实际 Moon 后端参数与声明目标冲突时提前退出 `2`，尾随参数不被误判为工具选项，不透明脚本不能放行门禁，真实三目标健康/缺件返回 `0/20`。
- [x] **消费树绑定**：报告记录有效相对路径和字节摘要。相同字节搬迁可重放，更换断言默认拒绝，显式再验证使用独立状态。旧报告保留未绑定标记。
- [x] **失败证据**：恢复前、恢复后或撤回失败显示实际退出码及脱敏摘要，篡改报告目标与哈希均被拒收。
- [x] **多场景策略对照**：补测误导线索、无提示和低预算，记录相同预算下的成功率、搜索次数、冷装次数、耗时和峰值 RSS。
- [x] **补审候选签收**：在 Windows 与 Linux 上复跑门禁、重放和旧报告兼容用例；按候选 SHA 归档独立结果。

### 0.6.0-dev 的 Linux 回归

- [x] **门禁证据**　更新断言、未编译依赖、离线缺包拒绝放行。合法 target 子包可消费。
- [x] **输入与报告**　阻止嵌套输出、混用归档及版本不符。拒绝未知模式和小数复跑次数。含空格路径的命令重放通过。
- [x] **分发验证**　解压本地模块 ZIP 后运行三后端演示，详见[复验对照](../docs/review-followup.md)。双平台签收见上方候选记录。
