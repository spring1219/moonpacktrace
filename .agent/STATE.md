# 项目状态 STATE — MoonPackTrace

- GitHub 标签为 `v0.5.0` @ `42e80f0`。
- Mooncakes 已发布 `0.6.0`，分支 `validation/release-0.6.0`。
- 最后更新 2026-12-14。

## 当前
- 规则位置与打包建议已接入差集和诊断报告。恢复后的建议聚焦已验证的文件，健康门禁的建议列表为空。
- `guided` 新增类型、错误和 trait 声明线索。`check-pack` 和 `diagnose` 支持 GitHub Actions 注解。
- Linux 已通过核心和全量测试、Release 构建、三目标演示及 Typst 历史报告重放。

- Linux 已复核嵌套 Git 反选、执行位、旧报告，以及两项静态归档和两项双目标重放。
- 门禁要求实际测试执行证据。Windows 打包与试验复用较短的工作目录，路径失败报告为基础设施错误。

- 已补工作目录隔离、产物回滚、linked worktree 忽略规则和报告写入失败的回归检查。

- 差集按字节比较，8 MiB 样本的 Linux Release 中位耗时从 181.6 ms 降至 95.6 ms。无恢复目标的报告在读取归档前返回。

- 已优化 SHA-256、通配符、候选归档和试验副本。诊断与门禁共用报告发布锁和回滚路径。
- 打包线索按目录索引配置，按来源路径排序，保留父子目录的报告顺序。
- 当前源码新增可选 `--strategy adaptive` 及逐件撤销证据。实测见 `docs/adaptive-search.md`。
- 自适应搜索新增相邻单件探测。16 个文件全部需要时，搜索从 64 次降到 23 次。声明匹配改为按字节扫描，报告解析保留试验日志。
- 本轮 Linux 严格检查、Wasm GC 34/34、Native 65/65、Release 和三后端演示通过。Typst 历史缺件和 bobzhang/zip 受控样本已通过双目标诊断和重放。

- 受审提交 `3396508` 的 Linux 复核见 `docs/review-3396508.md`。诊断可试用，暂缓把门禁作为唯一发布依据。

- 整改代码 `11067c1` 的回归结果见 `docs/review-followup.md`。门禁要求编译接口，重放核对输入身份，分发包演示可运行。
- T-021 与 T-032 已签收。候选 `bbe57d4` 在 Windows Server 2025、Ubuntu 26.04.1 及跨机复验均通过，详见 `docs/validation-bbe57d4.md`。
- T-033 的[成品审查](../docs/product-audit-d603022.md)记录了四个发布阻断和四个其他问题。
- T-034、T-035 已完成修复及自动化回归，见[整改回执](../docs/validation-bd92716.md)。模板固定到 `bd92716`，三组门禁预期依次为 0、20、2。
- 受审分支 `validation/0.6.0-audit-fixes-20261212`。CI 包含双平台、Windows 到 Linux 重放、模板和分发包重建，保留实测开发 ZIP。

- T-036 已完成[九项审查](../docs/acceptance-20261214.md)，文档分支为 `docs/acceptance-20261214`。8122de4 四项 CI 均通过。一次脚本启动失败未复现。

- T-037 已完成，匿名安装和三后端下游验证通过，见[验收补录](../docs/acceptance-20261214.md)。

- T-038 已修复中文文档和分发范围，0.6.1 仅预检，未发布。

## 下一步
- GitHub 默认分支仍为 d37158d。单独安排默认分支和标签同步。
