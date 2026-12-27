# 复验 MoonPackTrace v0.6.7

[九项验收清单](../checklists/acceptance.md) · [发布后复验](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.7) · [CI 运行记录](https://github.com/spring1219/moonpacktrace/actions) · [历史实验材料](evidence/README.md)

## 选择入口

| 目的 | 使用哪份材料 | 能得出什么结论 |
| --- | --- | --- |
| 检查最终验收代码 | 以下命令检出 `v0.6.7` 的完整仓库 | 可在 `moonc >= 1.0.0-rc3` 下零警告构建、运行单测和专项脚本，核对演示退出码 |
| 检查用户收到的模块 | 下方两个渠道各自的 ZIP | 可以从包内源码重建并运行演示。模块没有 `tests/` 或 `docs/` |
| 复跑历史策略实验 | 主干 [CP07 输入和操作步骤](evidence/README.md)，配合标签构建的 CLI | 可重新执行 180 组输入和三种策略，单独比较新旧结果 |
| 核对历史跨机记录 | 主干 [CP08 报告清单](evidence/cp08-reports.csv) | 可核对 81 行记录及 65 份历史重放的分布。缺少原始工作目录，不能逐份重放 |

## 1. 检出并构建

需要 Git、MoonBit（**`moonc` 版本不低于 `1.0.0-rc3`**，实测基准：`moon 0.1.20261218` / `moonc v1.0.0-rc3+59b6157b9`）、C 工具链、Node.js 22+ 和 Python 3.10+。Windows 请在启用 MSVC x64 的开发者 PowerShell 中运行，选择可写的短路径。首次更新索引和下载依赖需要网络。演示、打包与诊断会执行项目或消费端命令，仅运行可信输入。

在空目录内执行。以下 Git 和 Moon 命令适用于 Bash 与 PowerShell。逐条检查退出码，非零时先排查再继续。

```sh
git clone --branch v0.6.7 --depth 1 https://github.com/spring1219/moonpacktrace.git mpt-067
cd mpt-067
git rev-parse HEAD
moon version --all
node --version
moon update
moon fmt --check
moon check --target native --deny-warn
moon build src/cmd/moonpacktrace --target native --release --deny-warn
```

若网络受限，可使用已有的可信依赖缓存。下面的 `.exe` 是 Moon Native 产物文件名，Linux 也保留此后缀。

## 2. 先看一次真实故障

```sh
./_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe --version
node examples/cross-target-demo/demo.mjs
```

应显示 `moonpacktrace 0.6.7`。演示先找出两个漏件，JS 原包通过，Native 与 Wasm GC 各需恢复不同文件。此时 `diagnose` 返回 **10**，报告含两个 `RECOVERED` 和一个 `ORIGINAL_ALREADY_PASSES`。`check-pack` 对故障包返回 **20**，搬迁输入后重放成功。修复并重打后门禁才返回 **0**。这些是演示内部检查的退出码，演示脚本自身应以 0 结束。

## 3. 复查核心与专项

在同一仓库根目录运行。Windows 可将 `python3` 换成 `python` 或 `py -3`，不要启用 Python 的 `-O` 或 `PYTHONOPTIMIZE`。

```sh
moon test src/core --target wasm-gc --deny-warn
moon test src/core --target js --deny-warn
moon test --target native --deny-warn
python3 -B tests/december_paths.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
python3 -B tests/december_compat.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
python3 -B tests/december_acceptance.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
python3 -B tests/release_audit.py
```

| 检查 | `moonc v1.0.0-rc3` 复验基准 |
| --- | --- |
| 核心与全仓 | Wasm GC、JS 各 **50/50**，Native **90/90**（`--deny-warn` 零警告）。Native 含核心，不能相加 |
| 路径 | 拒收 64 个控制字符、接受 6 个合法名、核对 6 个清单和 1 个 ZIP 碰撞，共 77 项 |
| 兼容性 | 11 组，含同一行声明和等号换行的原始、格式化 JS 对照，以及编译归属、重复失败分类 |
| 独立场景 | 输出 `Verified target rows: 9`。同一修复产物摘要一致，预算耗尽和全补失败须按预期返回 |
| 发布与旧报告审计 | `tests/release_audit.py` 覆盖 34 项离线 CLI 回归、直接/门禁打包对比、POSIX 符号链接与 `legacy_native.py`（含 `rc3` `executable package` 警告兼容） |
| Windows 输出锁 | 可另执行 `moon test src/runner --target native --deny-warn -f "*publication*"`，4 项已计入 Native |

真实历史 Typst 用例会运行第三方代码。以下命令首次下载 6 份公开 ZIP 并校验固定摘要，随后离线诊断并重放。缓存目录可复用，复跑时去掉 `--fetch` 并换一个不存在的 `--out` 路径。预期 Wasm GC 和 Native 均恢复、撤回并重放成功。网络或摘要校验失败时不能计为通过。

```sh
python3 -B tests/december_typst.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe --fetch --cache ../mpt-cache --out ../mpt-typst
```

[CI 工作流](../.github/workflows/ci.yml)在最新 `moonc >= 1.0.0-rc3` 下运行格式化检查、严格检查与测试，并检查发布模板、实际分发文件、注册表，以及将当次 Windows 报告连同输入交给相同提交的 Ubuntu 作业重放。Windows 本地审计有三项符号链接检查受权限限制，Linux CI 另跑审计。跨工具链若编译器错误正文改变，重放可能拒绝匹配。

## 4. 独立核对实发包

`v0.6.7` 的 GitHub 模块附件（`spring1219-moonpacktrace-0.6.7.zip`）与 [Mooncakes 0.6.7](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.7.zip) 的最终 SHA-256 与匿名安装回执请核对 [GitHub Release v0.6.7](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.7)。两渠道分别打包，解压后各有 48 个文件，路径与逐文件字节应与 `v0.6.7` 标签完全一致。

将每份模块解压到独立空目录，在含 `moon.mod` 的目录运行第 1 节的 Moon 命令、第 2 节及第 3 节的 Moon 测试。安装命令和最小使用样例见 [README](../README.md)。历史 `v0.6.5`（`rc2` 发布版）的核对摘要保留在 [v0.6.5 Release](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.5)。
