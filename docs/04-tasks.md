# 任务看板 — MoonPackTrace

- [T-001] ✅ 项目初始化、P0–P2 文档与依赖验证 —— `5efc3f4`
- [T-002] ✅ 实现 `src/core` 纯逻辑模块（SHA-256、路径安全过滤、ZIP 差集/不覆盖重打、manifest/index、ddmin、完整归一化错误签名、JSON/MD 报告）与 10 项单元测试（含边界专项回归） —— `moon test src/core` 双后端 10/10 通过
- [T-003] ✅ 实现 `src/runner` 树扫描（含符号链接逃逸拦截）、进程内回环注册表（含传递依赖缓存/转发与消费计数）与隔离执行沙箱（绝对 `MOON_HOME` + 独立 `TEMP`/`TMP`/`TMPDIR`） —— `349c779`
- [T-004] ✅ 实现 `diagnose` 全流程引擎、`replay` 独立复验（摘要强校验 + 非标准命令信任门控）与 CLI（`diagnose` / `replay` / `diff`） —— `2d5501a`
- [T-005] ✅ 构建并运行全量 9 项端到端一期验收矩阵（双漏件+诱饵、正常包、全补仍失败、漂移不替换、越界路径、预算/抖动/撤回异常、未消费目标包、传递依赖、双目标 `wasm-gc`+`native`） —— Windows Native & Linux WSL Native 均 19/19 通过
- [T-006] ✅ 独立自审、CLI 实包冒烟验证、完善 `README.md` / `playbooks/troubleshooting.md` / `checklists/acceptance.md` / `STATE.md` / `05-handoff.md`，并推送 `origin/main` @ `0a058d6a`（GitHub Actions Linux CI 绿灯）
- [T-007] ✅ `MPT-02` P0：`src/runner/sandbox.mbt` 强制隔离 `MOON_REGISTRY_API=0` / `NO_PROXY`，`src/core/archive.mbt` 切为 ZIP STORE（`File::stored_of_bytes`）解决大文件 `corrupt deflate stream`，新增 400KB 回归与 `acceptance 10`
- [T-008] ✅ `MPT-02` A1/A2：实现只读打包规则线索引擎（`src/core/clues.mbt`）与可选 `--mode missing-or-drifted` 漂移替换及 `replay` 联动，新增 `acceptance 11`/`12`（双平台 24/24 全绿）
- [T-009] ✅ `MPT-02` A3：按上月规范落盘 `HACKATHON_PROPOSAL.md` 与 `docs/moonpacktrace_项目申报书.md`（纳入 `typst@0.1.2` 与两套三方案对照实证），交付 `agy/mpt-02` 供 `WIN-GPT` 独审与终验

- [T-010] ✅ `MPT-03` 真实打包门禁与 JS 消费 —— 健康 `0`、已诊断缺陷 `20`，非法源树和打包失败 `2`，源树扫描前后逐字节一致。
- [T-011] ✅ `MPT-03` ZIP STORE 复用与重定位重放 —— 核心测试检查替换和撤回字节，恢复 Typst 原有补包摘要并复跑旧报告。
- [T-012] ✅ `MPT-03` 原创三目标演示、双平台 CI 配置和申报文档 —— Linux 本地全量与 CLI 演示，双平台独审和公开 CI 已通过。

- [T-013] ✅ `MPT-04` 跨 OS 签名与旧报告验证 —— 回归覆盖 Windows 风格完整摘要和尾部差异，保留原包及补包哈希守卫。
- [T-014] ✅ `MPT-04` 线索引导与隔离只读索引 —— 比较 Typst 和两组 22 候选，缓存跨独立试验复用，工作区成员覆盖关闭。
- [T-015] ✅ `MPT-04` 发布归档实证与边界 —— Moonspec 三份公开归档、受控删件的 `bobzhang/zip`、空/截断 ZIP、CRLF 漂移和符号链接环。

- [T-016] ✅ `MPT-05` 实际消费目标校验 —— 三命令共用目标解析；缺失、冲突、重复及误把程序参数当后端的反例被拒，三目标演示保留健康 `0` 与缺件 `20`。
- [T-017] ✅ `MPT-05` 消费树绑定与诊断摘要 —— 原字节搬迁匹配，显式换用例再验证，正常标记旧报告未绑定，并为试验失败提供退出码和脱敏输出。
- [T-018] ✅ `MPT-05` 策略补测 —— 无提示、误导线索和低预算，对比搜索、冷安装、耗时、峰值 RSS 及收敛率。

- [T-019] ✅ `MPT-06` 规则位置、结构化打包建议和声明线索 —— 核心测试覆盖 CRLF 行号、配置不同写法、无行号线索、旧报告和六类新增声明。
- [T-020] ✅ `MPT-06` GitHub Actions 注解、门禁示例与文档 —— 三目标演示验证默认输出、规则行号注解、诊断拦截和健康包通过。
- [T-021] 🔨 `MPT-06` 双平台独立复验和真实生态样本 —— 按候选提交核对工具链、包版本、归档摘要和可重跑命令。

- [T-022] ✅ `MPT-06` 补审整改 —— 门禁有诱饵时仍输出已恢复路径的注解，健康门禁无修复建议，重复目标和超范围整数在打包前拒绝，诊断保留系统临时目录与回退目录的失败原因。

- [T-023] ✅ 复核 Git 子目录规则优先级、消费脚本执行位与旧报告兼容，追加真实发行归档及双目标离线复验。

- [T-024] ✅ 归档和诊断性能、试验清理及报告发布一致性 —— Linux 严格检查、两套测试、三后端演示和 Release 对照，见 12 月 11 日交接记录。
