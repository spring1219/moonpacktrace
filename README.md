# MoonPackTrace

[![CI](https://github.com/spring1219/moonpacktrace/actions/workflows/ci.yml/badge.svg)](https://github.com/spring1219/moonpacktrace/actions/workflows/ci.yml)

MoonPackTrace（仓库：[spring1219/moonpacktrace](https://github.com/spring1219/moonpacktrace)）是一个面向 MoonBit 库维护者的 **MoonBit Native** 独立发布前门禁、依赖消费漏件与漂移诊断工具，专门解决「源码本地构建正常，但发布 ZIP 作为依赖被下游安装消费却失败」的问题。

> **安全提醒（重要）**：`check-pack`、`diagnose` 与 `replay` 会在隔离的临时工作目录中执行消费端命令（`--consumer-cmd` 或报告中记录的 `consumer_cmd`）。`check-pack` 还会在临时源树副本中运行 `moon package` 及其构建命令。请使用可信的源树、消费端和报告。对于包含非标准 `moon` 命令或 Shell 操作符的外部报告，`replay` 默认拒绝自动执行，除非调用方在确认可信后显式传入 `--trust-report-cmd`。

## 0.6.7 更新

[GitHub Release v0.6.7](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.7) · [Mooncakes](https://mooncakes.io/docs/spring1219/moonpacktrace) · [最终验收清单](https://github.com/spring1219/moonpacktrace/blob/main/checklists/acceptance.md) · [公开复现指南](https://github.com/spring1219/moonpacktrace/blob/main/docs/reproduce.md)

- **清单兼容性**　`name` 与 `version` 可以用分号写在同一行，等号后也可以换行。诊断与门禁直接读取原始清单，无需先运行 `moon fmt`。依赖名和版本仍须通过校验。
- **多目标结果**　`diagnose` 返回 `10` 时，请查看 `report.json` 的 `targets`。例如 JS 原包已通过、Native 和 Wasm GC 补件后才通过，此时 `check-pack` 返回 `20` 并阻止发布。发布流水线只接受 `check-pack` 的 `0`。

### 继承自 0.6.6 及更早版本的修复

- **工具链**　支持 `moonc >= 1.0.0-rc3` 的严格检查，兼容旧版和新版的可执行包导入警告。CI 同时执行 `moon fmt --check`。
- **Windows 输出目录**　发布报告或回滚后，只清理本次备份。临时清理失败时会短暂重试，持续失败仍会报错。若旧版遗留 `.mpt-publish`，请先保留原目录并改用新的空目录。请勿删除可能仍由其他进程使用的锁。
- **依赖解析**　支持多段模块名、带构建元数据的版本号（如 `0.1.0+build.1`），以及未发布消费端省略自身版本号或使用单段名时的额外依赖。
- **编译证据**　只导入子模块时，门禁会指出父模块缺少编译证据并返回 `2`。请在消费端显式导入待验模块，并断言其 API。
- **失败复验**　同一全量回填包重复运行时，若失败签名变化，返回 `13`（`FLAKY_ORACLE`）。稳定失败仍返回 `11`。两种情况都会阻止放行。

## 核心能力

从早期版本升级时，请同步更新下文的工作流模板并重新执行完整门禁。安装后运行 `moonpacktrace --version` 应显示 `moonpacktrace 0.6.7`。


- **纯 MoonBit Native 主导**：CLI、ZIP 解析/差集/ZIP STORE 确定性重打（基于 `bobzhang/zip`）、纯 MoonBit SHA-256、安全路径过滤、只读打包规则线索（`packaging_clues`）、候选集缩减搜索、进程内回环 HTTP 注册表（基于 `moonbitlang/async`）、隔离消费编排、JSON/Markdown 报告与独立 `replay` 复验全部由 MoonBit 实现（零 Python / Shell 主控胶水）。
- **真实依赖语义**：每轮试验创建独立绝对路径 `MOON_HOME`、独立 `TEMP`/`TMP`/`TMPDIR` 与干净消费副本，强锁 `MOON_REGISTRY_API=0` 与 `NO_PROXY=127.0.0.1,localhost`，经 `127.0.0.1:0` 回环注册表真实下载目标 ZIP 并由 `moon` 工具链校验 SHA-256；支持传递依赖（同一诊断内只读索引快照与上游 ZIP 缓存，本地缓存优先、上游下载兜底）；显式计量目标包拉取次数，区分「基础设施/未实际消费目标包」与「用例失败」。
- **发布门禁**：`check-pack` 调用真实 `moon package`，用独立下游消费刚生成的 ZIP。全目标稳定通过返回 `0`。原包缺陷经恢复和撤回复验后仍阻止发布，返回 `20` 并保留可重放报告。
- **逐目标独立证据**：`check-pack` 支持 `wasm-gc`、`native` 和 `js`。`diagnose` 还支持 `--target wasm`。可重复使用 `--target` 或用逗号分隔，同一目标只能声明一次。列表中空白项、连续逗号、首尾逗号均会被拒绝。仅 `--target` 可重复传入。每个目标独立执行「原包稳定失败 → 全量回填通过 → 缩减搜索 → 独立复跑通过 → 撤回至原包重现去除临时路径后的同特征故障」。
- **只读打包规则线索（`packaging_clues`）**：对候选/恢复文件输出只读规则线索（旧清单 `include`、`exclude`、`source`，忽略规则、`moon.pkg` 的 `targets`、`pre-build`、`native-stub` 及目标后缀）。检测 `moon.work` 时显示警告，隔离试验禁用工作区依赖替换，配置规则提供 1-based `line`，后缀线索的 `line` 为 `null`。`remediation_hints` 列出可核查的打包配置与操作建议。
- **可选引导搜索**：`--strategy guided` 使用打包线索、目标和原始错误中出现的路径或符号来重排候选。默认 `ddmin` 沿用字典序。各策略均受同一预算及复跑、撤回校验约束。实测中误导线索会增加冷安装，预算较小时也可能让 `guided` 无法收敛。见[策略对照](https://github.com/spring1219/moonpacktrace/blob/main/docs/december-validation.md)。
- **自适应搜索**：在 `diagnose` 或 `check-pack` 加上 `--strategy adaptive`（`0.6.1` 及以上版本均已包含；早期 `v0.5.0` 不含此选项）。适用于大量候选中只有少数文件影响下游的情况。可在报告中逐件核对撤去某个改动后的失败记录。
- **双模式与诚实边界**：
  - 默认 `--mode missing-only` 仅回填缺失文件，同路径字节漂移仅记录于 `content_drifted_paths` 作为负对照绝不覆盖；可选 `--mode missing-or-drifted` 支持诊断并恢复 ZIP 内同路径字节过期的生成物（并在报告与 `replay` 中显式区分 `recovered_files` 与 `replaced_drifted_files`）；
  - 结论严格限定于固定下游用例与指定目标下经复验足够恢复的文件组，**不宣称全局最小解或上游代码根因**；
  - 0.6.7 拒绝 ZIP 中的同名条目、规范化后重名、经 Unicode 17.0 简单大小写折叠后同名的路径、全部 C0/DEL/C1 控制字符和带符号链接属性的条目。为使压缩包能在不同文件系统间搬迁，大小写碰撞在 Linux 上也会被拒绝。路径穿越、绝对路径、POSIX 路径规范化静默改名和源树或消费树中逃逸的符号链接均返回 `15`（`UNSAFE_PATH_REJECTED`）；非法 `moon.mod` 清单（如模块名、版本或依赖格式非法）在 `diagnose` 中明确拒收并返回 `2`（`diff` 仅比较文件差集，不校验清单语义）。
  - 预算耗尽、非确定性抖动或撤回未重现原错均明确返回非零失败状态，**严禁报 `RECOVERED`**。

## 安装与快速试用

先按 [MoonBit 官方下载指南](https://www.moonbitlang.com/download/) 安装工具链，用 `moon version --all` 核对版本。**十二月验收与本版均要求 `moonc` 版本不低于 `1.0.0-rc3`**（实测基准：`moon 0.1.20261218`、`moonc v1.0.0-rc3+59b6157b9`），见[复现指南](https://github.com/spring1219/moonpacktrace/blob/main/docs/reproduce.md)。构建 Native CLI 时 Linux 需要 C 编译器，Windows 请在已配置 MSVC 和 Windows SDK 的 x64 开发者终端运行。JS 和跨目标演示需要 Node.js 22 或更高版本。

首次使用请先运行 `moon update` 更新依赖索引。如果默认方式无法访问索引，可以按下文的构建步骤切换到 API 模式。

### 安装公开版或检出标签

使用 MoonBit 工具链安装 `spring1219/moonpacktrace@0.6.7`，或从 GitHub 检出对应标签 `v0.6.7` 构建。

```bash
# 直接安装公开 CLI（Mooncakes 0.6.7）
moon install spring1219/moonpacktrace/cmd/moonpacktrace@0.6.7
moonpacktrace --version

# 或下载 GitHub v0.6.7 源码自行构建
git clone --branch v0.6.7 --depth 1 https://github.com/spring1219/moonpacktrace.git
cd moonpacktrace
```

安装命令完成后若找不到 `moonpacktrace`，请将安装输出中显示的可执行文件目录加入当前终端的 PATH。

### 作为库使用

在空目录创建 `moon.mod`，写入下面两行。

```toml
name = "example/consumer"
version = "0.1.0"
```

在该目录运行 `moon add spring1219/moonpacktrace@0.6.7`。创建 `moon.pkg`，只在黑盒测试中导入核心包。

```moonbit
import { "spring1219/moonpacktrace/core" } for "test"
```

将下面的测试保存为 `paths_test.mbt`。

```moonbit
test "archive paths" {
  assert_true(@core.normalize_rel_path("pkg/./lib.mbt") == Ok("pkg/lib.mbt"))
  assert_true(@core.normalize_rel_path("../outside") is Err(_))
}
```

运行 `moon test --target wasm-gc --deny-warn`，预期 1 项通过。此例只调用纯逻辑包，无需构建 CLI。

## 构建与测试

以下命令从源码根目录运行。首次构建先更新依赖索引，以便解析 `bobzhang/zip` 和 `moonbitlang/async`。

```bash
# Bash。PowerShell 中先执行 $env:MOON_REGISTRY_API = '1'，再执行 moon update
export MOON_REGISTRY_API=1
moon update

# 纯逻辑包双后端测试
moon test src/core --target wasm-gc --deny-warn
moon test src/core --target js --deny-warn

# 全量 Native 检查、单测与端到端验收测试（含核心和运行器）
moon check --target native --deny-warn
moon test --target native --deny-warn

# 构建 Native Release 可执行文件
moon build src/cmd/moonpacktrace --target native --release --deny-warn
_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe --version
```

产物位于 `_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe`（Windows 与 Linux 均可用该路径或通过 `moon run --target native src/cmd/moonpacktrace -- ...` 调用）。

下文的 `moonpacktrace` 指该可执行文件。系统中若同时装有公开版，请用构建产物的完整路径运行，避免误用 PATH 中的版本。Linux 可执行 `install -Dm755 _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe "$HOME/.local/bin/moonpacktrace"`，再将 `$HOME/.local/bin` 加入 PATH 并用 `moonpacktrace --version` 核对。纯编译检查可用 `--consumer-cmd "moon check --target {target}"`。

**消费测试的依赖索引**　若库或下游另有注册表依赖，隔离试验需要文件索引。请在首次运行前执行 `MOON_REGISTRY_API=0 moon update`（PowerShell 中先设置 `$env:MOON_REGISTRY_API = '0'`）。未设置 `MOON_HOME` 时使用用户目录中的 `.moon`。以 `bobzhang/zip@0.1.4` 为例，检查 `$MOON_HOME/registry/index/user/bobzhang/zip.index`，或用 `--upstream-cache` 指向包含该索引的注册表根目录。API 模式下载的 ZIP 不能代替索引。离线运行还需要 `cache/<作者>/<模块>/<版本>.zip`。打包阶段遵循宿主配置。

构建后运行 `node examples/cross-target-demo/demo.mjs`，可验证同一个 ZIP 在三个目标上的消费差异、诊断与发布门禁。示例不需要联网安装依赖。见[跨目标演示](examples/cross-target-demo/README.md)。

固定版本的公开发行包验证可使用[生态对照脚本](https://github.com/spring1219/moonpacktrace/blob/main/examples/ecosystem-audit/README.md)。它分别记录原包消费、单文件删件、恢复与搬迁重放，并保留一个编译兼容性负例。

比较三种缩减策略时，可在完整仓库中运行 [benchmark.py](https://github.com/spring1219/moonpacktrace/blob/main/examples/strategy-benchmark/benchmark.py)，将已构建的 CLI 路径作为第一个参数。

## CLI 用法

### 1. 只读差集、规则线索与安全预检（`diff`）

```bash
moonpacktrace diff --zip path/to/pkg.zip --tree path/to/source-tree --json
```

`diff --json` 与诊断报告使用相同的 `packaging_clues` 和 `remediation_hints` 结构。每条建议包含候选路径 `path`、建议类别 `action`、规则文件 `source_file`、行号 `line` 和建议说明 `suggestion`。`diff` 列出所有候选文件的建议。消费试验验证恢复后，诊断和门禁报告只列出恢复集中缺失或替换的文件；原包在所有目标均通过时，建议列表为空。还有失败目标且未验证恢复集时，报告列出候选线索供排查。恢复结论来自消费试验和撤回复验。

### 2. 独立依赖消费漏件 / 漂移诊断（`diagnose`）

```bash
moonpacktrace diagnose \
  --zip path/to/pkg.zip \
  --tree path/to/source-tree \
  --consumer path/to/consumer \
  --target wasm-gc \
  --target native \
  --mode missing-only \
  --consumer-cmd "moon run . --target {target}" \
  --budget 40 \
  --repeat 2 \
  --out path/to/report-dir
```

主要可选参数：
- `--mode <missing-only|missing-or-drifted>`：诊断模式（默认 `missing-only`；传入 `missing-or-drifted` 显式允许替换 ZIP 内同路径字节漂移文件）。
- `--consumer-cmd <cmd>`：消费端验证命令模板，`{target}` 会替换为当前目标（默认 `"moon test --target {target}"`）。直接调用 `moon run/test/check/build` 时须指定唯一的 `--target`，并与该轮声明目标一致。`--` 后的程序参数不参与判断。自定义脚本可用于诊断，报告标记 `target_verification: "unverified"`。
- 使用 `moon test` 时，消费端至少要运行并通过一项测试，并保留 Moon 的测试统计输出。未运行测试或静默模式隐藏统计会返回 `2`。若只验证编译，请使用 `moon check --target {target}` 或 `moon build --target {target}`。预览命令及 `run/test --build-only` 会提前返回 `2`。
- 本版本要求直接 Moon 命令使用本轮独立构建目录，拒绝 `--target-dir`、测试快照更新（`--update`、`-u`）和 `moon test --patch-file`。成功时还要在本轮后端的 `_build` 下找到目标依赖或其子包的 `.mi`。只下载模块、没有编译目标依赖会返回 `2`。若 Moon 更改产物布局导致无法确认，工具也会返回 `2`。
- `check-pack` 使用 `moon test` 时要求运行整个消费模块。使用 `--filter`、`--index`、`--doc-index`、`--package`、`--package-path`、对应短选项或指定测试路径，均在打包前返回 `2`。定向排查请用 `diagnose`。
- 编译证据只能说明目标模块参与构建。请在用例中直接调用并断言关键 API，定期用已知坏包检查断言会失败。报告的 `detail` 区分编译检查、程序运行和测试通过。离线缓存缺少依赖 ZIP 时报告具体路径并停止搜索。
- `--strategy <ddmin|guided|adaptive>`：默认 `ddmin` 按字典序缩减，`guided` 先按线索重排，`adaptive` 先试直接线索再二分缩减。
- `--budget <N>`：单目标搜索探测次数上限（默认 `40`）。
- `--repeat <K>`：基线与恢复集独立重复验证次数（默认 `2`）。
- `--upstream <url|offline>`：传递依赖上游注册表基地址（默认 `https://download.mooncakes.io`，传 `offline` 强制纯离线）。
- `--upstream-cache <dir>`：本地注册表缓存/索引根目录（默认自动探测 `$MOON_HOME/registry` 或 `~/.moon/registry`）。
- `--work-dir <dir>`：隔离试验工作根目录（默认系统临时目录，不可写时自动回退至 `<out>/.mpt_work`）。
- `--keep-work`：在 `diagnose` 和 `check-pack` 结束后保留临时工作目录，方便检查消费副本和构建产物。目录可能包含源码和依赖，排查结束后请自行清理。
- `--timeout-ms <ms>`：单次试验超时毫秒数（默认 `120000`）。`0.6.2` 及以上版本超时后立即强制终止直接启动的打包或消费进程，清理和报告写入另需时间。自定义脚本请自行管理其派生进程。
- `--github-annotations`：输出 GitHub Actions 的错误和警告注解，可用于 `diagnose` 与 `check-pack`。默认关闭。命令的退出码和报告仍按既有约定生成。

`diagnose` 与 `check-pack` 的 `--out` 和 `--work-dir` 都应放在源树和消费端之外。诊断要求源树清单的模块名、版本与 ZIP 一致。若输入 ZIP 与目标 `report.json` 或 `report.md` 指向同一文件，诊断拒绝写入。若输出目录含有 `packed.zip`，请为诊断指定另一个目录，工具会拒绝覆盖该批次的报告。两条命令都会暂存结果，并在替换文件时独占 `.mpt-publish` 目录。发布失败时会尝试恢复旧文件。并行任务建议各用独立输出目录，命令结束后再读取结果。若进程被强制终止，先检查该目录中是否留有待恢复的备份。

#### 试用自适应搜索

在仓库根目录或分发包解压目录运行。下面第一行使用源码构建产物。如果已通过 `moon install` 安装 CLI 且未在此目录构建，请把第一行的可执行文件路径替换为 `moonpacktrace`。输出目录放在示例源树之外。

```bash
_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe diagnose \
  --zip examples/cross-target-demo/omitted-ranges.zip \
  --tree examples/cross-target-demo/library \
  --consumer examples/cross-target-demo/consumer \
  --target wasm-gc,native --consumer-cmd "moon run . --target {target}" \
  --strategy adaptive --upstream offline --out _build/adaptive-demo
```

原包失败且全量回填通过后，先尝试报错路径或缺失符号所指向的文件。若线索不完整，剩余文件仍参与搜索。二分阶段在已通过的集合中寻找让结果由失败变为通过的边界，暂时保留边界文件，继续缩减其他文件。连续遇到相邻的边界文件时，先尝试撤销相邻一件，撤销成功后恢复二分。最终逐件尝试撤销，能撤销就缩小集合并重新检查。相同集合只在搜索中复用结果。预算不足返回 `12`，独立复跑和整包撤回仍需冷安装。

查看 `report.json` 中每个目标的 `removal_checks`。例如 `change: "add"` 表示少补该文件会失败，`"replace"` 表示恢复归档中的旧字节会失败。`trial_index` 从 0 开始，指向同一目标的 `trial_log`，可核对 ZIP 摘要、退出码和拉包次数。单件恢复直接引用撤回试验。重新读取报告并导出时，工具保留试验日志并据此重建逐件证据。未恢复目标的数组为空。证据仅适用于当前组合及下游用例，无法证明全局最小。若很多文件必须同时存在，逐件检查也可能耗尽预算。见[三策略实测](https://github.com/spring1219/moonpacktrace/blob/main/docs/adaptive-search.md)。

### 3. 发布前体检（`check-pack`）

```text
moonpacktrace check-pack --tree path/to/source-tree --consumer path/to/consumer --target wasm-gc,native,js --out path/to/gate
```

`check-pack` 在独立副本执行 `moon package`，使用真实发布包做冷安装。`--out` 和 `--work-dir` 放在源树及消费端目录之外。与 `diagnose` 一样可指定消费命令、模式、预算、复跑次数及上游缓存。打包遵循本机 MoonBit 配置，`--upstream` 和 `--upstream-cache` 用于隔离消费阶段。

- `check-pack` 遇到目录符号链接时会给出路径并退出 15，以免复制时将链接展开为真实子包。可将该目录改为实际源文件，或用 `diagnose` 检查已经生成的发布 ZIP。副本允许 Moon 处理 `node_modules`、`Thumbs.db` 和嵌套 `_build`，这些文件仍排除在诊断候选外。请用忽略规则排除不应分发的文件，发布时核对最终 ZIP 摘要。
- `<out>/packed.zip` 是 `moon package` 的原始产物，`report.json` 的 `original_zip_sha256` 记录对应摘要。
- JSON 的 `pack_status` 和 `pack_exit_code` 表示发布门禁结论。`PACK_VERIFIED`（`0`）要求所有目标经直接 Moon 命令验证、稳定通过、实际拉包并确认依赖参与编译。重复声明同一目标、消费命令中的 `--target` 缺失或重复、消费命令与声明目标不一致，以及无法验证目标的自定义脚本，均在打包前返回 `2`。`PACK_DEFECT_DIAGNOSED`（`20`）表示至少一个目标诊断出原包缺陷且所有失败目标都通过恢复与撤回验证。仍有目标失败时返回对应的现有错误码。
- `20` 对应的报告可直接交给 `replay`。补包仅用于验证，门禁保留原始 `packed.zip` 以便检查。

在虚拟机或限制子进程写盘的环境中，将 `--work-dir` 指向源树和消费端之外的可写目录。
同时把宿主进程的 `TEMP`、`TMP` 和 `TMPDIR` 指向可写且存在的临时目录，方便构建工具创建临时文件。
若系统临时目录与回退目录都无法创建，诊断错误会列出两处原因。

### GitHub Actions 接入

将[发布门禁工作流](examples/github-action/release-pack-gate.yml)复制到库仓库的 `.github/workflows/`。把 `CONSUMER_FIXTURE` 指向独立下游 MoonBit 模块，并在其中依赖本次打包的同名同版本库。按库支持的后端改 `CONSUMER_TARGETS`，按用例改消费命令。模板通过 `MOONPACKTRACE_REF` 固定经审计的 [v0.6.7 源码提交 68c93bb4](https://github.com/spring1219/moonpacktrace/commit/68c93bb416a145882cf43f658ec7df9113fa0429) 并在 CI 中校验完整提交号后构建工具。已复制的旧模板请同步更新构建和验证两个步骤。消费模块要在 `moon.pkg` 中实际导入库并断言关键 API。用忽略规则将下游样例排除在库的发布包之外。

工作流在仓库外创建新的消费和报告目录，逐项核对请求目标、报告目标、门禁退出码和 `packed.zip` 摘要。非零退出会使检查失败，已生成的报告仍会上传。发布时使用本次通过检查的同一份 ZIP。若另行打包，应再核对实际交付的文件。请仅对可信代码运行工作流。

本仓库在 Linux CI 通过 `python3 tests/template_audit.py` 读取模板并实际执行构建与门禁步骤（需要 Git、Bash、MoonBit、Node.js、Python 3 和 PyYAML）。健康、缺件和只声明依赖的用例分别预期退出 `0`、`20`、`2`。运行时 CLI 本身不需要 PyYAML。

### 4. 独立复验已保存报告（`replay`）

```bash
moonpacktrace replay --report path/to/report-dir/report.json --repeat 2
```

- `replay` 仅复验 `RECOVERED` 目标。含恢复目标时，JSON 顶层的 `replay_argv` 可作为独立参数数组使用，目标下的命令按本机 POSIX shell 或 Windows PowerShell 引用路径。重放会核对模块名、版本、模式及复跑次数。
- 从 `0.6.2-dev.2` 开始，新报告包含 `replay_context_sha256`。重放会核对原包摘要、目标顺序和状态、诊断模式、策略、预算、重复次数、记录的路径、命令、打包状态和试验阶段。搬迁时保留报告原件，通过 `--tree`、`--zip` 和 `--consumer` 指定新位置。摘要只检查一致性，不能证明报告来源。没有该字段的历史版本无法据此发现目标裁剪或预算改写。
- 旧版 native 报告重放仅对标准 Moon 命令做两项兼容检查。0.1 至 0.3 的三行 n2 缺失 C 源错误允许 Windows 扩展路径前缀和退出码 -1 与 255 的表示差异。0.4.0 的格式 1.1 允许编译错误前同一条工作区弃用警告出现一次或两次。两项均重新计算全文摘要。新诊断和格式 1.2 不使用这两项兼容规则。
- 比较失败指纹时，原样保留依赖弃用警告，按固定顺序排列启动阶段连续的 `Downloading owner/package@version` 行。依赖名、版本、次数与后续编译诊断都参与摘要。旧报告可依据可见的下载顺序复原比较，仍须匹配完整摘要。
- 从 `0.6.2-dev.4` 开始，标准 Moon 命令在 native 目标上报告导入主包的警告时，重放可识别消费端根目录的 Windows 扩展路径前缀。目录下的子路径、包名、错误号及完整错误正文仍须匹配。跨机重放建议使用相同的 Moon 和 moonc 版本，编译器升级引起的诊断变化可能导致重放失败。
- 对格式 1.2 的报告，重放前检查目标退出码、可选的打包汇总、恢复路径唯一性、原包失败、全量回填、搜索次数、复跑和撤回证据，并核对跳过的健康目标的基线。旧格式缺失日志时会提示。混合报告会标明 `partial replay`，即使重放成功也需查看原门禁退出码和每个跳过的目标。
- 0.6.2 及以上版本会核对格式与写入版本。格式 1.0 对应 0.1.0，格式 1.1 对应 0.2.0 至早期 0.4.0。两者均未绑定消费树，也不支持自适应搜索。早期 0.4.0 若把工作区弃用警告写入失败摘要，重放会在隔离进程中复现当时的环境。
- 对有日志的恢复目标，0.6.2 及以上版本会在启动消费端前核对全量回填清单、各轮搜索的候选子集和最终恢复集，从原包和源树重建全量包与每个搜索包，逐一比对 SHA-256。格式 1.2 的自适应报告要求每个目标保留 `removal_checks`，包括未恢复目标的空数组。重放按日志重新推导并逐项核对。搬迁时请保留所有原始回填候选及字节，包括最终恢复集之外的文件。缺件或记录矛盾时返回 `2`。
- 重放实际执行原包、恢复包和撤回试验。它不重新运行中间搜索命令，无法独立证明历史试验的退出码。报告没有数字签名，请核实来源并保存原件。
- 强校验输入 ZIP 的 `original_zip_sha256` 及重建补包的 `recovered_zip_sha256`，拒绝空恢复集及模式不一致报告（退出码 `2`）。
- 默认按报告记载读取输入，相对路径从调用目录解析。搬迁文件后可按需传 `--zip`、`--tree`、`--consumer` 覆盖对应路径。原 ZIP 和重建补包仍须匹配报告摘要，消费端仍须重现原故障并通过恢复与撤回验证。临时路径分隔符在 Windows 和 Linux 上统一。旧版 Windows 报告仍按完整输出摘要比对。
- 报告记录 `consumer_tree_sha256` 及相对路径、逐文件 SHA-256 与目录清单。快照排除 `_build`、`.mooncakes`、`.git` 等缓存和噪声。新 POSIX 报告也记录可执行文件清单。重放会核对报告实际记录的文件字节、目录和执行位；旧报告若未记录执行位，重放会注明。
- 消费树摘要变化时默认返回 `2`。显式传 `--allow-consumer-change` 会用变更后的用例重新验证原包失败、补包通过与撤回复现，输出 `REVALIDATION PASS` 和 `consumer_binding: changed`。旧报告仍可重放，并显示 `consumer_binding: unbound`。
- JS 消费端需要执行程序时，若 Moon 无法启动 Node.js，0.6.2 及以上版本返回基础设施错误 `2`。仅编译的 `moon check` 不要求启动 Node.js。
- 试验失败带实际退出码及简短错误摘要，隐藏运行时临时路径和已知输入根路径。
- 若报告含自定义非标准 `moon` 命令，需在确认报告可信后显式附加 `--trust-report-cmd`。

## 退出码约定

| 退出码 | 状态 | 含义 |
| :--- | :--- | :--- |
| `0` | `RECOVERED` / `PACK_VERIFIED` / `OK` | 诊断全部恢复、门禁原包全通过，或 `replay` / `diff` 通过 |
| `10` | `ORIGINAL_ALREADY_PASSES` | `diagnose` 至少一个目标原包通过，其余目标均为原包通过或 `RECOVERED`。请逐项查看 `targets`，不可据此放行 |
| `11` | `FULL_BACKFILL_FAILED` | 全量回填后仍未恢复（不武断宣称非漏件根因） |
| `12` | `BUDGET_EXHAUSTED` | 搜索试验预算耗尽，未完成收敛（不报成功） |
| `13` | `FLAKY_ORACLE` | 同一输入重复运行结果或签名不一致 |
| `14` | `ROLLBACK_CHECK_FAILED` | 撤回至原包后未能重现去除临时路径后的同特征故障 |
| `15` | `UNSAFE_PATH_REJECTED` | 输入归档或树中检测到穿越、控制字符、碰撞、规范化改名或逃逸符号链接等不安全路径 |
| `20` | `PACK_DEFECT_DIAGNOSED` | 门禁阻止发布，所有失败目标的原包缺陷已通过恢复与撤回验证 |
| `2` | `ERROR` / `INFRA_ERROR` | 参数或 `moon.mod` 清单非法、报告摘要不符、未信任自定义命令、基础设施故障或目标包未被实际消费 |

## 公开版文档与申报材料

本版验收入口为 [v0.6.7](https://github.com/spring1219/moonpacktrace/tree/v0.6.7)（兼容 `moonc >= 1.0.0-rc3`，Native 90/90、Wasm GC 与 JS 核心各 50/50）。旧版结果见对应标签和 Release。运行专项脚本请检出完整仓库，发布模块只含源码、许可证、使用说明、跨目标示例和工作流模板。

- [十二月验收记录](https://github.com/spring1219/moonpacktrace/blob/main/docs/december-acceptance.md) · [历次验收与发布记录](https://github.com/spring1219/moonpacktrace/blob/main/docs/acceptance-20261214.md)
- [黑客松十二月赛项目申报书（详版）](https://github.com/spring1219/moonpacktrace/blob/main/HACKATHON_PROPOSAL.md) · [飞书申报表对应版（8 栏目）](https://github.com/spring1219/moonpacktrace/blob/main/docs/moonpacktrace_%E9%A1%B9%E7%9B%AE%E7%94%B3%E6%8A%A5%E4%B9%A6.md)
- [策略对照与两个额外生态包试验](https://github.com/spring1219/moonpacktrace/blob/main/docs/december-validation.md)
- [历史实验材料](https://github.com/spring1219/moonpacktrace/blob/main/docs/evidence/README.md) · [项目复盘与历史结论](https://github.com/spring1219/moonpacktrace/blob/main/docs/06-retro.md) · [项目踩坑笔记](https://github.com/spring1219/moonpacktrace/blob/main/playbooks/troubleshooting.md)

## 许可证

本项目采用 [Apache-2.0](LICENSE) 开源许可证。归档路径比较用到 Unicode 17.0 简单大小写折叠数据，来源、摘要及 Unicode License v3 全文见 [path_case.mbt](src/core/path_case.mbt)。
