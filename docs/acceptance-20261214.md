# MoonPackTrace 九项验收审查

本版请查看 [v0.6.7 九项清单](../checklists/acceptance.md)、[复现流程](reproduce.md)和[十二月验收记录](december-acceptance.md)。下文按版本保留历史结果、工具链和发布入口。

## 0.6.6 发布与 `moonc >= 1.0.0-rc3` 复验入口（2026-12-27）

面向 12 月正式验收指南的 `moonc >= 1.0.0-rc3` 最小适配（核心提交 `efdb49e0`）与复验命令见[十二月验收记录](december-acceptance.md)与[公开复现指南](reproduce.md)。实际安装结果、包摘要与对应 CI 见 [v0.6.6 发布说明](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6)。

## 0.6.5 发布复验入口（2026-12-22）

Windows 报告锁清理、回滚和连续替换的复验命令见[十二月验收记录](december-acceptance.md)。实际安装结果、包摘要与对应提交见 [v0.6.5 发布说明](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.5)。

## 0.6.4 发布复验入口（2026-12-22）

[十二月验收记录](december-acceptance.md) 列出兼容性场景与复现命令。[发布说明](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.4) 记录本版 CI、包摘要和匿名安装复验。以下各节保留原版本及实测结果。

## 0.6.3 整改与双端发布对齐（2026-12-19）

- **版本整改范围**：面向 `v0.6.3` 正式发布，统一合并公开主干 `a773cd99`（EOCD 注释长度、语义版本 `replay_context_sha256`）与路径安全修复（完整 C0/DEL/C1 控制字符拦截、POSIX 字面反斜杠/根目录/禁止静默改名），接入十二月专项验收脚本（PR #6 合入 `62aa2ed`，四项 CI `50481814888` 全绿），并澄清仓内申报文档中的退出码（`15` 路径安全 vs `2` 非法清单）与工具链工作环境隔离/跨机重放原材料边界。工程复现矩阵见 [`december-acceptance.md`](december-acceptance.md)，发布后的 GitHub/Mooncakes 双端包摘要与匿名安装回执见 [GitHub Release v0.6.3](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.3) 发布说明及主干终验补录。

## 0.6.2 公开复核与主干基线对齐（2026-12-19）

- **公开已发布包核验**：[GitHub v0.6.2](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.2)（提交 `03482cf5df4b258b121f8f66dd2f29e8cec23c60`）官方附件 `spring1219-moonpacktrace-0.6.2.zip` SHA-256 为 `29b6974783b3a91fa2f8d6c39cf2a06d3cf589adb6935d0c002308b3c37178bc`；[Mooncakes 0.6.2 ZIP](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.2.zip) 实测公开下载 SHA-256 为 `8b842f9d41a38c7fa2811d79b1c74202ba72318e042af14cd1ba84ff37b2a6c5`（外层 ZIP 封装不同）。**两包所含全部 48 个文件路径与字节内容逐项一致，且与 `git 03482cf` 源码树零缺失、零字节差异**。
- **匿名独立消费与安装复验（第 8 项）**：在未登录（`moon whoami` 返回 `Not logged in`）的全新隔离 `HOME` 与 `MOON_HOME` 中，执行 `moon add spring1219/moonpacktrace@0.6.2` 拉取缓存 ZIP（同 SHA `8b842f9d…a6c5`），独立下游导入 `spring1219/moonpacktrace/core` 在 `wasm-gc`、`native`、`js` 三后端运行 `--deny-warn` SHA-256 断言全部通过（各 1/1）；执行 `moon install spring1219/moonpacktrace/cmd/moonpacktrace@0.6.2` 安装 CLI 后输出 `moonpacktrace 0.6.2`。
- **已发布 `0.6.2` 与公开主干 `a773cd99` 的差异**：48 个分发文件中有 5 个发生变化（`README.md`、`examples/github-action/release-pack-gate.yml`、`src/core/{archive,core_wbtest,report}.mbt`），整个 Git diff 另有 `.agent/STATE.md` 与 `docs/05-handoff.md` 共 7 个文件；其中已发布的 `0.6.2` 分发包内工作流模板仍固定早期提交 `bd92716e`，而主干 `a773cd99` 已改为固定 `03482cf`。
- **公开主干 `a773cd99` 隔离审计**：Linux（`moon 0.1.20261126`）干净检出 `a773cd99` 通过 `tests/template_audit.py`（实测构建 `03482cf` 并确认三目标 `healthy=0` / `missing=20` / `unimported=2`）、`moon package` + `tests/distribution_audit.py`（48 文件与门禁包一致、手动自适应双目标恢复与撤回通过）、`tests/registry_audit.py`（5/5）及 `tests/release_audit.py`（含 34/34 离线 CLI 回归与历史 native 重放）。两平台基线核心各 42/42（Wasm GC/JS）、Native 75/75；Linux 复现最早申报三套 `ddmin`，Windows 复现其中 Typst。另有本地验收候选修复（`da3e5ff`，POSIX 路径边界与 C0/DEL/C1 控制字符拦截）及批量离线重放待汇总复验，暂未发布。

## 0.6.1 发布复核

[GitHub v0.6.1](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.1) 对应 `ae6f95c`，[四项 CI](https://github.com/spring1219/moonpacktrace/actions/runs/49282930325) 均通过。[Mooncakes 源码 ZIP](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.1.zip) 的 SHA-256 为 `8a86445d276d6589da52f83c282234ebbc476b1d11687974277ad514cc1c2e78`。44 个文件与对应源码逐项相符。独立下游导入 core 后，在 wasm-gc、native 和 js 上通过 SHA-256 断言。解压该版本后请使用一键演示，手动演示需要的完整源树可从标签检出。

## 0.6.0 发布后补录

北京时间 2026-12-14 19:18，[spring1219/moonpacktrace@0.6.0](https://mooncakes.io/docs/spring1219/moonpacktrace) 已公开发布。第 8 项已通过，下方保留发布前的审查快照。[源码 a2ef00f](https://github.com/spring1219/moonpacktrace/commit/a2ef00f) 的[四项 CI](https://github.com/spring1219/moonpacktrace/actions/runs/49269903348)全部通过。

独立 HOME 与 MOON_HOME 下确认未登录。通过 moon add 指定 0.6.0 后，导入 core 的 SHA-256 断言在 wasm-gc、native、js 均通过。下载 ZIP 与发布前 SHA-256 一致，为 `1fe4b826159836b39a083f68c70d6f0e5db4c5cc446aa87436e029a0fbdcfcc7`。

```bash
moon install spring1219/moonpacktrace/cmd/moonpacktrace@0.6.0
moonpacktrace --version
# moonpacktrace 0.6.0
```

## 发布前记录

2026 年 12 月 14 日（北京时间） · [受审源码 8122de4](https://github.com/spring1219/moonpacktrace/tree/8122de4c318a3773ddabd4f7aa3a40149ebc0976) · [四项 CI](https://github.com/spring1219/moonpacktrace/actions/runs/48996012933)

**历史结论（0.6.0 发布前）**　当时整改分支满足八项，第 8 项未满足。后续已完成 Mooncakes 发布及安装复验，见[最终验收清单](../checklists/acceptance.md)。 本次审查未发布新版本。公开仓库默认分支 `main` 位于 `d37158d`，声明 0.5.0，落后受审提交 32 个提交。评审从默认入口下载时会遗漏整改和首次安装指引。以下结论限定在受审提交。

| 条件 | 结论 | 可核查的证据 |
| --- | --- | --- |
| 1. MoonBit 与编译器 | 通过 | `src` 下 26 个 .mbt 文件、3 个包清单。Linux 与 Windows 的 moonc 为 1.0.0-rc2，高于 rc1。Python 和 Node 用于验收、示例及外部工具调用。 |
| 2. 公开 GitHub 与历史 | 通过 | GitHub API 返回 public。受审版本可追溯 70 个提交，含独立修复、测试和交接记录。 |
| 3. 源码与功能 | 通过 | [核心](../src/core)负责归档、差集、搜索和报告，[运行器](../src/runner)负责打包、隔离消费和重放，[CLI](../src/cmd/moonpacktrace)负责参数与结果。三后端演示覆盖 diff、diagnose、check-pack、replay。 |
| 4. README 可复现 | 通过 | [README](../README.md)包括目标、首次索引、系统依赖、构建安装、示例、退出码和可信执行边界。独立用户目录已完成构建。 |
| 5. CI | 通过 | [工作流](../.github/workflows/ci.yml)覆盖严格检查、测试、Release 构建、分发 ZIP 重建、模板实跑和跨机重放。触发范围为 main 与 validation/** 推送、面向 main 的 PR。 |
| 6. 可运行示例 | 通过 | [三后端演示](../examples/cross-target-demo/demo.mjs)在仓库和分发 ZIP 内都通过。真实模板健康、缺件、未导入三种结果分别为 0、20、2。 |
| 7. 核心测试 | 通过，保留稳定性观察 | Windows、Ubuntu 各有 Wasm GC 34/34 和 Native 65/65，Native 含核心测试。[跨机重放](https://github.com/spring1219/moonpacktrace/actions/runs/48996012933/job/150702760078)通过。另有九个真实生态样本及 24 组受控删件恢复与重放。 |
| 8. Mooncakes 公开发布 | **未通过** | 全新文件索引未见目标模块。API 搜索无精确结果，空模块运行 `moon add spring1219/moonpacktrace` 返回模块不存在或无权访问。当前环境 `moon publish --dry-run` 提示需先登录。 |
| 9. OSI 许可证 | 通过源码核查 | [Apache-2.0](../LICENSE) 在 [OSI 名录](https://opensource.org/license/apache-2-0)内，与 moon.mod 和 GitHub 识别结果一致。两项直接依赖的清单和随包 LICENSE 均为 Apache-2.0。[调研记录](01-research.md)列明参考来源与复用策略。未发现需另行补署名的移植代码，未做逐行版权鉴定。 |

## 复现受审版本

在已安装 Git、MoonBit、系统 C 工具链及 Node.js 22 以上的 Linux 主机运行。

```bash
git clone https://github.com/spring1219/moonpacktrace.git
cd moonpacktrace
git switch --detach 8122de4c318a3773ddabd4f7aa3a40149ebc0976
export MOON_REGISTRY_API=1
moon update
moon check --target native --deny-warn
moon test src/core --target wasm-gc --deny-warn
moon test --target native --deny-warn
moon build src/cmd/moonpacktrace --target native --release --deny-warn
node examples/cross-target-demo/demo.mjs
```

[分发验收](https://github.com/spring1219/moonpacktrace/actions/runs/48996012933/job/150701263159)使用解压后重新构建的 CLI，让下游在三个后端导入本项目 core 并检验 SHA-256。直接包、门禁包的 71 个文件一致。独立下载[构建产物](https://github.com/spring1219/moonpacktrace/actions/runs/48996012933/artifacts/16626430653)后复核外层摘要和内层 CRC，并逐文件匹配受审提交。内层 ZIP 的 SHA-256 为 `c0ce729de0a8036db65cfe02a34955148677799c8fb9e7640692b789a5679b8a`。CI 产物有保留期限。

一次本地分发包 Native 复测在用例 22 启动可执行脚本时报告 `Text file busy`。在同一解压目录连续单跑五次和重新运行全量 65 项均通过。未稳定复现，原因未明确，保留原测试和失败判定。

## 发布前的待办记录（0.6.0-dev 快照）

1. 明确交付版本并让评审可从 GitHub 默认入口找到它。当时开发版为 0.6.0-dev。后续发布已完成，见[最终验收清单](../checklists/acceptance.md)。
2. 由有权使用 spring1219 命名空间的维护者登录 Mooncakes，核对包名、版本、公开可见性和归档内容，通过发布预检后再执行获授权的发布。
3. 在无发布者凭据的新用户目录中，按公开的准确版本执行 `moon add spring1219/moonpacktrace@版本号`，新建下游导入 `spring1219/moonpacktrace/core` 并运行断言。保留公开模块页、版本、摘要与测试结果，随后再签收第 8 项。
