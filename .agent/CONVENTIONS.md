# 项目特有约定 — moonpacktrace

- **分支约定**：一期开发固定在 `agy/mpt-01`，采用 Conventional Commits 连续小步提交。
- **依赖锁定**：仅依赖 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4`；核心 SHA-256 零依赖内置。
- **隔离原则**：每次试验使用独立临时 `MOON_HOME` 与干净消费副本，禁止污染宿主 `~/.moon` 或修改用户传入的 `--zip`/`--tree`/`--consumer`。
- **仓库卫生**：严禁提交私人路径、构建缓存、临时目录、测试产出或凭据。
