# MoonPackTrace 十二月验收记录

[v0.6.7 最终验收清单](../checklists/acceptance.md) · [公开复现指南](reproduce.md) · [历史实验材料](evidence/README.md) · [项目复盘](06-retro.md)

## 0.6.7 清单解析和多目标判定（2026-12-27）

[版本源码](https://github.com/spring1219/moonpacktrace/tree/v0.6.7) · [发布说明与渠道摘要](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.7) · [Mooncakes ZIP](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.7.zip)

- [核心提交 `68c93bb4`](https://github.com/spring1219/moonpacktrace/commit/68c93bb416a145882cf43f658ec7df9113fa0429) 在 Linux 的 `moonc v1.0.0-rc3+59b6157b9` 下通过格式、严格检查与 Native 发布构建。Native 90/90，Wasm GC 和 JS 核心各 50/50，跨目标用例不累加。模板固定该提交，可用 `git diff --exit-code 68c93bb416a145882cf43f658ec7df9113fa0429 v0.6.7 -- src moon.mod` 对比。
- [11 组兼容性测试](../tests/december_compat.py)新增 JS 对照。对分号分隔的同一行声明和等号后换行的声明，各用原始格式和 `moon fmt` 后格式执行检查、打包、真实下游消费及 CLI 检查。直接消费均通过。0.6.6 对两个未格式化的包都返回 2，0.6.7 四种输入均为诊断 10、门禁 0。
- [跨目标演示](../examples/cross-target-demo/README.md)的两个目标为 `RECOVERED`，另一个为 `ORIGINAL_ALREADY_PASSES`。这时诊断返回 10，门禁返回 20。修复后门禁返回 0。此次澄清了帮助和文档，保留原退出码与报告协议。

## 0.6.6 发布与 rc3 适配（历史记录）

[正式源码](https://github.com/spring1219/moonpacktrace/tree/v0.6.6) · [GitHub 发布说明](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6) · [Mooncakes ZIP](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.6.zip)

- **适配背景**：2026-12-27 十二月正式验收通知要求 `moonc` 版本不低于 `1.0.0-rc3`。原 `v0.6.5` 在 `moonc v1.0.0-rc3+59b6157b9` 下暴露两处兼容问题：① `src/core/archive.mbt:227` 的 `pub struct ZipPatcher` 全私有字段触发新增警告 `0102`（`pub_struct_all_private`），导致 `--deny-warn` 检查与模板构建失败、主干 CI 被迫锁定 `rc2`；② `moon 0.1.20261218` 将可执行包导入警告由 `depends on main package` 改为 `depends on executable package`，致 `src/core/diagnostic.mbt:275-289` 路径归一化失配并使 `tests/legacy_native.py` 失败。
- **最小修复与验证**：核心提交 [`efdb49e0`](https://github.com/spring1219/moonpacktrace/commit/efdb49e0b0142f820852bd3cd987da994d750764) 消除 `ZipPatcher` 警告、同时兼容新旧两种导入警告措辞并新增核心单测，解除 CI 的 `rc2` 锁定并新增 `moon fmt --check`。在 `moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9` 下，严格 `--deny-warn` 全量通过（Wasm GC 与 JS 核心各 **47/47**、Native **87/87**、Release CLI `0.6.6`、`demo.mjs`、77 项路径、10 组兼容、9 行验收、34 项 DS-01、`legacy_native.py`、5 项注册表及 48 文件分发审计）。示例模板固定到 `efdb49e0`，可用 `git diff --exit-code efdb49e0b0142f820852bd3cd987da994d750764 v0.6.6 -- src moon.mod` 核对源码零差异。发布后 CI 与双渠道 ZIP 摘要见 [GitHub Release v0.6.6](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6)。

## 0.6.5 发布核验（历史 `rc2` 基线）

[正式源码](https://github.com/spring1219/moonpacktrace/tree/v0.6.5) · [GitHub 发布说明](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.5) · [Mooncakes ZIP](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.5.zip)

**发布后结果**　[发布提交 CI](https://github.com/spring1219/moonpacktrace/actions/runs/51091339183) 四项作业通过。匿名检出标签共 88 个文件。GitHub 模块附件与 Mooncakes 包各 48 个文件，逐文件与标签一致。Windows 和 Ubuntu WSL 均从空缓存完成安装并通过三目标演示。Windows 从公开附件重建，Native 86/86、Wasm GC 和 JS 核心各 46/46。原失败用例另跑 20/20，实装 CLI 在同一目录连续写入 20 份测试包，无锁残留。两个 ZIP 的摘要见[分渠道核对步骤](reproduce.md)。

**补充复验（2026-12-24）**　从标签重建的 Windows CLI 使用发布工具链复跑 [CP07 全部 540 行](evidence/README.md)，逐行匹配预期，实际恢复 283 行。历史 CP08 仅核对清单和原件摘要。新版编译器 rc3 的严格检查限制及 rc2 复现步骤见[工具链说明](reproduce.md)。

**修复背景**　`0.6.4` 通过三轮远端 CI，公开附件与 Mooncakes 模块各 48 个文件，与标签对应源码逐字节相同。Windows 和 Ubuntu WSL 均在空缓存下安装成功。Windows 解压公开附件后，Native 首跑 83/84。复查发现，文件已按预期安装或撤回，但 `.mpt-publish` 有时未能及时清理，后续写入同一目录可能被拦截。

`0.6.5` 仅删除本轮记录的备份并尝试移除空锁目录。Windows 对清理失败最多再试 5 次。锁获取、安装、撤回均只执行一次，持续失败仍然报错。示例模板固定到 [`447ee35e`](https://github.com/spring1219/moonpacktrace/commit/447ee35e2cde521f03e503f42d3ac74b491bc825)，可用 `git diff --exit-code 447ee35e2cde521f03e503f42d3ac74b491bc825 v0.6.5 -- src moon.mod` 核对源码。

在完整检出或解压后的模块根目录执行下列命令。专项用例覆盖持久失败、未知文件保护、锁冲突和连续替换。Windows 发布前已单独执行 20 轮，每轮 16 次失败撤回与成功替换，随后完整 Native 86/86、Wasm GC 和 JS 核心各 46/46 通过。正式包摘要和复验以发布说明为准。

```sh
moon test src/runner --target native --deny-warn -f "*publication*"
moon test --target native --deny-warn
```

## 历史发布与候选记录

以下版本、提交数、测试数量及当时的主干状态均保留对应日期的基线。当前验收请从文首进入。

**0.6.4 发布核验**　检出 [v0.6.4 标签](https://github.com/spring1219/moonpacktrace/tree/v0.6.4) 运行仓库专项脚本。使用 [GitHub Release](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.4) 的模块附件和 [Mooncakes 公开包](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.4.zip) 核对分发内容。两者均应含 48 个文件，按相对路径和逐文件字节比对。最终提交、远端 CI、公开包摘要和匿名安装结果以 Release 说明为准。

## 0.6.4 兼容性回归

0.6.4 的模板固定 [核心提交 `3bfe7e0a`](https://github.com/spring1219/moonpacktrace/commit/3bfe7e0a1516a72aa90923dcb0f76c027c144b95)，对应 [PR #8](https://github.com/spring1219/moonpacktrace/pull/8) 的[首轮 CI](https://github.com/spring1219/moonpacktrace/actions/runs/51075583847)。执行 `git diff --exit-code 3bfe7e0a1516a72aa90923dcb0f76c027c144b95 v0.6.4 -- src moon.mod` 核对模板与发布源码。在完整仓库根目录执行以下命令。

```sh
git rev-parse HEAD
moon version --all
moon build src/cmd/moonpacktrace --target native --release --deny-warn
cli=_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
"$cli" --version
python3 -B tests/december_compat.py "$cli"
```

Windows 的 MSVC 开发者 PowerShell 可把最后三行换为以下命令。

```powershell
$cli = "_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe"
& $cli --version
python -B tests/december_compat.py $cli
```

[兼容性回归](../tests/december_compat.py) 在临时目录生成库、未发布的消费端和额外依赖。先用 Moon 直接消费同一份打包结果，再由工具独立安装。两个入口都须返回约定的状态并提供拉包证据。初次构建工具需要下载依赖，脚本中的下游测试使用本地索引和离线包。

| 场景 | 0.6.3 复现 | 0.6.4 验收条件 |
| --- | --- | --- |
| 普通版本、预发布版本、含额外依赖的双段消费端 | 直接消费通过，诊断 `10`、门禁 `0` | 三组对照维持原结果 |
| `0.1.0+build.1`、`audit/math/calc` | 直接消费通过，诊断和门禁均返回 `2` | JS 与 Wasm GC 均拉取并编译目标包，诊断 `10`、门禁 `0` |
| 下游另有依赖，且省略版本或使用单段模块名 | 直接消费通过，隔离消费误报索引缺失 | 两组均使用提供的索引和缓存，诊断 `10`、门禁 `0` |
| 全量回填后稳定失败、原包错误签名变化 | 分别返回 `11`、`13` | 两组对照维持原结果 |
| 同一全量回填包两次失败但错误签名不同 | 两条命令都返回 `11` | 两条命令都返回 `13`，未恢复且门禁不放行 |

### 2026-12-22 发布前的本地集成结果

验收对象为 `ebd1b469`（基线 `b1ca9d89`，版本 `0.6.4-dev.1`）。Windows 在合并前已暂存的同一棵源码树运行全套测试。Linux 独立检出集成提交，确认 `src/`、`moon.mod`、工作流及发布审计脚本与 `f4b6fdb7` 一致，复用了该提交的 Release 构建。两端使用 moonc 1.0.0-rc2。

| 范围 | 观察结果 |
| --- | --- |
| 编译与回归 | 两端 Native 84/84，Wasm GC 和 JS 的核心测试各 46/46。新脚本在公开版复现五组偏差，每组影响两个命令。候选两端 10/10。Windows 使用 `MOON_REGISTRY_API=0` 和 CI 使用的 `1` 分别通过，Linux 另用 rc1 工具链配合 Debug 版通过 10/10。 |
| 包身份 | 两端只导入 `audit/math/calc` 时核验 `audit/math` 返回 2，两者均导入返回 0。Windows 叠加三段模块名、版本含 `+`、未标版本的下游、额外依赖和真实漏件。JS 与 Wasm GC 均恢复 `b.mbt`，原包被门禁拦截（20），重放成功（0）。 |
| 负例和路径 | 两端均通过 77 项路径及清单对照和 34 项 CLI 回归。Windows 无创建符号链接权限（1314），跳过输出目录、包目录和源文件三项。Linux 在 `tests/release_audit.py` 全部执行并通过。 |
| 恢复与重放 | Windows 通过 5 种注册表组合、9 行独立场景、三后端演示和固定摘要的 Typst 样本。旧版 Windows 报告在两端分别重放 Wasm GC 与 Native，各重复两次。JS 原本已通过，未作为恢复项重放。 |
| 分发与示例 | 两端执行 `moon package` 与 `tests/distribution_audit.py`，48 个分发文件路径和字节一致。按 README 取公开 `0.6.3` 运行库例，Windows 与 Linux 三后端各 1/1。Linux 另用空缓存逐字复现，README 17 条外链和 4 条包内链接均有效。 |

上述数据对应发布前的 `0.6.4-dev.1`，未发布该开发版本。下节记录上一正式版的公开证据。

### 0.6.3 的源码与回执

- [第一阶段 PR #6](https://github.com/spring1219/moonpacktrace/pull/6) 合入 [`62aa2edd`](https://github.com/spring1219/moonpacktrace/commit/62aa2eddc2627d1138264cec3ca3c9116c2d0c61)。[PR 检查](https://github.com/spring1219/moonpacktrace/actions/runs/50481814888) 覆盖 Windows 和 Linux、分发契约及 Windows 报告在 Linux 重放。两端执行路径与清单 77 例、独立恢复场景 9 例，Linux 另下载六个固定摘要的 ZIP 复验 Typst。
- [0.6.3 工作流模板](https://github.com/spring1219/moonpacktrace/blob/v0.6.3/examples/github-action/release-pack-gate.yml) 固定上述核心提交，对应[合入后的 CI](https://github.com/spring1219/moonpacktrace/actions/runs/50482951577)。最终标签还包括模板与文档更新。在含完整历史和标签的仓库中运行 `git diff --exit-code 62aa2eddc2627d1138264cec3ca3c9116c2d0c61 v0.6.3 -- src moon.mod` 检查源码与模块声明。
- 发布后的 GitHub 和 Mooncakes 包摘要、安装及独立验包结果见 [v0.6.3 Release 说明](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.3)。比对时按文件路径和内容核对 48 项，两个 ZIP 容器的时间戳、顺序和压缩方式可不同。

## 早期版本的通用复现步骤

在完整仓库根目录运行。需要 MoonBit、C 编译器（Windows 用 MSVC 开发者终端）、Node.js 22+ 和 Python 3.10+。以下命令使用 `python3`，Windows 可换成 `python` 或 `py -3`。首次构建按 [README](../README.md) 更新索引。另跑 `tests/registry_audit.py` 时需要文件索引，先执行 `MOON_REGISTRY_API=0 moon update`，PowerShell 可先设置 `$env:MOON_REGISTRY_API = '0'` 再执行 `moon update`。请仅对可信输入运行演示和测试。

```sh
moon check --target native --deny-warn
moon build src/cmd/moonpacktrace --target native --release --deny-warn
node examples/cross-target-demo/demo.mjs
python3 tests/december_acceptance.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
python3 tests/december_paths.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
```

演示中要看三件事。故障包让两个后端分别缺失不同文件，JS 原包通过。门禁用退出码 `20` 拒绝故障包，即使工具找到了恢复文件。修复发布源后重打，三后端均通过才返回 `0`。仅凭 `replay` 成功不能签发健康发布包。

## 九项月度核查（0.6.3 基线）

依据[赛事章程「阶段三」](https://bxup9uklfcb.feishu.cn/wiki/Dx4Bwd6D1i3GfHkajQCcF7SznEd)及[十二月官网](https://moonbitlang.github.io/Hackathon2026/events/2026-12/)。公开版、主干和候选的测试数分开统计，Native 全仓已包含核心测试。

| 要求 | 可核查证据 |
| --- | --- |
| 1. MoonBit 主实现与编译器 | CLI、核心和运行器用 MoonBit 编写。用 `moon version --all` 核对 `moonc` 至少为 `1.0.0-rc1`。公开版另在 rc1 安装并消费，在 rc2 完成 Windows 与 Linux 全量测试。 |
| 2. 公开开发记录 | [公开仓库](https://github.com/spring1219/moonpacktrace) 的发布提交 `186f9823` 有 111 个可达提交。[主干快照](https://github.com/spring1219/moonpacktrace/commit/b1ca9d89b098f3b0e06266812c745ac35d99f476) 共 112 个，只多一笔交接记录。版本发布过程见上方 PR 6 和 PR 7。 |
| 3. 声明的功能 | [核心](../src/core)、[执行器](../src/runner)、[命令入口](../src/cmd/moonpacktrace) 分层。下文列出申报场景、验收证据及清单错误与路径拒收的区别。 |
| 4. 使用说明 | [README](../README.md) 提供构建、四个子命令、依赖索引、退出码与执行边界。独立下载的公开 ZIP 已从源码构建并演示。 |
| 5. 持续集成 | [发布提交的四项 CI](https://github.com/spring1219/moonpacktrace/actions/runs/50484594917) 覆盖 Windows、Ubuntu、发行契约和跨平台重放。交接提交 `b1ca9d89` 标记了跳过 CI。[当前工作流](../.github/workflows/ci.yml) 加入兼容性测试。 |
| 6. 可运行示例 | [三后端示例](../examples/cross-target-demo/demo.mjs) 在公开包和主干均通过，覆盖健康与缺件对照、迁移和重放。 |
| 7. 核心测试 | 严格检查、三后端、34 项 [CLI 回归](../tests/ds_regression.py)、5 种[索引及缓存组合](../tests/registry_audit.py)、48 文件[分发一致性](../tests/distribution_audit.py)。受限环境的跳过项见下。 |
| 8. Mooncakes | 对照 [0.6.3 模块](https://mooncakes.io/docs/spring1219/moonpacktrace) 与 [公开 ZIP](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.3.zip)。用 `moon add spring1219/moonpacktrace@0.6.3` 验证下游导入，或执行 `moon install spring1219/moonpacktrace/cmd/moonpacktrace@0.6.3` 并核对 `moonpacktrace --version`。 |
| 9. 许可证 | [Apache-2.0](../LICENSE) 与 [模块声明](../moon.mod) 一致。[调研记录](01-research.md) 列明两个直接依赖、对照项目与复用方式。此处未做逐行版权鉴定。 |

### 清单和路径的退出码

[命令行对照](../tests/december_paths.py) 覆盖 64 个应拒绝的控制字符、6 个合法文件名和 7 组清单与归档对照。仅将 `moon.mod` 的模块名、版本或依赖改为非法值，源树和归档字节保持一致时，`diff` 返回 0，`diagnose` 会在运行消费端前拒绝清单并返回 2。若归档同时含有 `moon.pkg` 和 `./moon.pkg`，两条命令均返回 15。检查脚本还核对具体错误信息，避免把无关的环境故障当成清单校验成功。

隔离范围包括独立的 `MOON_HOME`、临时目录和消费副本。消费命令仍有宿主用户权限。跨机重放需要可信报告、原始 ZIP、完整源树和消费树，必要时另备上游依赖。用 `--zip`、`--tree`、`--consumer` 指向搬迁后的输入。重放只复验已恢复目标的原错、补包和撤回，历史搜索包按摘要核对。

### 历史版本与覆盖

- **GitHub v0.6.2 / Mooncakes 0.6.2**（`03482cf`）的 48 个分发文件内容相同。Mooncakes ZIP 的 SHA-256 为 `8b842f9d41a38c7fa2811d79b1c74202ba72318e042af14cd1ba84ff37b2a6c5`。Windows 从该 ZIP 解压实测 Wasm GC 和 JS 各 41/41、Native 74/74。公开包内工作流模板仍引用 `bd92716e`。
- **此前的主干基线**（`a773cd9`）相比分发包有五个分发文件变化，涉及 ZIP 尾记录、报告版本判断、测试、README 和模板。Windows Moon 0.1.20261119、MSVC 2022、Node 24.16.0 下 Wasm GC 和 JS 各 42/42、Native 75/75。Linux Moon 0.1.20261126 下 Wasm GC 和 JS 各 42/42、Native 75/75。Windows 的 `release_audit.py` 因权限 1314 跳过三个符号链接用例，目录联接的三条退回路径已验证。Linux 独立执行符号链接测试和工作流模板，模板健康、缺件、未导入分别返回 0、20、2。

### 发布前候选与修复证据

发布前候选 `1b978c3f`、集成提交 `0fb916ce` 和路径修复 `da3e5ff` 共用 `src/` 树 `41d14586a7fcaf0b35687a55f7569a2fb3f83bd5`。这些构建仍显示 0.6.2，应按提交号复核。下文的批量数据取自这些构建，0.6.3 的专项结果请按标签对应的 CI 单独核对。

| 问题 | 原行为 | 修复与复测 |
| --- | --- | --- |
| 文件名控制字符 | 旧主干仅拦截 NUL、换行和回车。[CLI 对照](../tests/december_paths.py)的 64 个非 NUL 控制字符中有 62 个被误收。 | `normalize_rel_path` 统一拒绝 C0、DEL 和 C1。Windows 实际 ZIP 64 个异常名均返回 15，6 个合法名返回 0。Linux 独立 ZIP 对照也通过。NUL 在核心测试单独验证，Python ZIP 写入器会截断含 NUL 的文件名。 |
| POSIX 反斜杠 | POSIX 可把反斜杠当普通文件名字符。套用 Windows 分隔规则会把同级路径误判成树内路径，或在复制时改变文件布局。 | 保留真实路径的字面含义，拒绝无法原样复制的条目。Linux 新增回归覆盖同级目录、树内链接、根目录及末尾反斜杠。Windows 验证盘符、扩展前缀和目录联接。 |

Windows 与 Linux 在修复提交均通过严格检查、Wasm GC 和 JS 各 44/44、Native 78/78、34 项 CLI 回归及三后端演示。POSIX 专用测试在 Windows 有平台保护，其有效断言由 Linux 执行。Windows 新增盲排九行及固定历史 Typst 的两次复验也通过。原始 22 候选的两组恢复文件分别为 `jade.mbt` 与 `reed.mbt`、`slot_03.mbt` 与 `slot_16.mbt`。每组都核对了补包摘要、撤回、重放绑定和低预算失败。

## 申报场景逐项复核

| 场景 | 本轮观察 |
| --- | --- |
| Typst 0.1.2 真实故障 | Wasm GC 找回 `fonts_wasm_gen.mbt`，Native 找回 `fonts_gen.c`。两者分别搜索 2 / 1 次，冷装 9 / 8 次。恢复后断言读到 17 种字体、首项 337132 字节。撤回后重现原错，独立重放各两次通过。 |
| 双缺件盲排 | 原申报的两套 22 候选输入在 Linux 和 Windows 修复版上复测，默认策略每后端分别搜索 8 / 28 次、冷装 15 / 35 次，补包摘要与历史一致。两套在预算 1 时共四个目标均返回 12。对照细节见[原记录](december-validation.md)。 |
| 漂移与规则线索 | 新增测试将一个文件留在旧版本、另一文件移出 ZIP。默认只补缺件返回 11，显式启用替换后识别两类改动并重放。Typst 报告的两项生成物均指向 `moon.pkg` 第 29 行。忽略规则、反选、原生桩、后端声明和 400 KB STORE 往返由 [core 测试](../src/core/core_wbtest.mbt) 覆盖。 |
| 隔离及重放 | [运行器测试](../src/runner/runner_wbtest.mbt) 覆盖下载计数、独立 `MOON_HOME` 与临时目录、传递依赖、正常包 10、全补失败 11、预算 12、抖动 13、撤回不符 14、路径 15 和未消费 2。重放检查输入和补包摘要、消费端绑定及原错，拒绝无授权的自定义报告命令。 |

### 如何复现真实故障

在完整仓库运行下列命令，`--out` 指定一个尚不存在的短路径。首次加 `--fetch` 取六个固定摘要的公开 ZIP，以后复用同一缓存并省略该参数。示例将缓存和证据保存在仓库的同级目录，运行前请按需改到自己的临时目录。历史样本包含已弃用的 flate 0.8.5，仅用于复验。

```sh
python3 -B tests/december_typst.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe --fetch --cache ../mpt-cache --out ../mpt-typst
```

脚本以 0.1.2 原包为基准，仅从 0.1.3 拿两个生成物重建对照树。其内容与历史完整树的两文件逐字节一致。四个上游依赖使用限定版本的本地测试索引。诊断和重放均禁用上游联网。候选名没有传给搜索器。核验 `result/report.json`、`result/report.md`、`diagnose.log` 和 `replay.log`。原包及各目标补包的完整摘要固定在[脚本](../tests/december_typst.py)中。仓库不分发第三方字体。

### 新增盲排对照

[独立脚本](../tests/december_acceptance.py)从零生成有 20 个文本干扰项和两个缺件的 ZIP 对照，忽略规则只命中干扰项。每个目标预算 40，重复次数 2。下列数字在 Windows 主干、Windows 与 Linux 修复版上相同，每格为搜索次数 / 冷安装次数。此样例的候选排序与申报原样例不同。

| 策略 | Wasm GC | Native |
| --- | ---: | ---: |
| ddmin | 28 / 35 | 28 / 35 |
| guided | 6 / 13 | 6 / 13 |
| adaptive | 3 / 10 | 3 / 10 |

两后端、三策略和 JS 漂移替换得到相同补包摘要 `c8dc7b8b07f029a966c8b830c137ec757bfc7659b7ee0a763e78f40f413fc907`。脚本还校验每次目标包拉取、复跑摘要、原始与撤回错误签名、重放绑定和输入未变。仅本组样例上自适应策略比默认策略少 25 次冷装。线索可能误导搜索，恢复文件组也不保证全局最小。

## 历史批量验证记录（`da3e5ff`）

2026-12-24 在主干补充 [CP07 输入包、540 行结果和 CP08 清单](evidence/README.md)。下面保留历史实测值，不将其计入最终版单元测试。

### 180 组输入，540 次独立诊断

Windows 用修复版 `da3e5ff` 的 Release CLI，逐组固定同一个库、原 ZIP、消费用例和该组预算，在 Wasm GC 上比较三种策略。只用本地数据，`--repeat 1` 与历史矩阵一致。初次试跑使用默认重复次数 2，冷装数不可比，未混入下表。正式运行使用独立输出目录，重新覆盖全部 540 项。测试集含稀疏、密集、线索误导、低预算、可替代实现和非单调组合，每类 30 组。

| 策略 | 恢复 0 | 全补失败 11 | 预算耗尽 12 | 搜索次数 | 冷装次数 |
| --- | ---: | ---: | ---: | ---: | ---: |
| ddmin | 90 | 60 | 30 | 1952 | 2492 |
| guided | 93 | 60 | 27 | 998 | 1544 |
| adaptive | 100 | 60 | 20 | 569 | 1129 |
| 合计 | 283 | 180 | 77 | 3519 | 5165 |

**540/540 与预期相符。** 逐项核对输入指纹、目标、预算、退出码、状态、恢复集、补包摘要、搜索和冷装次数。每轮检查目标 ZIP 拉取及基础设施错误，成功时核对撤回签名和预先封存的可行文件组合。100 组至少被一种策略恢复，同组成功结果的 ZIP 摘要没有分歧。自适应策略的 284 条逐件撤销记录均能指回相应的失败试验。

在这份固定测试集上，adaptive 比 ddmin 少 1363 次冷装（54.7%），多恢复 10 组。全量补齐会引入冲突时，三种策略都可能在搜索前停止。退出 11 只能证明全量补齐失败，无法排除某个子集可用。故保留默认策略及其可解释的排序规则。

- CP07 的 `batch/fixtures`、`batch/sealed_truth.json` 和 `D-y-540.csv` 可从[主干输入包](evidence/cp07-inputs.zip)获取。发布模块和原标签不含此包。真值文件 `batch/sealed_truth.json` 的 SHA-256 为 `c5f9b89fa5358f64cbb6b7d94c67776ca3c239b09c2b008277e63247ffc9370b`，对照表 `D-y-540.csv` 的 SHA-256 为 `6eb9376be781163730c83a40dbe96e6f567d656e3c1dfab82b69c0b0e0cc8a21`。每个目录使用同一条 `moon run . --target {target}` 消费命令。完整仓库中的九行独立测试可直接运行，不依赖该批历史资料。
- 本地实测程序 SHA-256 为 `beb6074abb0b49bcff17a2496581e2217092e88be5efce62f8f8522d328730a4`。该摘要标识本次构建，不要求其他编译器产出字节相同的可执行文件。

### Windows 历史报告在 Linux 上重放

CP08 历史包中有 16 个模块、81 份报告。16 份原包本就通过，另 65 份经受控删件再恢复。使用 Linux Moon 0.1.20261126 和修复版 `da3e5ff`，按原输入离线重放一次，Wasm GC 41/41、Native 18/18、JS 6/6 均通过。65 个报告标识、报告 SHA-256、模块、目标和退出状态已与原件逐项核对。历史结果包摘要为 `776cc7e3b2aa8738d0590e5379f0bed879d98669d7566a1e140e19cd2285fcb5`。此结论限定于同版工具链。

主干提供[来源包清单](evidence/cp08-sources.csv)和[逐份报告摘要](evidence/cp08-reports.csv)。原件含本机路径并依赖第三方输入，未随仓库分发。当前 CI 验证当次生成的跨机样例，不能替代上述 65 份原件。

### 分发与独立对照

集成版 `0fb916ce` 在 Windows 和 Linux 的直接打包与门禁打包各自比对一致，均为 48 个文件。Windows 本次构建的 ZIP 摘要为 `32029ee0c5693b3465d2f2c752848a9e3ee0dc8abc1f77025d9d20e08d73dcfd`。Linux 从分发包重建 CLI 后通过注册表、路径和工作流模板审计。两个平台并未要求 ZIP 容器元数据相同。

独立 Windows 虚拟机另做了四组补充验证。旧主干 `a773cd99` 完成构建、演示和 65/540 两批对照，因缺少 Python 未计入 34 项 CLI 回归。候选 `1b978c3f` 完成五轮 Native 与演示、路径对照和两批复核。另有分发包 90 组压力测试，以及公开 0.6.2 匿名消费、15 个生态包的静态检查和 5 个纯库的三策略试验。部分驱动和输入未随仓库分发，仅作补充记录，不计入上表和 CI 测试数。

## 评分表复核与答辩要点

章程 §4.3 标注适用 8、9、10 月。以下用该节每项 25 分的量表做预审。十二月官网未给出单独的数值评分线。这里的等级属于自评，不能换算为赛事奖项。

| 维度 | 自评 | 支撑与保留意见 |
| --- | --- | --- |
| 工程深度与实现强度 | 优秀 | 命令行覆盖差集、真实发布打包、逐目标恢复和可搬迁复验。真实字体故障及负例均能脱离维护者工作区复跑。已发布版与本地修复分开列示。 |
| 技术贡献与攻关 | 优秀 | 以 ZIP STORE 换取确定性和大文件正确性，代价是归档体积。每次真实消费需重新安装和构建。自适应策略按样例降低试验次数，同时保留独立复跑与撤回。 |
| 生态增量 | 良好 | 在通用缩减器之外提供包级实验、目标依赖编译证据及可复验报告。已有真实故障、匿名下游导入和多模块对照。暂无外部维护者长期采用数据，受控删件也不能当作社区原生故障。 |
| 开发与验证能力 | 优秀 | 故障先在未修复版本复现，独立命令行检查与核心测试互相核对。发行包与源码分别构建，离线样本固定摘要。跨工具链可能改变编译错误正文，不能把拒绝重放直接判断为包已修好。 |

**现场解释建议**　先说明为什么源码树能过、发布 ZIP 却失败。预生成物可能只存在于工作区，真实下游安装才能观察到缺失。随后让评委指定一个后端，依次展示原错、补包通过和撤回后的同一错误特征。最后指出三个限制。文件组只对该用例充分，编译记录无法代替业务断言，重放摘要也不能证明报告来源。
