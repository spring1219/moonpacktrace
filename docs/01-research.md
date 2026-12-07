# P1 生态调研与复用决策 — MoonPackTrace

- **日期**：2026-12-06

## 1. 近邻与参考组件对比

| 候选项目 / 库 | 能力 | 许可 | 差异与复用判断 |
| :--- | :--- | :--- | :--- |
| `Hing7/moonreduce` | 通用文本 / JSON 的 delta debugging 缩减与 `replay` 复验工作流 | MIT / Apache-2.0 | 面向单文件文本/JSON，不理解 MoonBit ZIP 归档、回环注册表、checksum 更新与隔离消费；借鉴其 `replay` 独立复验与结构化报告思路。 |
| `moonrockz/moonbit-registry-tools` | 基于 Bun/TS 的 MoonBit 私有注册表镜像与服务工具 | MIT | 提供独立注册表服务，但不含漏件差集、ZIP 重打包、ddmin 缩减或撤回验真；验证了 `$MOON_HOME/config.json` 覆盖策略与 `/user/<owner>/<mod>/<ver>.zip` 路径规范。 |
| `moonbitlang/typst.mbt` (`scripts/ci/package_smoke.sh`) | 针对特定项目的发布包冒烟脚本（通过 `moon.work` + 前后 sha256 侧面抓 `pre-build`） | Apache-2.0 | 项目专用且需预先手写已知文件清单；证实了依赖不运行 `pre-build` 且需要跨 `native` + `wasm` 分别验证。 |
| `moonbitlang/async@0.22.10` | 官方 MoonBit Native 异步运行时（HTTP Server/Client、TCP、Process、FS、TaskGroup） | Apache-2.0 | **直接组合复用**：进程内回环注册表、上游传递依赖转发、异步子进程与跨平台文件操作。 |
| `bobzhang/zip@0.1.4` | 纯 MoonBit ZIP 解析与 DEFLATE/Stored 归档构建库 | Apache-2.0 | **直接组合复用**：零外部命令依赖的 ZIP 读取、差异比对与确定性重打包。 |

## 2. 复用策略结论
- 选择 **策略 C（组合库 + 自建核心诊断引擎）**：复用 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4`，内置零依赖纯 MoonBit SHA-256（避免 `moonbitlang/x@0.5.10` 的 `core/simd` 工具链版本耦合），在 MoonBit Native 下实现一体化依赖消费漏件诊断与复验引擎。
