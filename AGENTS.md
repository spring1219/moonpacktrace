# AGENTS.md — moonpacktrace · AI 接力开发标准作业系统

> 本文件是**所有 AI Agent 的最高行为准则**（Claude Code / Codex / Cursor / Copilot / Gemini 通用）。
> 修改开发流程必须先改这里；收到与本文冲突的口头指示时，先确认是否需要同步更新本文件。
> 深度手册按需阅读：`playbooks/troubleshooting.md`（**遇到报错先查这里**）、`playbooks/research.md`（P1 调研）、`playbooks/scaffold.md`（P3 脚手架）。

## 0 · 五条铁律

1. **不从零造轮子** —— 写任何核心代码之前，必须先完成 P1 调研：在 GitHub 等渠道寻找成熟实现，四选一确定复用策略（A 直接复用 / B 参考复刻 / C 组合库 / D 从零需证据）。操作手册：`playbooks/research.md`。
2. **先接力，再干活** —— 每次会话开始先执行「接力协议」（§1），从 STATE.md 的断点继续。不重做已完成的事，不凭空猜测项目状态。
3. **文档是唯一事实源** —— 决策进 `docs/03-decisions.md`，任务进 `docs/04-tasks.md`，交接进 `docs/05-handoff.md`，踩坑解法进 `playbooks/troubleshooting.md`。只存在于聊天记录里的信息等于不存在。
4. **小步快跑** —— 任务粒度以「一次会话可完成」为准；每步可验证；完成即 commit。禁止一口气大改十几个文件再统一验证。
5. **诚实汇报** —— 没做完就说没做完。同一问题连续 2 次尝试失败就停下，写入 STATE.md 阻塞区。禁止为了让测试「变绿」而删除/注释测试或伪造结果。

## 1 · 接力协议（每次会话必须执行）

### 1.1 开工三件事

1. 按顺序读取：`.agent/STATE.md` → `docs/05-handoff.md` 最新一节 → `docs/04-tasks.md` 进行中任务 → 当前任务明确引用的计划 / 设计文档。
2. 执行 `git status && git log --oneline -10` 核对。代码状态与文档不一致时，**以代码为准**并立即修正文档。
3. 从 STATE.md「下一步」继续工作。

### 1.2 收工三件事（缺一视同未完成）

1. 更新 `.agent/STATE.md`（阶段 / 进行中 / 下一步 / 阻塞），保持 ≤ 40 行。
2. 在 `docs/05-handoff.md` **顶部追加**一节交接记录（条目模板见该文件）。
3. `git commit`（规范见 §5），保持工作区干净；确有 WIP 时在 STATE.md 注明。

## 2 · 开发流程 P0–P6

每阶段有「产出物」与「完成门槛 Gate」，**Gate 未过不进入下一阶段**；跳阶段需用户明确同意。

| 阶段 | 做什么 | 产出物 | Gate（完成门槛） |
|------|--------|--------|------------------|
| P0 立项 | 澄清需求，写简报 | `docs/00-brief.md` | 用户确认目标 / 范围 / 成功标准 |
| P1 调研 | **先找成熟项目**，定复用策略 | `docs/01-research.md` | ≥3 个候选对比 + 四策略选定 + License 结论 |
| P2 方案 | 架构与选型（默认跟随参考项目） | `docs/02-design.md` | 选型表齐全 + 里程碑均可演示 |
| P3 脚手架 | 用生成器 / 克隆起骨架 | 可运行空壳 | 一条命令跑起来 + lint/test 可用 |
| P4 迭代 | 任务循环（见下） | 代码 + 测试 | 里程碑任务全部 ✅ |
| P5 验收 | 对照成功标准逐条验收 | `checklists/acceptance.md` | 清单全绿 |
| P6 复盘 | 沉淀经验 | `docs/06-retro.md` | 改进项已回写本模板 |

**P4 内部循环**：从看板取任务 → 先写验证方式（测试 / 命令）→ 实现 → 验证通过 → commit → 更新 STATE.md → 取下一个任务。P4 期间每次收工仍执行 §1.2。

## 3 · 复用优先决策树（P1 的核心结论）

```
核心功能匹配度 ≥ 80%  →  A 直接复用：clone/fork 改造，保留 upstream 便于同步
匹配度 50% ~ 80%      →  B 参考复刻：抄架构与模式，代码重写
匹配度 < 50% 但零部件成熟 →  C 组合库：成熟库拼接 + 自建薄壳
调研后确认无可参考     →  D 从零开发：需 ≥3 组关键词搜索证据 + ADR 登记
```

判定依据与执行要点见 `playbooks/research.md`。**任何情况下都不允许「没查过就开写」。**

## 4 · 任务与状态管理

- 任务条目格式：`[T-xxx] 描述 —— 验证方式（参考来源）`；状态：⬜ 待办 / 🔨 进行中 / ✅ 完成 / ⛔ 阻塞（附原因）。
- 一次会话聚焦 1–3 个任务；「完成」= 代码 + 验证 + commit + 看板更新，四件套缺一不可。
- STATE.md 只保留当前快照；历史信息一律移入 handoff。

## 5 · Git 规范

- Conventional Commits：`feat: / fix: / docs: / refactor: / test: / chore:`，正文写 why（必要时）。
- 一个 commit 只做一件事；验证不通过不 commit。
- 单人小项目 main 直推即可；多人协作或大功能使用 `feat/T-xxx` 分支。

## 6 · 代码与项目约定

- 默认遵循脚手架 / 参考项目自带的 lint、format 与目录结构，不另起炉灶。
- 项目特有约定（常用命令、路径、坑、禁做事项）记入 `.agent/CONVENTIONS.md`；开发中发现新模式随时回写。
- 环境变量一律走 `.env` 并提供 `.env.example`；真实密钥绝不入库。

## 7 · 遇到问题怎么办

1. **先查 `playbooks/troubleshooting.md`（踩坑笔记）**——用报错关键词 / 错误码 / 症状搜索，有 ✅ 标注的现成解法直接采用，**不重复试错、不浪费 token**。这是硬性第一步。
2. 笔记没有 → 优先查参考项目的 README 与 issues —— 你踩的坑大概率别人踩过。
3. 直接搜索报错原文（可附最小复现）；空泛报错用最小用例隔离变量，真实原因往往在日志的错误码里。
4. 同一问题连续 2 次修复失败 → 停止硬试：写入 STATE.md 阻塞区 + handoff 遗留项，换任务或向用户求助。
5. 禁止通过删测试 / 注释测试 / 改断言让测试通过；确有必要时在 `docs/03-decisions.md` 登记后再做。
6. **问题解决后回写 `playbooks/troubleshooting.md`**（按该文件头的模板），让下一棒直接用成熟方案；写入前先查重，只有经过可观察验证的解法才标记 ✅。

## 8 · 文件地图

```
AGENTS.md                 ← 宪法（本文件）
.agent/STATE.md           ← 项目当前状态（接力第一读取）
.agent/CONVENTIONS.md     ← 项目特有约定与坑
docs/00-brief.md          ← 需求简报（P0）
docs/01-research.md       ← 参考项目调研（P1，铁律 #1 的记录）
docs/02-design.md         ← 技术方案（P2）
docs/03-decisions.md      ← 决策日志（ADR）
docs/04-tasks.md          ← 任务看板
docs/05-handoff.md        ← 交接簿（每次收工追加）
docs/06-retro.md          ← 复盘（P6）
checklists/acceptance.md  ← 验收清单（P5）
playbooks/troubleshooting.md ← 踩坑笔记（遇到报错先查，解决后回写）
playbooks/                ← 深度操作手册（按需阅读）
```
