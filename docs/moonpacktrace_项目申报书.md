# `MoonPackTrace` 项目申报书

[Mooncakes 0.6.6](https://mooncakes.io/docs/spring1219/moonpacktrace) · [GitHub v0.6.6](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6) · [十二月验收记录](december-acceptance.md)

当前发布源码版本为 **0.6.6**（适配 `moonc >= 1.0.0-rc3` 严格编译与可执行包警告，并解除 CI 工具链锁定），继承 `0.6.5` 的 Windows 锁清理及 `0.6.4` 的多段模块兼容、编译归属与回填稳定性检查。发布包摘要和安装复验记录见 [GitHub Release v0.6.6](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6)。

```bash
moon install spring1219/moonpacktrace/cmd/moonpacktrace@0.6.6
moonpacktrace --version
```

## 1. 项目名称
**MoonPackTrace**（纯 MoonBit Native 依赖消费漏件与漂移诊断、隔离复验工具）

## 2. 项目简介
`MoonPackTrace`是一个以 **MoonBit Native** 主导开发的开源命令行开发者工具，专门解决 MoonBit 库维护者常见的「源码本地构建正常，但发布 ZIP 作为注册表依赖被下游安装消费却失败」的排错难题。

工具接收三个输入——实际发布 ZIP、同版本同配置的完整源树（含已生成文件）及独立下游消费用例，在零外部 Python/Shell 适配脚本的前提下，通过进程内回环 HTTP 注册表、每轮全新隔离 `MOON_HOME` 与独立临时目录、真实 SHA-256 校验和验证与传递依赖转发，按显式目标（`wasm-gc` / `native`）逐目标自动执行「原包稳定失败 → 全量回填通过 → ddmin 缩减 → 多次复跑确认 → 撤回至原包重现去除临时路径后的同特征错误」，输出机器可读 `report.json`、`report.md`、只读打包规则线索（`packaging_clues`）及可独立强校验复验的 `replay` 工作流。

## 3. 项目方向与通用性说明
- **项目方向**：开发者工具（CLI / 包发布与依赖消费诊断工具）。
- **生态定位与差异化**：MoonBit 在安装注册表依赖时不执行依赖包的 `pre-build` 步骤（而本地或 `moon.work` 工作区会执行 `pre-build` 掩盖缺件）。生态近邻中，`Hing7/moonreduce` 面向单文件文本/JSON 通用缩减，`moonrockz/moonbit-registry-tools` 提供独立私有注册表服务，`typst.mbt` 的 `package_smoke.sh` 依赖项目硬编码文件清单。`MoonPackTrace` **不宣称在搜索次数上超越专用适配后的 `MoonReduce`**，而是面向任意 MoonBit 第三方库提供**开箱即用、零项目适配脚本**的真实依赖消费诊断闭环、跨目标独立证据链、只读打包规则线索与可选内容漂移替换诊断。
- **跨平台通用性**：纯逻辑核心包 `src/core` 零 OS/网络依赖，支持 `wasm-gc` 与 `native` 双后端测试；完整 CLI 基于 `moonbitlang/async` 与 `bobzhang/zip` 编译为原生可执行文件，已在 Linux（`moon 0.1.20261126`）与 Windows（`moon 0.1.20261119`）双平台实测通过。

## 4. 预期使用场景
1. **跨目标历史发布故障定位（真实案例：`moonbitlang/typst@0.1.2`）**：当发布包在 `wasm-gc` 下仅报未绑定符号（`Error [4021]`，不泄露文件名）、在 `native` 下缺失不同生成文件时，维护者无需手写文件清单或自建本地注册表。在独立 Linux 实测（基于 `0a058d6a` 叠加 `MOON_REGISTRY_API=0` 与 ZIP STORE 修正，已合入 `v0.2.0`）中，`MoonPackTrace` 零提示自动为 `typst@0.1.2`（原包 `b80667e1…d892`，离线加载 4 个真实上游传递依赖）定位出 `wasm-gc` 缺件 `typst_assets/fonts/fonts_wasm_gen.mbt`（2 搜索 / 9 冷装，补包 `195bdbac…be12`）与 `native` 缺件 `typst_assets/fonts/fonts_gen.c`（1 搜索 / 8 冷装，补包 `e3a0d4c4…62b0`），双目标撤回校验与 `replay --repeat 2` 均 `PASS`。
2. **无文件名泄露的多漏件盲排（独立构造对照）**：在 22 候选（含 20 个干扰项或全 `.mbt` 分散排列）且仅报未绑定符号的两套独立样例中，按报错路径逐条补件均停在 `0/2`；`MoonPackTrace` 无需任何项目适配器，在 `wasm-gc` 与 `native` 双目标均准确找回 2 个必需文件（样例 1：8 搜索/15 冷装；`audit/frame`：28 搜索/35 冷装）并通过 `replay` 复验（与专用适配后的 `MoonReduce` 结论一致）。
3. **发布前同路径过期生成物排查与只读线索核查**：默认 `missing-only` 模式将同路径字节漂移文件列为 `content_drifted_paths` 负对照且绝不误覆盖；需要排查过期生成物时可显式启用 `--mode missing-or-drifted` 同步定位并在 `replay` 中强校验；同时输出命中 `.gitignore`/`.moonignore`、`moon.pkg` `pre-build`/`native-stub` 及目标后缀的只读线索，辅助维护者审视打包配置。
4. **CI 与开源审查独立复验**：审查者无需重跑搜索，只需携带对应原包、源树与消费树执行 `moonpacktrace replay --report report.json`（异机搬迁可配合 `--zip`/`--tree`/`--consumer`），在确认输入与报告可信的前提下，即可在独立 `MOON_HOME` 与临时目录中独立核验原/补包 SHA-256 与「原错 → 补通 → 撤回重现原错」闭环。

## 5. 已实现的核心功能
- **纯 MoonBit 归档差集与确定性重打包（`src/core`）**：内置纯 MoonBit FIPS 180-4 SHA-256、基于 `bobzhang/zip` 以 ZIP STORE（`File::stored_of_bytes`）确定性重打包（消除大文件重压损坏风险）、严格区分缺失集与同路径内容漂移集，支持默认 `missing-only` 与可选 `--mode missing-or-drifted` 双模式。
- **全链路安全路径过滤与恶意输入拒收**：拦截 ZIP/树中 `..` 穿越、绝对路径、完整 C0/DEL/C1 控制字符、ZIP 重复与规范化/大小写折叠重名碰撞（`src/x.mbt` vs `src/./x.mbt`）、POSIX 路径规范化静默改名以及源树/消费树逃逸符号链接（退出码 `15`）；非法 `moon.mod` 模块名/版本/依赖在 `diagnose` 中明确拒收（退出码 `2`，`diff` 仅做文件差集不校验清单语义），回环 HTTP 注册表亦拒收非法路径请求。
- **进程内回环 HTTP 注册表与工具链工作环境隔离（`src/runner`）**：基于 `moonbitlang/async/http` 绑定 `127.0.0.1:0`，支持传递依赖本地缓存与上游转发、刷新 `.index` SHA-256 供 `moon` 强校验；每轮隔离绝对路径 `MOON_HOME`、独立 `TEMP`/`TMP`/`TMPDIR` 并强制 `MOON_REGISTRY_API=0` 与 `NO_PROXY=127.0.0.1,localhost`（工具链工作环境级隔离，继承宿主进程权限，非操作系统/容器级安全沙箱，请仅运行可信输入）；精确计量目标包拉取次数以区分「基础设施/未实际消费目标包」与「用例失败」。
- **带诚实守卫的 ddmin 诊断、只读规则线索与可信 `replay`（`src/cmd/moonpacktrace`）**：提供 `diff`、`diagnose`、`replay` 三子命令；完整输出归一化（去除临时路径、端口、行内耗时与 MSVC 并行 `.c` 噪声，不截断长输出）计算撤回签名；预算耗尽（`12`）、抖动（`13`）、撤回失败（`14`）、全补未恢复（`11`）、正常包（`10`）均诚实返回对应非零状态；`replay` 强校验原/补包摘要并对含自定义非 `moon` 命令的外部报告默认拒绝自动执行（须显式 `--trust-report-cmd`）。

- **公开第一轮（`v0.3.0`）**：加入发布门禁 `check-pack`，真实打包后分别做 `wasm-gc`、`native` 与 `js` 冷安装。全通过返回 `0`，诊断出缺陷仍阻止发布（返回 `20`），报告可独立重放。附原创一键示例、异地重放和双平台 CI 配置，Linux/Windows 双平台均已通过公开 CI。

- **历史版本（`v0.4.0`）**：支持跨 OS 诊断签名和可选引导搜索。`audit/frame` 两个目标分别减少 22 次冷安装，恢复文件和补包摘要一致。误导线索下，引导搜索从 24 增至 31 次冷安装，小预算时可先耗尽。默认继续使用字典序。发布门禁校验实际命令目标；重放按消费树字节摘要区分同用例和换用例。另加入只读上游缓存、工作区警告与 Moonspec 历史发布包对照。[验证记录](december-validation.md)
- **已发布版本（`v0.5.0` 至 `v0.6.2`，`03482cf`）与 `v0.6.3` 修订**：`v0.5.0`–`v0.6.2` 新增配置规则 1-based 行号与结构化 `remediation_hints`、`--github-annotations` 与 GitHub Actions 发布门禁工作流模板、`--strategy adaptive` 自适应搜索与 `removal_checks` 逐件撤销证据（[自适应实测](adaptive-search.md)）、Unicode 17.0 简单大小写折叠碰撞与符号链接拒绝、门禁目标依赖 `.mi` 编译验证与全量测试约束、`replay_context_sha256` 报告上下文校验与全量/搜索重建摘要核验；`a773cd99` 及 `v0.6.3` 进一步补齐 EOCD 注释长度校验、语义版本重放上下文比对、完整 C0/DEL/C1 控制字符拦截与 POSIX 路径边界修复。

- **最终验收版本 `v0.6.6`**　面向 `moonc >= 1.0.0-rc3` 完成最小兼容适配与 CI 解锁，继承 `v0.6.5`/`v0.6.4` 全部修复（Native 87/87、Wasm GC 与 JS 核心各 47/47）。

## 6. 原创 / 移植说明
**原创项目**（Apache-2.0）。所有诊断核心逻辑（纯 MoonBit SHA-256、安全路径过滤、ZIP 差集与不覆盖/可选漂移重打包、只读打包规则线索引擎、ddmin 状态机、完整输出错误签名归一化、进程内回环注册表、隔离消费编排及可信 `replay` 复验）均为从零以 MoonBit 编写，非已有工具直接移植。

## 7. 参考开源项目说明
本项目非移植项目，在架构设计、依赖组合与生态对照中参考或使用了以下公开开源项目：
- `moonbitlang/async@0.22.10`（Apache-2.0，https://github.com/moonbitlang/async ）：作为依赖用于进程内回环 HTTP 注册表、上游转发、子进程超时控制与异步文件系统操作；
- `bobzhang/zip@0.1.4`（Apache-2.0，https://github.com/bobzhang/zip.mbt ）：作为依赖用于纯 MoonBit ZIP 解析与 ZIP STORE 归档生成；
- `Hing7/moonreduce`（https://github.com/Hing7/moonreduce ）：参考其 delta debugging 与 `replay` 独立复验工作流思路，并在同预算对照中作为基线实测对比；
- `moonrockz/moonbit-registry-tools`（https://github.com/moonrockz/moonbit-registry-tools ）：参考其 `$MOON_HOME/config.json` 与 `/user/<owner>/<pkg>/<ver>.zip` 注册表路径约定；
- `moonbitlang/typst.mbt`（Apache-2.0，https://github.com/moonbitlang/typst.mbt ）：参考其 `scripts/ci/package_smoke.sh` 依赖语义说明，并以公开历史包 `typst@0.1.2`/`0.1.3` 作为独立外部实证案例（仓库内不内嵌任何第三方字体或源码资产）。

## 8. GitHub 仓库链接
- **公开仓库**：https://github.com/spring1219/moonpacktrace
- **最终验收记录**　`moonc v1.0.0-rc3` 下 Native 87/87、Wasm GC 与 JS 核心各 47/47。三目标演示对故障包返回 20，修复后返回 0。详见[九项清单](../checklists/acceptance.md)、[复现指南](reproduce.md)和[历史材料范围](evidence/README.md)。
- **历史验证记录**：
  - **已公开基线（`origin/main` @ `0a058d6a`，`v0.1.0`）**：GitHub Actions `ubuntu-latest` CI（[Run #47734538315](https://github.com/spring1219/moonpacktrace/actions/runs/47734538315)）全绿通过，覆盖 `--deny-warn`、`src/core` `wasm-gc` 10/10、全仓 Native 19/19 与 Release CLI 构建。
  - **公开二期增量（`origin/main` @ `aa229e10`，`v0.2.0`）**：新增 `MOON_REGISTRY_API=0`/`NO_PROXY` 环境隔离、ZIP STORE 大文件重打包修复、`packaging_clues` 只读线索与可选 `--mode missing-or-drifted` 漂移诊断；Linux WSL Native（`moon 0.1.20261126`）与 Windows Native（`moon 0.1.20261119`）在宿主 `MOON_REGISTRY_API=1` 下均通过 **24/24** 全量测试（12 核心 + 12 端到端集成）与 Release CLI 构建。
  - **公开版本（`v0.6.2`、`a773cd99` 及 `v0.6.3` 修订）**：`v0.6.2`（`03482cf`）已同步公开发布至 GitHub Releases 与 Mooncakes（48 文件一致，匿名三后端消费与 `moon install` 通过）；`v0.6.3` 整合 `a773cd99` 与路径/控制字符修复及十二月专项验收脚本，详见 [`december-acceptance.md`](december-acceptance.md) 与 [`acceptance-20261214.md`](acceptance-20261214.md)。
  - **安全与边界提醒**：`check-pack`、`diagnose` 与 `replay` 会执行消费端命令，`check-pack` 还会运行打包命令，请仅运行可信消费代码与可信报告；诊断结论仅针对固定下游用例与显式目标，不宣称全局最小解或上游代码根因。
