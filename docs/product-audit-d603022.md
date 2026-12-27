# MoonPackTrace 0.6.0-dev 成品审查

> 历史记录，结论仅适用于下文标注的版本或提交。本版请查阅[验收清单](../checklists/acceptance.md)和[复现指南](reproduce.md)。

2026-12-12 UTC · 受审提交 `d603022898dda39c69f2b3f7e4ca615e415cdc92` · Debian 13 x86_64 · Moon 0.1.20261207 · Node 24.22.3

**结论为暂缓正式发布。** 可以用来定位漏件、复现特定消费故障和辅助 CI。暂不建议把一次绿色门禁作为发布授权。最严重的反例中，同一棵树、同一用例、同一工具链，门禁放行，直接打出的包却无法导入。另有输入覆盖、目标漏验和模板版本落后共三项发布阻断。

## 判断口径与范围

按能否安全交付判断完成度。P1 会误放行或造成输入丢失，上线前必须关闭。P2 影响可用性和报告可信度，进入候选验收。P3 影响操作提示。每条均列明复现和关闭条件。既有任务和验收清单的完成记录保留，不能据此换算成产品完成百分比。

| 能力 | 判断 | 本次验证 |
| --- | --- | --- |
| 干净构建与交付 | 有条件通过 | 清空用户目录与索引后按 README 首次测试失败。补齐注册表准备步骤后，从源码和分发 ZIP 均能构建、运行 |
| 诊断与缩减 | 可试用 | 原包缺件恢复、撤回、漂移双模式、预算耗尽及迁移重放都有对照 |
| 发布门禁 | 阻断 | 目录链接改变包内容，空目标被忽略。发布模板还在使用缺少编译证据校验的旧版本 |
| 输入和结果保护 | 阻断 | 目录重叠检查及普通并发写入通过。输入 ZIP 与输出文件重名时可丢失原件 |
| 重放与审计 | 限定使用 | 重放可验证故障和恢复，不能证明整份历史报告自洽或所有目标均通过 |

以 `git archive d603022` 还原源码，复制工具链到单独的 `MOON_HOME`，使用空 HOME。运行时与[既有 Windows、Ubuntu 及跨机验收](validation-bbe57d4.md)的 `bbe57d4` 在 `src/` 和 `moon.mod` 上无差异。此次新增反例只在 Linux 实测。未重新触发 Windows CI，未发布。使用可信、临时构造的项目，未对不可信代码提供隔离保证，也未做断电、磁盘耗尽或所有 Moon 版本的兼容性测试。

## P1 发布阻断

### 1. 隔离打包展开目录链接，掩盖真实缺件

在演示库新建 `impl` 子包，并建立指向它的库内目录链接 `alias`。消费者固定导入 `demo/gauge/alias`，运行 JS 并断言结果为 42。普通目录和单文件链接对照均无此差异。已安装 CLI 和干净构建的 CLI 均复现。

| 对照 | 归档及消费结果 |
| --- | --- |
| 原目录执行 `moon package` | 打包成功，ZIP 无 `alias/api.mbt` 和 `alias/moon.pkg`。下游报 E4192，找不到导入 |
| 同树执行 `check-pack` | ZIP 多出这两个文件。两次原包消费都通过，返回 `PACK_VERIFIED / 0` |
| 用 `diagnose` 检查直接打出的 ZIP | 只补上述两件即可恢复，13 次冷安装，撤回重现原错。独立 `replay` 也通过 |

直接包 SHA-256 为 `68ac4c0927dda551dfbee61f1b8ff22f11671c67d3ab53aa1c60ce1ed43e1804`。门禁包为 `9488afcdec3d1629ea68f5294f38b5bf1ebdcd4df60dff9ba7a87412f22005fb`。依据是条目、字节和下游结果，摘要仅用于定位样本。若始终分发门禁生成的同一份 ZIP，这个反例中的用户可以正常导入。风险出现在随后从原目录另行打包时。

[扫描](../src/runner/tree_scan.mbt#L120)沿目录链接递归，[写副本](../src/runner/tree_scan.mbt#L260)将其物化为普通目录，[打包](../src/runner/pack_gate.mbt#L115)只看到副本。另一个对照中，直接包有 `node_modules/data.txt` 和 `Thumbs.db`，门禁包没有，JS 两边都能运行。该对照仅证明过滤会改变条目。

**关闭条件**　对无法保真复制的输入，在打包前明确拒绝并给出路径，或保留受支持的链接语义。为打包副本与候选差集分别定义过滤规则。原目录和副本按路径、内容以及实际消费结果做回归对照，覆盖目录链接、普通目录、文件链接与已过滤文件。Windows 无创建链接权限时也要有明确结果。

最小复现可在受审源码根目录运行，要求有 Bash、Moon、Node 及已构建的 CLI。完整回执见证据包的 `link.log` 和 `link-replay.log`。

```bash
set -eu
cli="$PWD/_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe"
d=$(mktemp -d)
cp -R examples/cross-target-demo/library "$d/lib"
cp -R examples/cross-target-demo/consumer "$d/consumer"
mkdir "$d/lib/impl"
touch "$d/lib/impl/moon.pkg"
echo 'pub fn reading() -> Int { 42 }' > "$d/lib/impl/api.mbt"
ln -s impl "$d/lib/alias"
printf 'import { "demo/gauge/alias" }\npkgtype(kind: "executable")\n' > "$d/consumer/moon.pkg"
sed 's/@gauge/@alias/g' examples/cross-target-demo/consumer/main.mbt > "$d/consumer/main.mbt"
(cd "$d/lib" && moon package --target-dir "$d/build")
args=(--tree "$d/lib" --consumer "$d/consumer" --target js --upstream offline
      --consumer-cmd 'moon run . --target {target}')
"$cli" check-pack "${args[@]}" --out "$d/gate"
"$cli" diagnose "${args[@]}" --zip "$d"/build/publish/*.zip --out "$d/direct"
"$cli" replay --report "$d/direct/report.json" --upstream offline
```

### 2. 输入 ZIP 被成功写出的报告覆盖

只在一次性副本中测试。把演示 ZIP 复制到空目录的 `report.json`，以该文件作 `--zip`，父目录作 `--out`，诊断 wasm-gc。工具按内容接受该归档，恢复退出 0，随后原 ZIP 被 JSON 取代。重放退出 2，原件摘要从 `65d850ce…` 变为 `93902218…`。正常的 `.zip` 命名未触发。触发条件较窄，但会损失用户原件。

[入口](../src/runner/engine.mbt#L656)先读取 ZIP，[目录检查](../src/runner/work_dirs.mbt#L97)只保护源树和消费目录，[发布逻辑](../src/runner/publication.mbt#L37)会替换同名普通文件。**关闭条件**　在启动试验前核对输入和所有输出的实际路径，写入锁内再核对。覆盖 JSON、Markdown、相对路径及目录别名，冲突时退出 2，输入摘要不变。见 `probe.log` 的 `collision`。

### 3. CI 传入空目标时，剩余目标可以单独放行

对自带缺件样本，`--target js,wasm-gc` 返回 20。把第二个值替换成空变量，`--target js --target ""` 和 `--target js,` 都只验证 JS，得到 0。单独空值和重复 JS 均正确返回 2。另测两个互相矛盾的 `--consumer-cmd`，最后一项覆盖前项。报告列出的 JS 结果准确，缺口在于错误配置被静默接受。

[命令行解析](../src/cmd/moonpacktrace/main.mbt#L273)略过空片段。**关闭条件**　拒绝空白项、首尾逗号、连续逗号、显式空参数和冲突的单值参数。给出参数名并在打包前返回 2。合法列表和重复传入不同目标仍可用。CI 同时核对请求目标集合和报告目标集合。见 `probe.log` 和 `additional.log`。

### 4. 对外模板仍会放行未导入库的下游测试

[发布工作流](../examples/github-action/release-pack-gate.yml#L19)固定 `v0.5.0`，README 已注明版本。用同一健康库和一个仅在清单声明依赖、只断言算术结果的消费端，在本地对照模板的三目标测试命令，追加离线参数。旧版全部放行并返回 0，开发版三个目标均报告缺少编译接口，返回 2。这是交付渠道问题，当前源码已有拦截。见 `template.log`。

**关闭条件**　正式推荐的模板固定到包含修复且通过验收的公开提交或标签，用模板实际执行健康、缺件和未导入三组用例。预期分别为 0、20、2。验收前明确提示旧版不具备这项检查，不引用尚不存在的版本。

## P2 候选验收

### 5. 有传递依赖时，缺少索引被误报为未消费

给演示库添加真实依赖 `bobzhang/zip@0.1.4`。宿主 API 模式可以打包，隔离消费使用相同的缓存 ZIP。仅含 ZIP 时，默认上游和离线模式均返回 2，主提示称消费者未使用目标库。报告的底层错误是 Moon 解析依赖图失败，找不到 `bobzhang/zip`。仅补入 `index/user/bobzhang/zip.index` 后，完全离线即可返回 0。三次门禁生成的包可在 `registry.log` 对应目录核对。

[准备索引](../src/runner/sandbox.mbt#L209)跳过缺失的索引，[错误分类](../src/runner/sandbox.mbt#L609)优先检查下载次数。**关闭条件**　区分依赖解析失败和未导入。若不支持在线补索引，应给出缺失模块、缓存位置与准备办法。用无索引、有索引缺 ZIP、完整缓存和真实未消费四组复测。仅执行 API 模式的 `moon update` 在本机没有生成隔离试验所需的文件索引。

### 6. 重放成功不能证明整份历史报告自洽

以一次真实的 20 报告为基础，每次只变更一组字段。将顶层改为 `PACK_VERIFIED / 0`、将已恢复目标的 `rollback_verified` 改为假、重复恢复路径、清空试验日志，四份报告均重放通过。重复目标、未知 schema、改模块名、在缺失模式中改用替换、移除消费摘要，五份均被拒绝。重放确实重新验证了故障和恢复，实验没有绕过 ZIP 摘要检查。

[解析器](../src/core/report.mbt#L585)校验部分字段和类型，[重放](../src/runner/replay.mbt#L77)以恢复目标为范围。另测混合报告，wasm-gc 恢复而 JS 全补失败，门禁为 11，重放为 0 并打印跳过 JS。这符合已公布的范围。**关闭条件**　区分重放与历史一致性校验。现行格式核对门禁汇总、状态、恢复路径唯一性和撤回证据。旧格式缺少历史日志时显式提示，保留兼容。混合报告醒目标明仅部分复验，发布流程始终读取门禁退出码。见 `probe.log`。

### 7. 全新工具链首次构建指引不完整

按 [README 构建段](../README.md#L26)直接运行第一个测试，依赖图无法解析 `bobzhang/zip` 与 `moonbitlang/async`。本机设置 `MOON_REGISTRY_API=1`，运行 `moon update` 后重新执行成功。见 `fresh.log`、`retry.log`。**关闭条件**　补齐首次安装、索引模式、编译器、Node 以及 CLI 路径说明，分别演练全新用户构建和带传递依赖的下游消费。两条路径独立验收。

## P3 操作说明

### 8. 内置帮助遗漏关键执行范围

[帮助文本](../src/cmd/moonpacktrace/main.mbt#L10)只提醒诊断和重放会执行命令，遗漏门禁还会运行打包和消费代码。退出码 0 的说明缺少 `PACK_VERIFIED`，重放缺少可用的 `--timeout-ms`。**关闭条件**　使内置帮助与 README 一致，加入帮助文本回归检查。只使用可信库、消费端和报告。

## 通过项与边界

- 格式、Native 严格检查、Wasm GC 核心 34/34、Native 65/65、Release 构建和三后端演示通过。Native 包含核心测试，不将两者相加。分发 ZIP 解压后重新执行 Native 65/65，重新构建 Release，再用解压后的演示与 CLI 跑通。见 `retry.log`、`dist.log`。
- 过期 JS 实现返回 41。默认仅补缺件时返回 11，显式漂移替换恢复并重放通过。预算 1 返回 12。重复目标、嵌套输出或工作目录、混写、零测试、只构建测试、目标不符、更新快照和 1 ms 打包超时均返回 2。中文、空格和单引号路径可重放。更改消费端字节默认拒绝，显式允许后重新验证通过。
- 同一错误实现跑完整测试返回 11，只执行编译或只筛选无关的算术测试都返回 0。这符合指定用例的范围。发布用例应调用关键 API，故意引入已知错误验证它能被拦下。
- 三批各四个并发进程写同一输出目录，批次结束后 JSON 摘要、ZIP、Markdown 和退出码均一致。后续打包语法错误退出 2 时保留上次绿色报告，符合回滚设计。每次 CI 使用独立目录且先检查进程结果。此测试没有证明读取过程原子性。
- Linux Release 的 `diff --json` 每档运行三次，固定随机数据，每件 4 KiB，ZIP STORE。128、2,048、8,192 件的耗时中位数分别为 17.5、203.9、1,277.7 ms。32 MiB 样本最大进程 RSS 约 97.5 MiB。每轮验证摘要和相同文件数。共享环境有并行负载，仅作容量参考，见 `scale.log`。
- 源码构建 CLI SHA-256 为 `bacc6eebefcea36c355e3c2fe8fcfb6746bf6d2cb9ed856f3dc57b5639b02a0b`。此次分发 ZIP 为 `c1f451fa9f3e082b1b4905558d3793f6621f192306a9a25c89bb69931770d415`。解压后重新构建的可执行文件摘要不同，本次只确认功能复现，未证明二进制逐字节可复现。

## 复审顺序

1. 先保护输入，恢复打包语义，拒绝残缺目标列表。以原始产物做下游验证，保存实际要分发的 ZIP 和摘要。
2. 补齐依赖索引诊断、报告一致性和全新安装文档。将本轮反例加入自动化回归。
3. 在同一新提交上重跑 Windows、Linux、跨机重放和分发包验收。用经过验证的公开版本复测模板，关闭四项 P1 后再作发布决定。
