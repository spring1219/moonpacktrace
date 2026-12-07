# 任务看板 — MoonPackTrace（一期 `MPT-01`）

- [T-001] ✅ 项目初始化、P0–P2 文档与依赖验证 —— `5efc3f4`
- [T-002] ✅ 实现 `src/core` 纯逻辑模块（SHA-256、路径安全过滤、ZIP 差集/不覆盖重打、manifest/index、ddmin、完整归一化错误签名、JSON/MD 报告）与 10 项单元测试（含 `#WIN-GPT-60/61` 专项回归） —— `moon test src/core` 双后端 10/10 通过
- [T-003] ✅ 实现 `src/runner` 树扫描（含符号链接逃逸拦截）、进程内回环注册表（含传递依赖缓存/转发与消费计数）与隔离执行沙箱（绝对 `MOON_HOME` + 独立 `TEMP`/`TMP`/`TMPDIR`） —— `349c779`
- [T-004] ✅ 实现 `diagnose` 全流程引擎、`replay` 独立复验（摘要强校验 + 非标准命令信任门控）与 CLI（`diagnose` / `replay` / `diff`） —— `2d5501a`
- [T-005] ✅ 构建并运行全量 9 项端到端一期验收矩阵（双漏件+诱饵、正常包、全补仍失败、漂移不替换、越界路径、预算/抖动/撤回异常、未消费目标包、传递依赖、双目标 `wasm-gc`+`native`） —— Windows Native & Linux WSL Native 均 19/19 通过
- [T-006] ✅ 独立自审、CLI 实包冒烟验证、完善 `README.md` / `playbooks/troubleshooting.md` / `checklists/acceptance.md` / `STATE.md` / `05-handoff.md`，并同步 `CHARTER.md` 与 `AGY_NOTES.md`
