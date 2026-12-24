# 复验 MoonPackTrace v0.6.5

[九项验收清单](../checklists/acceptance.md) · [发布后复验](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.5) · [发布提交 CI](https://github.com/spring1219/moonpacktrace/actions/runs/51091339183) · [历史实验材料](evidence/README.md)

## 选择入口

| 目的 | 使用哪份材料 | 能得出什么结论 |
| --- | --- | --- |
| 检查最终验收代码 | 以下命令检出 `v0.6.5` 的完整仓库 | 可以构建、运行单测和专项脚本，核对演示退出码 |
| 检查用户收到的模块 | 下方两个渠道各自的 ZIP | 可以从包内源码重建并运行演示。模块没有 `tests/` 或 `docs/` |
| 复跑历史策略实验 | 主干 [CP07 输入和操作步骤](evidence/README.md)，配合标签构建的 CLI | 可重新执行 180 组输入和三种策略，单独比较新旧结果 |
| 核对历史跨机记录 | 主干 [CP08 报告清单](evidence/cp08-reports.csv) | 可核对 81 行记录及 65 份历史重放的分布。缺少原始工作目录，不能逐份重放 |

## 1. 检出并构建

需要 Git、MoonBit、C 工具链、Node.js 22+ 和 Python 3.10+。发布复验环境为 Moon 0.1.20261207、moonc 1.0.0-rc2。Windows 请在启用 MSVC x64 的开发者 PowerShell 中运行，选择可写的短路径。首次更新索引和下载依赖需要网络。演示、打包与诊断会执行项目或消费端命令，仅运行可信输入。

**按发布版本选择工具链。** 赛事最低要求为 moonc 1.0.0-rc1。2026-12-24 的[未固定工具链运行](https://github.com/spring1219/moonpacktrace/actions/runs/51593568661)自动安装了 rc3。Windows 和 Ubuntu 的 `--deny-warn` 在 [archive.mbt 第 227 行](https://github.com/spring1219/moonpacktrace/blob/v0.6.5/src/core/archive.mbt#L227)拦截 `pub_struct_all_private`（0102），发行模板的严格构建也受影响。主干 CI 现按发布环境指定 rc2，保留原有检查。标签内的历史工作流和独立使用的示例模板仍默认安装当时能取得的最新版本。

在新环境中，先设置以下变量之一，再在同一终端按 [MoonBit 官方安装说明](https://www.moonbitlang.com/download/)运行对应平台安装器。已有匹配版本可直接跳过。设置变量本身不会切换已安装的编译器。独立使用门禁模板时，也可在自己的工作流顶层 `env` 中设置同一变量。

- Bash 使用 `export MOONBIT_INSTALL_VERSION='1.0.0-rc2+ca74ebe6d'`。
- PowerShell 使用 `$env:MOONBIT_INSTALL_VERSION = '1.0.0-rc2+ca74ebe6d'`。

在空目录内执行。以下 Git 和 Moon 命令适用于 Bash 与 PowerShell。逐条检查退出码，非零时先排查再继续。

```sh
git clone --branch v0.6.5 --depth 1 https://github.com/spring1219/moonpacktrace.git mpt-065
cd mpt-065
git rev-parse HEAD
moon version --all
node --version
moon update
moon check --target native --deny-warn
moon build src/cmd/moonpacktrace --target native --release --deny-warn
```

`HEAD` 应为 `9ec3a4e86c9b557bda47c61819d063fb2929e7fc`。若网络受限，可使用已有的可信依赖缓存。下面的 `.exe` 是 Moon Native 产物文件名，Linux 也保留此后缀。

## 2. 先看一次真实故障

```sh
./_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe --version
node examples/cross-target-demo/demo.mjs
```

应显示 `moonpacktrace 0.6.5`。演示先找出两个漏件，JS 原包通过，Native 与 Wasm GC 各需恢复不同文件。`check-pack` 对故障包返回 **20**，搬迁输入后重放成功。修复并重打后门禁才返回 **0**。这些是演示内部检查的退出码，演示脚本自身应以 0 结束。

## 3. 复查核心与专项

在同一仓库根目录运行。Windows 可将 `python3` 换成 `python` 或 `py -3`，不要启用 Python 的 `-O` 或 `PYTHONOPTIMIZE`。

```sh
moon test src/core --target wasm-gc --deny-warn
moon test src/core --target js --deny-warn
moon test --target native --deny-warn
python3 -B tests/december_paths.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
python3 -B tests/december_compat.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
python3 -B tests/december_acceptance.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
```

| 检查 | Windows 发布复验基准 |
| --- | --- |
| 核心与全仓 | Wasm GC、JS 各 46/46，Native 86/86。Native 含核心，不能相加 |
| 路径 | 拒收 64 个控制字符、接受 6 个合法名、核对 6 个清单和 1 个 ZIP 碰撞，共 77 项 |
| 兼容性 | 10 组，包含清单、编译归属、重复失败分类 |
| 独立场景 | 输出 `Verified target rows: 9`。同一修复产物摘要一致，预算耗尽和全补失败须按预期返回 |
| Windows 输出锁 | 可另执行 `moon test src/runner --target native --deny-warn -f "*publication*"`，4 项已计入 Native |

真实历史 Typst 用例会运行第三方代码。以下命令首次下载 6 份公开 ZIP 并校验固定摘要，随后离线诊断并重放。缓存目录可复用，复跑时去掉 `--fetch` 并换一个不存在的 `--out` 路径。预期 Wasm GC 和 Native 均恢复、撤回并重放成功。网络或摘要校验失败时不能计为通过。

```sh
python3 -B tests/december_typst.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe --fetch --cache ../mpt-cache --out ../mpt-typst
```

[CI 工作流](../.github/workflows/ci.yml)还检查发布模板、实际分发文件、注册表，以及将当次 Windows 报告连同输入交给相同提交的 Ubuntu 作业重放。发布前 Windows 本地审计有三项符号链接检查受权限限制，Linux CI 另跑审计。跨工具链若编译器错误正文改变，重放可能拒绝匹配。

## 4. 独立核对实发包

| 下载渠道 | ZIP 的 SHA-256 |
| --- | --- |
| [GitHub 模块附件](https://github.com/spring1219/moonpacktrace/releases/download/v0.6.5/spring1219-moonpacktrace-0.6.5.zip) | `e5ca84fbc2776516faa6b48219f60220e94f6c151df55642c38a54d60bf3bea2` |
| [Mooncakes 0.6.5](https://download.mooncakes.io/user/spring1219/moonpacktrace/0.6.5.zip) | `cf278f007fa44c68033d92ca5464e0df1d0257205fa2aa6bf89e498c4543a8a0` |

Linux 用 `sha256sum 文件名`，PowerShell 用 `Get-FileHash -Algorithm SHA256 文件名`。两个渠道分别打包，应各自匹配上表。解压后各有 48 个文件，逐文件内容与冻结标签一致。GitHub 自动生成的 Source code 包是完整仓库快照，不能用模块摘要校验。主干修订了 README 等文档，比较实发包时请选择标签。

将每份模块解压到独立空目录，在含 `moon.mod` 的目录运行第 1 节的 Moon 命令、第 2 节及第 3 节的 Moon 测试。安装命令和最小使用样例见 [README](../README.md)。
