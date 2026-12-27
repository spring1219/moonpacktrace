# 十二月赛 v0.4.0 验证记录

> 历史记录，结论仅适用于下文标注的版本或提交。本版请查阅[验收清单](../checklists/acceptance.md)和[复现指南](reproduce.md)。

以下为 Ubuntu 复验，Moon `0.1.20261126`，两种策略使用同一个原 ZIP、健康文件树和下游断言。每目标搜索预算为 40，冷装之外的 CLI 和编译耗时未纳入比较。

| 用例 | 目标 | `ddmin` 搜索 / 冷装 | `guided` 搜索 / 冷装 | 恢复结果 |
| --- | --- | ---: | ---: | --- |
| 真实 `moonbitlang/typst@0.1.2` | `wasm-gc` | 2 / 9 | 1 / 8 | `typst_assets/fonts/fonts_wasm_gen.mbt` |
| 真实 `moonbitlang/typst@0.1.2` | `native` | 1 / 8 | 1 / 8 | `typst_assets/fonts/fonts_gen.c` |
| 22 候选，含文本诱饵 | 两目标各自 | 8 / 15 | 6 / 13 | `jade.mbt`、`reed.mbt` |
| 22 个 `.mbt` 候选，`audit/frame` | 两目标各自 | 28 / 35 | 6 / 13 | 两件，均经复跑与撤回验证 |

同一用例与目标，两种策略得到相同的恢复文件与补包 SHA-256。Typst 两个目标的摘要仍为 `195bdbace040d03cdef40f600ad49fc1b1a503395dbf85d13ca1bd9a2c72be12` 和 `e3a0d4c414d230f91fa2c7bcf39806b1aa0042e062f2b43d89a11fe0b85762b0`。表中冷装次数只适用于这些输入。线索错误仍会影响有限预算内的探测顺序。

## 补审策略对照

同一台 Ubuntu 主机使用 Moon `0.1.20261126` 和相同 `wasm-gc` 消费断言。每个场景每种策略独立运行三次，交替执行顺序，`--repeat 1`。每个夹具的 22 个文件中只有两件会改变业务结果。误导场景用 `.moonignore` 给无关文件提供真实线索，消费断言只报告汇总值错误。

| 场景 | 每目标预算 | 策略 | 恢复且撤回复验通过 | 搜索中位数 | 冷装中位数 | 耗时中位数（秒） | 最高峰值 RSS（KiB） |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| 无提示 | 40 | `ddmin` | 3 / 3 | 20 | 24 | 2.293 | 41544 |
| 无提示 | 40 | `guided` | 3 / 3 | 20 | 24 | 2.274 | 41556 |
| 误导线索 | 40 | `ddmin` | 3 / 3 | 20 | 24 | 2.302 | 41544 |
| 误导线索 | 40 | `guided` | 3 / 3 | 27 | 31 | 2.957 | 41552 |
| 误导线索，低预算 | 23 | `ddmin` | 3 / 3 | 20 | 24 | 2.278 | 41552 |
| 误导线索，低预算 | 23 | `guided` | 0 / 3 | 23 | 25 | 2.373 | 41556 |
| 误导线索，极低预算 | 6 | `ddmin` | 0 / 3 | 6 | 8 | 0.770 | 41552 |
| 误导线索，极低预算 | 6 | `guided` | 0 / 3 | 6 | 8 | 0.766 | 41520 |

耗时从启动 CLI 到退出，内存取 GNU `time` 报告的三次峰值 RSS 最大值。这些数字只适用于上述夹具和主机。无提示时两种策略探测次数相同。误导线索下，引导多用 7 次冷装；预算 23 时仅字典序完成恢复。预算 6 时两种策略均返回 `12`。两策略都恢复时，补包摘要一致。

从仓库根目录构建 Release 后执行以下命令。历史测试使用 Python 3 和 GNU `time`。当前脚本也会测试 `adaptive`，缺少 GNU `time` 时仍可测量时间和冷装次数。见[自适应搜索实测](adaptive-search.md)。

```text
python3 examples/strategy-benchmark/benchmark.py _build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe
```

## Moonspec 真实发布归档

下载三个公开发行 ZIP。`0.3.0` 和 `0.3.1` 的 `src/cmd/main/moon.pkg` 均声明生成 `src/cmd/main/moon_mod_resource.mbt`，两个归档都缺少该文件。按各自发布包的 `moon.mod.json` 重新执行原 `:embed` 步骤，以相同版本的源码树运行 `diff`。工具在两个版本都识别到该路径，并给出 `pre_build_output` 和 `gitignore_match`。官方 `0.3.2` 已移除生成声明。[上游问题 #17](https://github.com/moonrockz/moonspec/issues/17) · [修复提交](https://github.com/moonrockz/moonspec/commit/9c31932269c7b772314c0a7a8266aa0e0fc00036)

| Mooncakes 归档 | SHA-256 |
| --- | --- |
| [0.3.0](https://download.mooncakes.io/user/moonrockz/moonspec/0.3.0.zip) | `94fd25e48336fdcb3fdff560728feb07a230436b0bdddbce14bc7fc65e1adb8e` |
| [0.3.1](https://download.mooncakes.io/user/moonrockz/moonspec/0.3.1.zip) | `596790706ba6e4344564c645a7f76e9f50b21215fc5a0d3686fa8f8053e69a45` |
| [0.3.2](https://download.mooncakes.io/user/moonrockz/moonspec/0.3.2.zip) | `96c14933816dea6d6f8a315d00571aab3b44ba8d5d9cbe9aacededa83f5a1423` |

在仓外解包获取相应版本的目录 `source-tree`，从上游同版本标签复制 `.gitignore`，然后运行：

```text
moon tool embed --text -i source-tree/moon.mod.json -o source-tree/src/cmd/main/moon_mod_resource.mbt --name moon_mod_json
moonpacktrace diff --zip moonspec-0.3.1.zip --tree source-tree --json
```

当时的注册表缺少 `moonbitlang/parser@0.1.16` 要求的 `moonbitlang/x@0.4.39`，独立下游 `moon check` 在依赖解析阶段中止。这一项实证确认为归档缺件与打包声明对照，历史消费故障以原问题报告为据。

## 第二个真实库的受控回填试验

以 Mooncakes 的 `bobzhang/zip@0.1.4` 发布包为健康输入，在仓外另制试验 ZIP，只删除 `archive_util.mbt`。独立下游调用公开 API 检查空归档。`wasm-gc` 和 `native` 两个目标都恢复同一文件，分别完成 7 次冷装，撤回和独立 `replay` 通过。这是故意删件的对照试验。发布包没有被修改或重新发布。[公开健康 ZIP](https://download.mooncakes.io/user/bobzhang/zip/0.1.4.zip)

## 0.5.0 候选的离线复验

沿用上文归档和固定下游，在 Linux（Moon 0.1.20261126）用 0.4.0 CLI 生成 schema 1.2 报告，再以候选 CLI 执行 `replay --upstream offline` 并指定已缓存的依赖。Typst 0.1.2 的真实发行 ZIP 与按前节方法删除条目的 bobzhang/zip 0.1.4 对照包，均在 Wasm GC、Native 重现原错、通过回填并重现撤回故障，消费树绑定与补包摘要一致。

对 Moonspec 0.3.0 和 0.3.1 进行了静态对照。两个版本的发行 ZIP 与对照树共有文件逐字节一致。重建的 `src/cmd/main/moon_mod_resource.mbt` 出现在缺件清单，配置线索分别定位到 `.gitignore:15` 和 `src/cmd/main/moon.pkg:18`。这两个样本的证据范围为归档内容和配置规则。
