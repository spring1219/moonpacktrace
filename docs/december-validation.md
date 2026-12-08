# 十二月赛 v0.4.0 验证记录

以下为 Ubuntu 复验，Moon `0.1.20261126`，两种策略使用同一个原 ZIP、健康文件树和下游断言。每目标搜索预算为 40，冷装之外的 CLI 和编译耗时未纳入比较。

| 用例 | 目标 | `ddmin` 搜索 / 冷装 | `guided` 搜索 / 冷装 | 恢复结果 |
| --- | --- | ---: | ---: | --- |
| 真实 `moonbitlang/typst@0.1.2` | `wasm-gc` | 2 / 9 | 1 / 8 | `typst_assets/fonts/fonts_wasm_gen.mbt` |
| 真实 `moonbitlang/typst@0.1.2` | `native` | 1 / 8 | 1 / 8 | `typst_assets/fonts/fonts_gen.c` |
| 22 候选，含文本诱饵 | 两目标各自 | 8 / 15 | 6 / 13 | `jade.mbt`、`reed.mbt` |
| 22 个 `.mbt` 候选，`audit/frame` | 两目标各自 | 28 / 35 | 6 / 13 | 两件，均经复跑与撤回验证 |

同一用例与目标，两种策略得到相同的恢复文件与补包 SHA-256。Typst 两个目标的摘要仍为 `195bdbace040d03cdef40f600ad49fc1b1a503395dbf85d13ca1bd9a2c72be12` 和 `e3a0d4c414d230f91fa2c7bcf39806b1aa0042e062f2b43d89a11fe0b85762b0`。表中冷装次数只适用于这些输入。线索错误仍会影响有限预算内的探测顺序。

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

当前注册表缺少 `moonbitlang/parser@0.1.16` 要求的 `moonbitlang/x@0.4.39`，独立下游 `moon check` 在依赖解析阶段中止。这一项实证确认为归档缺件与打包声明对照，历史消费故障以原问题报告为据。

## 第二个真实库的受控回填试验

以 Mooncakes 的 `bobzhang/zip@0.1.4` 发布包为健康输入，在仓外另制试验 ZIP，只删除 `archive_util.mbt`。独立下游调用公开 API 检查空归档。`wasm-gc` 和 `native` 两个目标都恢复同一文件，分别完成 7 次冷装，撤回和独立 `replay` 通过。这是故意删件的对照试验。发布包没有被修改或重新发布。[公开健康 ZIP](https://download.mooncakes.io/user/bobzhang/zip/0.1.4.zip)
