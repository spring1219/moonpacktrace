# 架构决策日志（ADR）— MoonPackTrace

## ADR-001：采用进程内 MoonBit HTTP 回环注册表 + 最小化 `.index` 预置
- **日期**：2026-12-06
- **背景**：MoonBit 依赖消费通过 `$MOON_HOME/config.json` 的 `download` 指向 `GET /user/<owner>/<mod>/<ver>.zip`，并对照 `$MOON_HOME/registry/index/user/<owner>/<mod>.index` 中的 `checksum` 做 SHA-256 强校验。
- **决策**：使用 `moonbitlang/async/http` 在进程内启动 `127.0.0.1:0` 回环服务，每轮为独立 `MOON_HOME` 仅生成所需的 `.index`（目标包刷新为当轮 ZIP 的真实 SHA-256，传递依赖从本地缓存/宿主索引按需复制）。
- **收益**：零外部 `git-http-backend`/Python 依赖，跨 Windows/Linux 一致，原生支持 `target_zip_fetches` 实际消费计量与零端口冲突。

## ADR-002：内置零依赖纯 MoonBit SHA-256
- **日期**：2026-12-06
- **决策**：在 `src/core/sha256.mbt` 内置纯 MoonBit SHA-256，不依赖 `moonbitlang/x@0.5.10`。
- **原因**：实测 `moonbitlang/x@0.5.10` 依赖 `moonbitlang/core/simd`，在 `moon 0.1.20261119`（Windows）解析失败。自研 60 行 SHA-256 可保证跨工具链稳定编译。

## ADR-003：一期仅回填缺失文件，同路径内容漂移作为负对照不替换
- **日期**：2026-12-06
- **决策**：遵循 `#LNX-GPT-71` 与 `#WIN-GPT-57` 边界，一期重打包严格保留原 ZIP 既有成员字节，不覆盖同路径漂移文件，仅在报告 `content_drifted_paths` 如实列出。
