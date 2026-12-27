# MoonPackTrace 0.6.0-dev 双平台验收

> 历史记录，结论仅适用于下文标注的版本或提交。本版请查阅[验收清单](../checklists/acceptance.md)和[复现指南](reproduce.md)。

2026-12-12 UTC · [候选提交 bbe57d46a677b1026a6178c2f6a102afe1a7a18e](https://github.com/spring1219/moonpacktrace/commit/bbe57d46a677b1026a6178c2f6a102afe1a7a18e) · [GitHub Actions 48945875668](https://github.com/spring1219/moonpacktrace/actions/runs/48945875668)

**验收通过。** 同一提交的 Windows、Ubuntu 和跨机重放 3 项工作均成功。结论只覆盖该候选、所列工具链和固定消费用例。公开版仍是 v0.5.0。扩测脚本来自本地提交 `b0c970a`，与验收提交的 `src/`、`moon.mod` 一致。

## 1. 同一提交的运行回执

| 任务 | 宿主及工具链 | 实测 |
| --- | --- | --- |
| [Windows](https://github.com/spring1219/moonpacktrace/actions/runs/48945875668/job/150541464128) | Windows Server 2025 10.0.26100，MSVC 14.52.37025 | Wasm GC 34/34，Native 65/65，Release 构建、三后端演示和导出通过 |
| [Linux](https://github.com/spring1219/moonpacktrace/actions/runs/48945875668/job/150541464372) | Ubuntu 26.04.1 LTS | Wasm GC 34/34，Native 65/65，Release 构建、三后端演示和分发包解压演示通过 |
| [Windows → Linux](https://github.com/spring1219/moonpacktrace/actions/runs/48945875668/job/150542722082) | 同一工作流中的独立 Ubuntu 作业 | 核对提交并用 Windows 生成的报告、原包与源文件离线重放，两项目标复验通过 |

两端均为 Moon 0.1.20261207、moonc v1.0.0-rc2、Node 22.23.5。Native 套件包含核心测试、较长输出路径、旧格式报告兼容和工作区隔离。两端演示都正确拦截缺件包（20），修复后的包返回 0。测试数量按后端分别列出。

Windows 产物已从 GitHub 独立下载并核对归档摘要和全部 24 个条目。使用该产物在本地 Debian 13 也成功重放。两次 Linux 重放均匹配消费端字节摘要，wasm-gc 找回 `range_wasm.mbt`，native 找回 `range_native.mbt`，各复验 2 次。JS 在原包上已经通过，重放时跳过。Windows 报告不记录 POSIX 执行位。

| 项目 | SHA-256 |
| --- | --- |
| Windows CLI | `c73206ca1c7b1d0b5945be61c1237510ea34db65950306de35f0764b554cb8a1` |
| Ubuntu CLI | `cf1597adc60376237493ac87bc894912b116a8ae92e18c9110d733225b290ce9` |
| [Windows 移交归档](https://github.com/spring1219/moonpacktrace/actions/runs/48945875668/artifacts/16603834938) | `ebe5c82669c5a3001f133c4be53867cadb0b06fefd50f23e8edc976c9fa43b2b` |
| Windows 原始报告 | `f075ba65bb8f6b1ffbd3d3f94731fc76e9bccc2374719e6894e1229f6a2f483e` |
| Windows 原始 ZIP | `23f25990101ad781c966e9810d3b8a31ede98bc165196726afe1cfe67b434970` |
| wasm-gc 补包 | `c014d4a4585375bd3d7fe9b604603ff1a484e426e837b1683976f6e7c3a5dcce` |
| native 补包 | `e0246828f4776b7d4344c98babe9f86ab5109ae08db293e9512d30f58c4d9ca4` |

在候选源码目录中执行以下命令。也可以从本次证据包解压 `windows-original.zip` 代替下载步骤。保留隐藏文件和原始换行符。

```bash
moon build src/cmd/moonpacktrace --target native --release --deny-warn
cli="$PWD/_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe"
inputs=$(mktemp -d)
gh run download 48945875668 -R spring1219/moonpacktrace \
  -n windows-replay-bbe57d46a677b1026a6178c2f6a102afe1a7a18e -D "$inputs"
cd "$inputs"
sha256sum packed.zip report.json
"$cli" replay --report report.json --zip packed.zip --tree library --consumer consumer --upstream offline
```

## 2. 真实发行包与受控删件

本地 Debian 13，Moon 0.1.20261207、Node 24.22.3。使用的 Release CLI SHA-256 为 `81432a1ab71fd3995b8e29eea6bce17e16cede01c2d883da16bd2d3b6159022d`。这组外部发行包仅在本地 Linux 运行。每个用例均在 wasm-gc、js、native 上运行，使用 adaptive 策略和两次复跑。脚本、版本与原包摘要见[复跑说明](../examples/ecosystem-audit/README.md)及[固定清单](../examples/ecosystem-audit/cases.json)。

| 模块 | 版本 | 受控删除的文件 | 结果 |
| --- | --- | --- | --- |
| moonbit-community/decimal | 0.1.0 | `src/parse.mbt` | 3/3 恢复并重放 |
| moonbit-community/flate | 0.11.0 | `checksum/crc32.mbt` | 3/3 恢复并重放 |
| moonbit-community/fuzzy_match | 0.2.6 | `src/fuzzy_match.mbt` | 3/3 恢复并重放 |
| moonbitlang/quickcheck | 0.15.2 | `src/driver.mbt` | 3/3 恢复并重放 |
| moonbitlang/regexp | 0.3.7 | `top.mbt` | 3/3 恢复并重放 |
| moonbit-community/toml | 0.5.2 | `parser.mbt` | 3/3 恢复并重放 |
| moonbitlang/x | 0.5.10 | `codec/base64/base64.mbt` | 3/3 恢复并重放 |
| bobzhang/zip | 0.1.5 | `archive_util.mbt` | 3/3 恢复并重放 |
| moonbit-community/ini | 0.2.3 | 无，原包编译负例 | 3/3 按预期返回 11 |

前八个包先通过 24 组原包消费，再在副本中只移除一件，逐文件核对剩余成员。24 组都只恢复了指定文件，通过撤回校验和搬迁重放。每组只有一个候选，这组实验不评估多候选搜索性能。INI 的原包与源树没有差异，三个后端均在 `ini_file.mbt` 中复现编译器错误 4139，没有误报恢复。九个包共记录 222 次诊断冷安装，不含重放。样本是有意挑选的固定用例，无法推算生态总体兼容率。

## 3. 独立的历史缺件

`moonbitlang/typst@0.1.2` 是额外的历史缺件样本。沿用[已有的对照树构造方式](adaptive-search.md)，用 0.1.3 的完整文件与 0.1.2 的清单重建对照树，核对共享文件和四个依赖的摘要。两项目标均执行一次搜索、八次冷安装，随后重放通过。原 ZIP SHA-256 为 `b80667e1dfd9539690b165da66c07d73e30866a7fb91cf6eeb774f110f6ed892`。

- wasm-gc 恢复 `typst_assets/fonts/fonts_wasm_gen.mbt`，补包 SHA-256 为 `195bdbace040d03cdef40f600ad49fc1b1a503395dbf85d13ca1bd9a2c72be12`。
- native 恢复 `typst_assets/fonts/fonts_gen.c`，补包 SHA-256 为 `e3a0d4c414d230f91fa2c7bcf39806b1aa0042e062f2b43d89a11fe0b85762b0`。

另外以当前 CLI 在 Debian 上离线重放了工具版本字段为 0.5.0 的既存 Typst 报告，两个后端的补包摘要与上述值一致。
