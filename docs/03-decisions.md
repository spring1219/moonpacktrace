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

## ADR-003：一期仅回填缺失文件，二期提供可选 `--mode missing-or-drifted`
- **日期**：2026-12-06（2026-12-07 二期扩展）
- **决策**：默认 `missing-only` 模式严格保留原 ZIP 既有成员字节、不覆盖同路径漂移文件（仅在 `content_drifted_paths` 列示）；二期新增显式 `--mode missing-or-drifted` 允许替换同路径漂移文件，并在 `report.json` / `replay` 中显式区分 `recovered_files` 与 `replaced_drifted_files`。

## ADR-004：试验重打包统一采用 ZIP STORE（`File::stored_of_bytes`）与 `MOON_REGISTRY_API=0` 隔离
- **日期**：2026-12-07
- **背景**：真实 `moonbitlang/typst@0.1.2` 自动化诊断中，大文件（337KB 字体）经 `File::deflate_of_bytes` 重压会触发 `corrupt deflate stream`；且宿主存在 `MOON_REGISTRY_API=1` 时子进程向仅服务 ZIP 的回环端口请求 API 元数据。
- **决策**：`src/core/archive.mbt` 全量改用 `File::stored_of_bytes`（ZIP STORE）实现确定性无损重打，同时在 `src/runner/sandbox.mbt` 强制注入 `MOON_REGISTRY_API=0`、`NO_PROXY=127.0.0.1,localhost`、`no_proxy=127.0.0.1,localhost`，并将 `corrupt deflate stream` 归类为基础设施错误。


## ADR-005 — 配置建议与诊断证据使用同一报告

- 在现有 `packaging_clues` 中附上实读配置的 1-based 行号。后缀类线索使用 `null`。模块 include 没有匹配条目时，定位到 include 字段本身。
- 在 schema `1.2` 追加 `remediation_hints`。旧报告省略行号和建议时使用空值。重放继续依据包摘要、消费树绑定和实际试验校验，建议字段仅供阅读。
- 复用现有候选排序和报告序列化。Actions 注解参考官方工作流指令与 `actions/toolkit` 转义实现。[工作流指令](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands) · [转义实现](https://github.com/actions/toolkit/blob/main/packages/core/src/command.ts)

## ADR-006 — 可选的自适应缩减

- 保持原有两种搜索顺序，新增 `adaptive`。优先尝试错误直接提及的路径和声明，再在已通过的集合内按前缀二分。每次只接受实测通过的缩减，边界文件先保留，最后对剩余文件逐件尝试删除，删除成功后重新检查。
- 原包失败和全补通过是既有基线。所有新探测共用每目标预算和精确子集缓存。预算耗尽不能报告恢复。复跑使用最近通过的 ZIP，撤回验证与重放保持原样。
- 验收覆盖四文件全部确定性结果、错误线索、千文件稀疏集合、真实双缺件消费、预算和门禁。对比相同输入的冷装次数与补包摘要。
- 在 schema 1.2 上仅为新策略追加 `removal_checks`，按恢复文件和漂移替换文件的顺序引用已消费且失败的试验。重放仍独立校验摘要和消费结果，无需信任这些引用。

## ADR-007 — 连续边界与单件试验复用

- 在 16 件全部需要的离线用例中，原有二分缩减需要 64 次探测，默认预算 40 无法收敛。沿用 ADR-006 和 Picire 的补集思路，连续发现相邻边界时先尝试只撤销相邻的一个改动。若能撤销，立即回到二分，避免对大片无关文件做线性扫描。
- 只根据实测结果决定保留和撤销。最终单件检查继续复用同一集合的试验，验收覆盖密集与稀疏混合场景、非单调结果及严格预算。

## ADR-008 — 用冷构建产物验证依赖参与

- 直接 Moon 命令成功时，在下载、摘要和测试统计之外检查本轮后端的依赖编译接口。缺少证据时按基础设施错误停止。检查范围是模块及其子包，无法推断具体 API 的断言覆盖。用户自定义的诊断命令仍明确标记为未验证。
- 固定测试输入，拒绝更新快照、测试补丁与外置构建目录。保留合法的 target 子目录，交由 Moon 自身的打包规则取舍。回环注册表按轮记录非目标 ZIP 请求失败，避免把离线缺包送进补件搜索。

## ADR-009 — 让门禁证据对应同一份交付物

- 打包副本交给 Moon 选择可见文件。会被物化为普通目录的链接、复制时会改变名称的路径在打包前拒绝，并报告路径。只读差集和补件搜索继续排除噪声，允许用实际发布 ZIP 复现目录链接造成的缺件。
- 诊断启动和发布持锁时都比较原始归档与报告的实际路径。门禁只接受完整的目标列表，CI 再核对目标、进程结果与归档摘要。
- 格式 1.2 重放先核对历史证据并标出跳过的目标，再执行已恢复用例。旧格式缺少日志时保留实际复跑并给出提示。发布决定始终使用本次门禁的结果。
- 在正式标签更新前，示例工作流锁定已推送的完整源码提交号。仓库 CI 读取示例中的实际构建和门禁脚本，以三组真实消费结果检查该固定版本。

## ADR-010 — 中文文档阅读与分发范围

- Mooncakes 的 0.6.0 Markdown 原文件使用 UTF-8，响应未声明字符集。中文用户文档加 UTF-8 BOM，README 中的申报材料和验收记录指向固定提交的 GitHub 渲染页。
- 用根目录 `.moonignore` 仅分发清单、许可证、README、源码、三目标演示和工作流示例。CI 从仓库运行审计脚本，使用归档重建的 CLI，检查包内文档编码、链接和门禁包内容。

## ADR-011 — 发布门禁与定向诊断的测试范围

- 测试摘要与依赖接口只能分别证明有测试通过、依赖参与编译。同一文件中的无关测试仍可能被单独选中。门禁要求对独立消费模块运行全量测试。定向选择保留在诊断与重放中。原有的零测试和静默输出断言继续用同一份真实门禁 ZIP 验证，门禁本身增加打包前拒绝选择参数的断言。
- 格式 1.2 的恢复记录先核对全量候选、阶段和重复摘要，再按报告模式重建一次全量包并比对各目标摘要。搬迁须保留全量候选。重放不另行执行历史搜索，旧格式保持原有校验路径。
- 演示库保留完整源文件。忽略模板只在临时目录中启用，分发审计直接从 ZIP 读取输入执行 README 的手动诊断。
