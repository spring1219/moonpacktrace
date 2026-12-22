# P1 生态调研与复用决策 — MoonPackTrace

- **日期**：2026-12-06

## 1. 近邻与参考组件对比

| 候选项目 / 库 | 能力 | 许可 | 差异与复用判断 |
| :--- | :--- | :--- | :--- |
| `Hing7/moonreduce` | 通用文本 / JSON 的 delta debugging 缩减与 `replay` 复验工作流 | [Apache-2.0](https://github.com/Hing7/moonreduce) | 面向单文件文本/JSON，不理解 MoonBit ZIP 归档、回环注册表、checksum 更新与隔离消费；借鉴其 `replay` 独立复验与结构化报告思路。 |
| `moonrockz/moonbit-registry-tools` | 基于 Bun/TS 的 MoonBit 私有注册表镜像与服务工具 | [Apache-2.0](https://github.com/moonrockz/moonbit-registry-tools) | 提供独立注册表服务，但不含漏件差集、ZIP 重打包、ddmin 缩减或撤回验真；验证了 `$MOON_HOME/config.json` 覆盖策略与 `/user/<owner>/<mod>/<ver>.zip` 路径规范。 |
| `moonbitlang/typst.mbt` (`scripts/ci/package_smoke.sh`) | 针对特定项目的发布包冒烟脚本（通过 `moon.work` + 前后 sha256 侧面抓 `pre-build`） | Apache-2.0 | 项目专用且需预先手写已知文件清单；证实了依赖不运行 `pre-build` 且需要跨 `native` + `wasm` 分别验证。 |
| `moonbitlang/async@0.22.10` | 官方 MoonBit Native 异步运行时（HTTP Server/Client、TCP、Process、FS、TaskGroup） | Apache-2.0 | **直接组合复用**：进程内回环注册表、上游传递依赖转发、异步子进程与跨平台文件操作。 |
| `bobzhang/zip@0.1.4` | 纯 MoonBit ZIP 解析与 DEFLATE/Stored 归档构建库 | Apache-2.0 | **直接组合复用**：零外部命令依赖的 ZIP 读取、差异比对与确定性重打包。 |

2026-12-22 复核了对照项目上游仓库的许可证标识。MoonReduce 和 moonbit-registry-tools 用于比较流程和验证接口，当前分发包没有收录这两个项目的源码。

## 2. 复用策略结论
- 选择 **策略 C（组合库 + 自建核心诊断引擎）**：复用 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4`，内置零依赖纯 MoonBit SHA-256（避免 `moonbitlang/x@0.5.10` 的 `core/simd` 工具链版本耦合），在 MoonBit Native 下实现一体化依赖消费漏件诊断与复验引擎。

## 自适应缩减调研（2026-12-11）

- [Picire](https://github.com/renatahodovan/picire)（BSD-3-Clause）支持子集、补集与不同遍历顺序，适合对比探测代价。并行外部执行器不适用于当前单份试验注册表。
- [The Debugging Book 的 DeltaDebugger](https://github.com/uds-se/debuggingbook/blob/master/docs/code/DeltaDebugger.py)（代码 MIT）展示了按补集逐步缩减的做法，适合作为最终单件删除检查的参考。
- [Git bisect](https://git-scm.com/docs/git-bisect)（Git 为 GPL-2.0）以已知好坏端点二分定位变更。文件组合可能出现非单调结果，不能把边界外推为必需性结论。
- 选用策略 C，沿用现有 MoonBit 诊断解析、探测缓存和冷装引擎，只参考以上思路，不复制外部代码或引入运行时依赖。

## 2026-12-12 消费证据与发布目录复核

在 Moon 0.1.20261207 的隔离目录中比较同一模块的真实导入与仅声明依赖。两者都会下载 ZIP，`all_pkgs.json` 也会列出未参与编译的包。只在实际编译后能找到本轮后端、配置、命令目录下对应依赖的 `.mi`。复用 Moon 编译器产物和现有 async/fs 文件遍历，兼容子包。对照 `moon test --help` 确认 `-u` 和 `--update` 修改快照。直接 `moon package` 会收录合法的 `target/` 包和资源。

## 2026-12-12 跨平台与生态样本

- 复用仓库的三目标演示和 Windows 移交目录，GitHub Actions 的 upload-artifact 与 download-artifact 负责保留和搬迁同一运行的输入。用同一候选提交的工作流记录版本、CLI、原包和报告摘要。
- 读取 Mooncakes 注册表索引和发行包公开接口，按实际 API 编写固定断言。9 个样本的版本、归档摘要和消费代码见 `examples/ecosystem-audit/cases.json`。与既有策略基准一致，Python 标准库只用于构造对照和检查 CLI 结果，不进入主程序依赖。
- 将原包自身的编译兼容性偏差、主动删件、真实历史缺件分别计数，保留异常样本及退出码。

## DS-02 路径和诊断复用（2026-12-16）

- 沿用 P1 策略 C。现有 MoonBit Core 字符接口提供 ASCII 大小写转换。对压缩包内的非 ASCII 文件名，单靠这个转换漏掉希腊字母和带变音符号的拉丁字母。
- 采用 [Unicode 17.0 CaseFolding.txt](https://www.unicode.org/Public/17.0.0/ucd/CaseFolding.txt) 的 C、S 映射，共 1,512 项。用 209 个等差区间存储，不需要运行时下载。源摘要、Unicode License v3 与数据一同保留在 src/core/path_case.mbt。
- 完整折叠 F 会展开多字符，可能使不同长度的文件名相互冲突。宿主文件系统探测则会让同一份 ZIP 在不同主机得到不同结论。采用固定版本的简单折叠，保留原始条目，不承诺模拟每一版 NTFS 或进行 Unicode 规范化。
- 继续复用原有模块名校验、失败摘要和命令校验，缩小对下载日志的特殊处理范围。不添加外部解析器或改动包依赖。
