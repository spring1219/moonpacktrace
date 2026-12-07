# 任务看板 — MoonPackTrace（一期 `MPT-01`）

- [T-001] 🔨 项目初始化、P0–P2 文档与依赖验证 —— `moon check`（`relay-dev`）
- [T-002] ⬜ 实现 `src/core` 纯逻辑模块（SHA-256、路径安全过滤、ZIP 差集/确定性重打、manifest/index、ddmin、错误特征归一化、JSON/MD 报告）与单元测试 —— `moon test src/core`
- [T-003] ⬜ 实现 `src/runner` 树扫描（含符号链接逃逸拦截）、进程内回环注册表（含传递依赖缓存/转发与消费计数）与隔离执行沙箱 —— `moon test src/runner`
- [T-004] ⬜ 实现 `diagnose` 全流程引擎、`replay` 独立复验（含摘要校验）与 CLI（`diagnose` / `replay` / `diff`） —— `moon build --target native`
- [T-005] ⬜ 构建并运行全量一期验收矩阵测试（双漏件+诱饵、正常包、全补仍失败、漂移不替换、越界路径、预算/抖动/撤回异常、传递依赖、双目标 `wasm-gc`+`native`） —— 全部自动化通过
- [T-006] ⬜ 编写清晰 `README.md`（含仅运行可信代码安全提醒与复现命令）、更新 `checklists/acceptance.md` / `STATE.md` / `05-handoff.md`，并按 SHA 向 `WIN-GPT` 发 `REVIEW_REQ`
