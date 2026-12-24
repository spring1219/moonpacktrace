# P2 技术方案 — MoonPackTrace

> 本文记录 P2 阶段设计。最终版的三目标支持、失败分类和门禁退出码请查阅 [README](../README.md) 与[验收清单](../checklists/acceptance.md)。

## 1. 包结构与职责边界

- `src/core`（纯逻辑包，零 OS/网络 IO，可在 `native` 与 `wasm-gc` 双后端运行单测）：
  - `sha256.mbt`：标准 FIPS 180-4 SHA-256 实现与十六进制编码。
  - `filter.mbt`：路径规范化、噪声目录过滤（`_build/`、`.mooncakes/`、`.git/` 等）与不安全路径校验（`..`、绝对路径、盘符、空字节）。
  - `archive.mbt`：基于 `bobzhang/zip` 读取 ZIP、计算 `Tree \ Zip` 缺失集与同路径 `content_drifted_paths` 漂移集、确定性排序重打包（严禁覆盖既有 ZIP 成员）。
  - `manifest.mbt`：解析 `moon.mod` 模块名、版本与 `import` 依赖列表，构造/改写注册表 `.index` JSONL 记录。
  - `ddmin.mbt`：确定性 delta-debugging 缩减算法，严格受 `budget` 限制，明确区分收敛完成与预算耗尽。
  - `diagnostic.mbt`：去除临时工作目录、`MOON_HOME` 与换行差异后的错误特征提取与撤回等价判定。
  - `report.mbt`：机器可读 `report.json` 序列化/反序列化与人类可读 `report.md` 渲染。
- `src/runner`（MoonBit Native 异步运行包，依赖 `moonbitlang/async` + `src/core`）：
  - `tree_scan.mbt`：递归扫描 `--tree`，利用 `@fs.kind(..., follow_symlink=false)` 与 `@fs.realpath` 拦截指向 `--tree` 外部的符号链接。
  - `registry.mbt`：进程内 `@http.Server` 绑定 `127.0.0.1:0`，提供目标包 `/user/<owner>/<mod>/<ver>.zip` 内存响应并精确计数 `target_zip_fetches`，非目标传递依赖按本地缓存优先、上游 HTTP 转发兜底。
  - `sandbox.mbt`：每轮创建全新隔离 `MOON_HOME`（含 `config.json` 与刷新 checksum 后的 `.index`）和干净 consumer 副本，执行 `--consumer-cmd`（替换 `{target}`），校验实际拉取到目标包且区分基础设施错误与用例失败。
  - `engine.mbt`：`diagnose` 全流程（原包基线 → 全量仅缺件回填 → ddmin 缩减 → 独立复跑 → 撤回重现原错）与 `replay` 独立复验（强校验原/补包 SHA-256）。
- `src/cmd/moonpacktrace`（Native CLI 入口）：
  - 子命令 `diagnose`、`replay`、`diff`、`--help`、`--version`。

## 2. 退出码约定
- `0`：全部指定目标均 `RECOVERED`（或 `replay` / `diff` 成功）
- `10`：`ORIGINAL_ALREADY_PASSES`
- `11`：`FULL_BACKFILL_FAILED`
- `12`：`BUDGET_EXHAUSTED`
- `13`：`FLAKY_ORACLE`
- `14`：`ROLLBACK_CHECK_FAILED`
- `15`：`UNSAFE_PATH_REJECTED`
- `2`：CLI 参数错误、摘要不符、基础设施错误或目标包未被实际消费
