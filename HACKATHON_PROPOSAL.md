# MoonBit 2026 开发者黑客松（12月赛季）项目申报书

> **仓库地址**：https://github.com/spring1219/moonpacktrace
> **飞书申报表对应版**：[`docs/moonpacktrace_项目申报书.md`](docs/moonpacktrace_项目申报书.md) · **v0.6.6 最终验收清单**：[`checklists/acceptance.md`](checklists/acceptance.md)

[Mooncakes 0.6.6](https://mooncakes.io/docs/spring1219/moonpacktrace) · [GitHub v0.6.6](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6) · [十二月验收记录](docs/december-acceptance.md)

当前发布源码版本为 **0.6.6**。本版面向 12 月正式验收的 `moonc >= 1.0.0-rc3` 门槛完成最小适配（消除 `ZipPatcher` `[0102]` 严格警告、兼容 `rc3` `executable package` 警告、解除 CI 的 `rc2` 锁定并新增 `moon fmt --check`），继承 `0.6.5` 的 Windows 锁清理、多段模块兼容与编译归属修复。发布包摘要和安装复验记录见 [GitHub Release v0.6.6](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.6)。

```bash
moon install spring1219/moonpacktrace/cmd/moonpacktrace@0.6.6
moonpacktrace --version
```

---

### 1. 项目名称
**`MoonPackTrace` — 纯 MoonBit Native 依赖消费漏件与漂移诊断、隔离复验工具**

### 2. 参赛赛道
**新项目方向 — 开发者工具 / CLI 与包发布质量保障**

### 3. 项目定位、生态边界与净贡献

MoonBit 构建系统在安装注册表依赖时**不会执行依赖包的 `pre-build` 步骤**；而本地源码开发或以 `moon.work` 工作区成员消费时，`moon` 会自动触发 `pre-build` 补齐生成文件，极易掩盖发布包缺件问题（真实案例包括 `moonbitlang/typst@0.1.0–0.1.2` 漏打字体生成文件、`moonrockz/moonspec@0.3.0–0.3.1` 漏打生成路径等）。当报错仅指向未绑定符号（如 `Error [4021]`）且不泄露缺失文件名时，人工定位耗时且极易受宿主 `~/.moon` 缓存与跨目标差异误导。

截至 2026-12-07，MoonBit 公开生态中已有近邻工具的能力边界如下：

| 生态已有项目 / 方案 | 核心能力 | 明确边界（无法直接覆盖的需求） |
| :--- | :--- | :--- |
| **`Hing7/moonreduce`** | 通用文本 / JSON 的 delta debugging 缩减与 `replay` 复验工作流 | 面向单文件文本/JSON，不理解 MoonBit ZIP 归档结构、`moon.mod` 清单、注册表 `.index` SHA-256 校验、传递依赖与隔离 `MOON_HOME` 消费；用于包诊断需额外编写专用 ZIP/注册表/判定适配器脚本 |
| **`moonrockz/moonbit-registry-tools`** | 基于 Bun/TS 的 MoonBit 私有注册表镜像与服务工具 | 提供独立注册表服务，但不含归档差集、自动缩减定位、撤回等价校验、只读打包线索或漂移诊断 |
| **`typst.mbt` `scripts/ci/package_smoke.sh`** | 针对单一仓库的发布包冒烟脚本（工作区成员 + 前后 `sha256` diff） | 项目硬编码且须预先手写已知文件清单；只回答“有没有漏”，不自动定位未知漏件 |
| **按报错文本路径逐条补件** | 从编译器日志直接提取缺失文件名并回填 | 对 `fonts_gen.c missing` 类具名报错有效，但在**仅报未绑定符号（如 `wasm-gc` `Error [4021]`）**时无法命中任何缺失文件 |

**`MoonPackTrace` 的独立价值与净贡献（诚实边界）**：
- 我们实测**不宣称缩减算法或冷安装次数领先于 `MoonReduce` + 专用适配器拼装**（见第 4 节同预算实测对照）。
- **`MoonPackTrace` 的实质工程净贡献**在于以**纯 MoonBit Native 单一可执行工具**闭环封装了 MoonBit 依赖消费诊断全链路（零 Python/Shell 主控胶水、零用户自定义适配器）：
  1. **真实依赖语义与工具链工作环境隔离**：内置进程内 `127.0.0.1:0` 回环 HTTP 注册表（基于 `moonbitlang/async/http`），每轮创建独立绝对路径 `MOON_HOME`、独立 `TEMP`/`TMP`/`TMPDIR` 与干净消费副本（工具链与临时目录级隔离，继承宿主进程权限，非操作系统/容器级安全沙箱，请仅对可信输入运行），强锁 `MOON_REGISTRY_API=0` 与 `NO_PROXY`，按当轮 ZIP SHA-256 刷新 `.index` 并由 `moon` 工具链亲自做摘要强校验，支持传递依赖（本地缓存优先、上游转发兜底）并精确计量目标包拉取次数；
  2. **纯 MoonBit 确定性归档处理与安全防线**：基于 `bobzhang/zip` 以 ZIP STORE（`File::stored_of_bytes`）确定性重打包（规避大文件重压损坏），内置纯 MoonBit FIPS 180-4 SHA-256；严格拦截 ZIP 内 `../` 穿越、控制字符、规范化/大小写折叠重名碰撞（如 `src/x.mbt` vs `src/./x.mbt`）、非法模块名/版本/HTTP 路径以及源树逃逸符号链接；
  3. **逐目标独立证据链与诚实守卫**：显式支持 `--target wasm-gc`、`--target native`、`--target js` 逐目标运行「原包稳定失败 → 全量回填通过 → 按所选策略缩减 → 多次复跑通过 → 撤回至原包重现去除临时路径后的同特征故障」；结论严格限定于**固定下游用例与指定目标的充分恢复文件组**（不宣称全局最小或上游根因），预算耗尽、抖动、撤回失败、未消费目标包均返回明确非零状态；
  4. **线索与替换范围**：提供只读打包规则线索（`packaging_clues`：`.gitignore`/`.moonignore` 含 `!` 反转规则、`moon.pkg` `pre-build` 与 `native-stub` 声明、目标后缀提示）与可选同路径漂移替换模式（`--mode missing-or-drifted`，默认保持 `missing-only` 向后兼容）；
  5. **强校验可信 `replay` 复验**：读取 `report.json` 及对应的原包、源树与消费树（异机复验须携带上述原始输入并按需传 `--zip`/`--tree`/`--consumer`，不凭单独报告重搜），校验原包与重建补包 SHA-256、拒绝空恢复集伪成功，并对非标准 `moon` 命令或含 Shell 操作符的外部报告默认拒绝自动执行（需显式 `--trust-report-cmd`）。

---

### 4. 历史实验与独立三方案同预算对照

本节保留早期实验条件。复验当前版本请使用[公开复现指南](docs/reproduce.md)，其中 Typst 脚本按固定摘要获取依赖。

以下实证均在独立 Linux 环境（`moon 0.1.20261126`）由非代码实现方独立执行并复验（其中 `typst@0.1.2` 与 `audit/frame` 实测于公开基线 `0a058d6a` 叠加 `MOON_REGISTRY_API=0` 与 ZIP STORE 最小补丁，该两项修正已进入公开版 `v0.2.0`）：

#### 4.1 真实历史案例：`moonbitlang/typst@0.1.2` 双目标零提示自动定位与重放
- **输入条件**：原包 `moonbitlang/typst@0.1.2`（SHA-256 `b80667e1…d892`）；健康树由 `0.1.3` 实包还原 `0.1.2` 的 `moon.mod`（两版本其余共同条目逐字节相等）；离线依赖缓存含 4 个真实上游传递依赖（`moonbitlang/x@0.5.5`、`flate@0.8.5`、`pdflite@0.3.6`、`async@0.22.4`）；独立下游消费端断言加载 17 种字体且首个字体 337,132 字节；**全程未向工具传入任何缺件名**。
- **执行命令**：
  `moonpacktrace diagnose --target wasm-gc --target native --repeat 2 --budget 40 --consumer-cmd "moon run . --target {target}" --upstream offline ...`
- **实测结果**：
  - **`wasm-gc` 目标**：自动定位 **`typst_assets/fonts/fonts_wasm_gen.mbt`**（2 次搜索、9 次冷安装、补包 SHA `195bdbac…be12`、`rollback=true`），独立 `replay --repeat 2` **`PASS`**；
  - **`native` 目标**：自动定位 **`typst_assets/fonts/fonts_gen.c`**（1 次搜索、8 次冷安装、补包 SHA `e3a0d4c4…62b0`、`rollback=true`），独立 `replay --repeat 2` **`PASS`**。
- **工程意义**：同一发布包在 `wasm-gc` 与 `native` 下缺失的是**完全不同的目标专用文件**，单目标验证必然漏检另一目标；且实测直接暴露并修复了大文件（337KB）重压 `corrupt deflate stream` 缺陷。

#### 4.2 独立构造陌生样例三方案同预算对照（预算 40，`wasm-gc` & `native` 双目标）

| 测试样例（均含 22 候选 / 2 必需文件，仅报未绑定符号不泄露路径） | 报错路径逐条补齐 | `MoonReduce` + 专用本地仓/ZIP 适配器 | `MoonPackTrace`（零适配脚本、单命令） |
| :--- | :--- | :--- | :--- |
| **样例 1**（2 必需源码 + 20 文本干扰项，公开版 `0a058d6a`） | 两端各 1 次冷装，**0/2**（未点名任何文件） | 两端各 5 次搜索 / 11 次内部冷装（含首尾原包共 13 次），**2/2** 恢复 | 两端各 8 次搜索 / 15 次冷装，**2/2** 恢复，`rollback=true`，`replay` **PASS**，`budget=1` → 退出 `12` |
| **样例 2 `audit/frame`**（22 候选全 `.mbt`，有效件分散在第 4 / 17 位，二期修正版） | 两端均 **0/2** | 两端各 24 次搜索 / 32 次冷装（含首尾原包），**2/2** 恢复 | 两端各 28 次搜索 / 35 次冷装，**2/2** 恢复，`replay` **PASS**，`budget=1` → 退出 `12` |

> **实证边界说明**：上述两套陌生样例由协作团队 Linux 独立验证者构造，非外部社区盲测；`MoonPackTrace` 在搜索次数上不优于专用适配后的 `MoonReduce`，其优势在于免去用户编写和维护 ZIP/本地注册表/校验和/隔离缓存/撤回判定脚本的成本，并原生输出逐目标证据链与只读打包线索。

---

#### 4.3 `v0.4.0` 搜索对照与其他归档

`v0.4.0` 的默认搜索保留字典序，另提供以路径、未绑定符号和打包规则重排候选的 `guided`。同一预算下，`audit/frame` 两个目标的冷安装各从 35 降至 13，原 Typst 试验分别从 9 降至 8 和保持 8。相同输入和目标的恢复文件、补包摘要及撤回结论一致。 补审对照显示，无提示时两种策略同为 24 次冷安装，误导线索时 `guided` 从 24 增至 31 次。同一误导用例的搜索预算为 23 时，`ddmin` 三次均完成，`guided` 三次均耗尽。因此字典序仍为默认。另从 Mooncakes 真实归档复核 Moonspec 历史缺件，并在公开 `bobzhang/zip` 上做受控删件和独立复验。[完整对照记录](docs/december-validation.md)

### 5. v0.6.6 关键能力与负例验证

`v0.6.6` 基于 `moon 0.1.20261218` 与 **`moonc v1.0.0-rc3+59b6157b9`** 通过严格 `--deny-warn` 检查与全量测试（Native **87/87**、Wasm GC 和 JS 核心各 **47/47**；Native 包含核心用例，各后端不相加；历史 `v0.6.5` `rc2` 附件复验记录保留在 [Release v0.6.5](https://github.com/spring1219/moonpacktrace/releases/tag/v0.6.5)）。

| 验证对象 | 观察到的行为 | 复核材料 |
| --- | --- | --- |
| 真实打包 | JS 可消费故障包，Native 和 Wasm GC 各需恢复不同文件。诊断成立时门禁仍返回 20，修复重打后返回 0 | [三目标演示](examples/cross-target-demo/demo.mjs) |
| 漏件与漂移 | 九行独立场景覆盖三种搜索策略、预算耗尽、默认保留同名内容与显式替换。核对补包、撤回和重放 | [独立场景](tests/december_acceptance.py) |
| 路径与清单 | 77 项对照区分危险条目（15）和清单语义错误（诊断返回 2）。仅清单语义无效时 `diff` 仍按字节比较 | [路径对照](tests/december_paths.py) |
| 兼容性与失败分类 | 10 组检查覆盖多段模块、消费端清单、编译归属和重复失败分类。抖动、撤回不符或未消费目标包均不能算恢复成功 | [兼容性](tests/december_compat.py) · [执行器测试](src/runner/runner_wbtest.mbt) |
| 回滚与覆盖 | Windows 上连续 20 轮、每轮 16 次撤回与替换，未遗留锁。持续清理失败仍报错，陌生条目不会被递归删除 | [0.6.5 核验](docs/december-acceptance.md) |

[公开复现指南](docs/reproduce.md)列明命令、预期结果和平台限制。[历史实验材料](docs/evidence/README.md)将可重跑的 540 行策略对照与仅能查验清单的 65 份跨机重放分开记录。

---

### 6. 历史验收与源码复现

- **公开基线（`origin/main` @ `0a058d6a`，`v0.1.0`）**：GitHub Actions `ubuntu-latest` CI（[Run #47734538315](https://github.com/spring1219/moonpacktrace/actions/runs/47734538315)）一次全绿（19/19 通过 + Release CLI 构建）。
- **公开二期（`v0.2.0`，`origin/main` @ `aa229e10`）**：在宿主 `MOON_REGISTRY_API=1` 条件下，Linux WSL Native（`moon 0.1.20261126`）与 Windows Native（`moon 0.1.20261119`）双平台均通过 `--deny-warn` 严格检查、**24/24** 全量测试、`src/core` `wasm-gc` **12/12** 与 Release CLI 构建；开源许可为 **Apache-2.0**，仓库零私人路径与缓存残留。
- **公开第一轮（`v0.3.0`，`86b88501`）**：增加真实 `moon package` 的发布前门禁、JS 目标、原创跨目标演示、异地重放与 Linux/Windows CI 矩阵。门禁将恢复成功的原包判为不可发布（退出 `20`），可直接重放诊断报告。双平台独立验收和 GitHub Actions 矩阵均已通过。
- **历史版本（`v0.4.0`）**：增加跨 OS 完整诊断签名、可选引导搜索、只读上游缓存、工作区隔离和真实归档验证。补审完善发布门禁的实际目标校验及消费树摘要，换用例须显式再验证。
- **历史版本（`v0.5.0`，`42e80f0d`）**：补齐配置规则 1-based 行号与结构化 `remediation_hints`、六类声明词法线索、`--github-annotations` 与可复用 GitHub Actions 门禁工作流模板、POSIX 执行位快照绑定与 Windows 短工作路径加固。
- **公开已发布版（`v0.6.2`，`03482cf`，同步发布 GitHub 与 Mooncakes）**：补齐 `--strategy adaptive` 自适应搜索与 `removal_checks` 逐件撤销证据（详见 [`docs/adaptive-search.md`](docs/adaptive-search.md)）、Unicode 17.0 简单大小写折叠碰撞与符号链接拦截、`replay_context_sha256` 报告上下文绑定、全量回填包与中间搜索包重建摘要校验、门禁禁止过滤测试范围与目标依赖 `.mi` 编译实证、以及历史 native 跨机重放兼容（同版工具链 16 模块 65 份跨机重放全部通过）。
- **公开主干基线（`a773cd99`）与 `v0.6.3` 修订发布**：`a773cd99` 新增 ZIP EOCD 注释长度校验与语义版本 `replay_context_sha256` 校验；`v0.6.3` 进一步补齐完整 C0/DEL/C1 控制字符拦截、POSIX 字面反斜杠/根目录/禁止静默改名路径修复、三份十二月专项验收脚本（`tests/december_{acceptance,typst,paths}.py`）与文档口径澄清（双平台核心 Wasm GC/JS 各 44/44、Native 78/78，详细实测与发布回执见 [`docs/december-acceptance.md`](docs/december-acceptance.md)）。
- **`v0.6.4` 与 `v0.6.5`**　前者补齐注册表兼容和重复失败分类，后者修复 Windows 反复覆盖时的输出锁清理。最终结果见第 5 节。
- **演示**：构建 CLI 后执行 `node examples/cross-target-demo/demo.mjs`。JS 能消费原包，`wasm-gc` 与 `native` 各漏一个不同文件，修正打包后所有目标通过。
- **一键复现命令**：
  ```bash
  export MOON_REGISTRY_API=1
  moon update
  moon check --target native --deny-warn
  moon test src/core --target wasm-gc --deny-warn
  moon test src/core --target js --deny-warn
  moon test --target native --deny-warn
  moon build src/cmd/moonpacktrace --target native --release --deny-warn
  node examples/cross-target-demo/demo.mjs
  ```
