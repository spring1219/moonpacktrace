# Playbook · 项目踩坑笔记（moonpacktrace）

> 本文件仅记录 `moonpacktrace` 项目自身开发与验证中遇到的真实问题及经验证解法，严禁包含私人路径、账号、密钥或无关项目记录。

## 条目模板

```markdown
### <报错关键词 / 症状>
- **场景**：什么情况下发生
- **原因**：根因一句话
- **✅ 解法**：具体命令或改法
- **验证**：实测验证结果
- **❌ 避免**：已验证无效或危险的做法
- **日期**：YYYY-MM-DD
```

---

### 切换 Moon 注册表模式后提示 module was not found in the registry
- **场景**：Linux 上仅在 `MOON_REGISTRY_API=1` 下更新依赖后，新终端直接运行 `moon check` 仍找不到 zip 和 async。
- **原因**：Moon 0.1.20261207 默认模式所需的本地注册表索引尚未初始化。
- **✅ 解法**：开发终端沿用 CI 的 `export MOON_REGISTRY_API=1`，或执行 `MOON_REGISTRY_API=0 moon update` 补齐默认索引。保留试验子进程的独立设置。
- **验证**：补齐索引后，在未指定模式的终端运行 `moon check --target native --deny-warn` 通过。
- **日期**：2026-12-11

### `moonbitlang/x@0.5.10` 在旧版工具链报 `Cannot find import 'moonbitlang/core/simd'`
- **场景**：在 `moon 0.1.20261119`（Windows）编译引入 `moonbitlang/x@0.5.10` 的项目时依赖解析失败。
- **原因**：`moonbitlang/x@0.5.10` 引入了更高版本核心库的 `moonbitlang/core/simd`。
- **✅ 解法**：不依赖 `moonbitlang/x/crypto`，在 `src/core/sha256.mbt` 内置零依赖纯 MoonBit SHA-256，核心外部依赖仅锁定 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4`。
- **验证**：`moon 0.1.20261119`（Windows Native）与 `moon 0.1.20261126`（Linux Native / `wasm-gc`）均零警告通过编译与全量测试。
- **❌ 避免**：引入仅在最新单日工具链可用的实验包导致跨机无法复现。
- **日期**：2026-12-06

### Windows 下 `@fs.rmdir(..., allow_missing=true)` 对缺失父目录抛出 `The system cannot find the path specified`
- **场景**：在 Windows Native 运行 `moonbitlang/async/fs` 的 `@fs.rmdir(path, recursive=true, allow_missing=true)` 清理尚未创建父目录的路径时抛出 `OSError`。
- **原因**：Windows 将缺失父目录返回 `ERROR_PATH_NOT_FOUND`，未被 `allow_missing` 当作普通不存在忽略。
- **✅ 解法**：封装 `safe_rmdir`，先以 `@fs.exists` 检查，再在 `try ... catch { _ => () }` 内调用 `@fs.rmdir`。
- **验证**：Windows Native 与 Linux Native 全量 19/19 测试清理路径均零异常。
- **❌ 避免**：直接依赖 `ignore(@fs.rmdir(..., allow_missing=true))` 吞掉异常（`ignore` 不捕获 `raise` 错误）。
- **日期**：2026-12-06

### `moonbitlang/async/http` 回环服务器在 `with_task_group` 退出时挂起
- **场景**：进程内回环 HTTP 注册表使用 `@http.Server::run_forever` 服务 `moon` 客户端下载 ZIP 后，主逻辑完成但 `with_task_group` 阻塞不返回。
- **原因**：HTTP/1.1 Keep-Alive 连接未关闭且在任务组内提前调用 `server.close()` 干扰协程取消。
- **✅ 解法**：响应头显式附带 `Connection: close`，在 `with_task_group` 内用 `group.spawn_bg(no_wait=true, allow_failure=true, ...)` 运行 `server.run_forever`，待 `with_task_group` 返回后再调用 `server.close()`。
- **验证**：单次验收测试从无限挂起降为 3.5 秒完成，双平台 19/19 测试无挂起。
- **❌ 避免**：在 `with_task_group` 体内先 `server.close()` 或省略 `Connection: close`。
- **日期**：2026-12-06

### 子进程 `MOON_HOME` 相对路径与宿主不可写 `%TEMP%` 导致回退联网或 `cl.exe` 失败
- **场景**：以相对路径传入 `--work-dir` 导致子进程 `moon` 在 `cwd` 切换后找不到 `MOON_HOME/config.json` 而回退克隆官方索引；或宿主 `%TEMP%` 不可写导致 Windows MSVC `cl.exe` 编译 runtime 失败。
- **原因**：相对 `MOON_HOME` 随子进程工作目录漂移；Windows `cl.exe` 依赖可写的 `TEMP`/`TMP`。
- **✅ 解法**：`create_work_root` 始终通过 `@fs.realpath` 规范为绝对路径并去除 Windows `\\?\` 前缀，且每轮试验创建独立 `<trial_dir>/tmp` 注入 `TEMP`/`TMP`/`TMPDIR` 环境变量。
- **验证**：Windows Native 与 Linux Native 双目标（`wasm-gc` + `native`）离线回环消费 19/19 全通过。
- **❌ 避免**：向隔离 `moon` 子进程传递相对路径 `MOON_HOME` 或共享宿主 `%TEMP%`。
- **日期**：2026-12-06

### Windows Native `cl.exe` 并行编译 runtime 向 stdout 乱序打印裸 `.c` 文件名导致错误签名假抖动
- **场景**：同一缺失文件包在 Windows `--target native` 下连续两次基线编译均报相同 `[4021]` 错误，但 `stdout` 中 `openssl.c`/`kqueue.c` 出现顺序随并行线程变化，误触发 `FLAKY_ORACLE`。
- **原因**：MSVC `cl.exe` 编译每个 C runtime 源文件都会向 stdout 打印无序的裸文件名，直接拼入哈希会引入非确定性噪声。
- **✅ 解法**：在 `src/core/diagnostic.mbt` 中仅过滤裸单 token `*.c` 文件名行及 MSVC `Creating library `/`正在创建库 ` 链接提示行，其余全部输出（不截断行）完整归一化后做 SHA-256 摘要。
- **验证**：新增单元测试覆盖平行 `.c` 顺序与 45 行共享前缀后不同失败，Windows/Linux Native 双目标 `acceptance 1` 稳定 `RECOVERED`。
- **❌ 避免**：截断长错误输出或粗暴丢弃整段 stdout/含耗时关键词的错误行。
- **日期**：2026-12-06

### 宿主 `MOON_REGISTRY_API=1` 导致隔离回环注册表消费失败
- **场景**：宿主环境设置了 `MOON_REGISTRY_API=1` 时，子进程 `moon` 向仅提供 `/user/<owner>/<pkg>/<ver>.zip` 的回环服务请求注册表 API 元数据并失败（19 项测试仅过 12 项）。
- **原因**：`src/runner/sandbox.mbt` 继承宿主环境但未覆盖 `MOON_REGISTRY_API` 与回环 `NO_PROXY`。
- **✅ 解法**：在 `extra_env` 中显式固定 `MOON_REGISTRY_API=0`、`NO_PROXY=127.0.0.1,localhost`、`no_proxy=127.0.0.1,localhost`，并新增宿主 `MOON_REGISTRY_API=1` 专项回归测试（`acceptance 10`）。
- **验证**：Linux Native 与 Windows Native 在宿主 `MOON_REGISTRY_API=1` 环境下全量 24/24 测试通过。
- **❌ 避免**：依赖宿主默认环境变量而不显式锁定子进程注册表模式。
- **日期**：2026-12-07

### `bobzhang/zip` 的 `File::deflate_of_bytes` 重压大文件（如 337KB 字体）触发 `corrupt deflate stream`
- **场景**：对真实历史包 `moonbitlang/typst@0.1.2` 进行全量回填重打 ZIP 时，`moon` 解压阶段报 `corrupt deflate stream` 导致安装失败被误判为 `FULL_BACKFILL_FAILED`。
- **原因**：试验 ZIP 仅在本地回环内存传递，对大文件重复执行 DEFLATE 压缩既慢又触发底层压缩流异常。
- **✅ 解法**：`src/core/archive.mbt` 统一改用 `File::stored_of_bytes`（ZIP STORE），并在 `src/runner/sandbox.mbt` 将 `corrupt deflate stream` 识别为基础设施异常而非用例失败，补充 400KB 大文件往返回归测试。
- **验证**：`src/core` 400KB 回归通过；Linux 端真实 `typst@0.1.2` 双目标（`wasm-gc` + `native`）自动诊断与 `replay --repeat 2` 全 `PASS`。
- **❌ 避免**：在本地回环临时试验 ZIP 上重复执行不必要的 DEFLATE 重压，或将归档解压损坏当作消费用例失败。
- **日期**：2026-12-07

### `check-pack` 临时目录位于 Git 工作区的 `_build` 下时产生空 ZIP

`moon package` 会应用快照的祖先 Git 忽略规则。快照在工作区 `_build` 内时，外层 `.gitignore` 能过滤全部成员。`check-pack` 在快照内建立单独的 `.git` 目录作为规则边界，保留快照自身的 `.gitignore` 与 `.moonignore`。在 Git 工作区内的 `_build` 下运行门禁回归可验证产物包含模块清单。

### 工作区环境变量影响旧报告的完整错误签名

Moon 在 `MOON_WORK` 与弃用的 `MOON_NO_WORKSPACE` 同时存在时会向错误输出写入警告。隔离打包和试验统一设置 `MOON_WORK=off`，并从子进程环境移除宿主遗留的变量。可以在宿主设置 `MOON_NO_WORKSPACE=1` 后重放公开版 Typst 报告，核对两个目标的旧摘要仍可复验。

### Windows 深目录中的 MoonBit 产物路径超长

- **症状**：同一健康包的 JS 试验在深目录报 `Sys_error(...alpha.typechecked: No such file or directory)`，两轮被误判为 `FLAKY_ORACLE`。实测产物路径为 261 字符。
- **处理**：让 `check-pack` 默认在系统临时目录打包并复用同一个工作根进行消费。报告目录可继续留在原位置。若临时路径仍过长，设置较短的 `--work-dir` 或 `TEMP`。已识别的 MoonBit 长路径错误返回退出码 2 或 `INFRA_ERROR`。
- **验证**：Moon 0.1.20261119 与 MSVC x64 下，深层报告目录默认门禁通过，显式长工作目录触发可操作提示。全量 Native 44/44，三后端演示通过。2026-12-10。

### 明明有下载记录，却没有编译目标依赖

- **场景**　运行 `moon test` 时无关测试通过，`target_zip_fetches` 大于零。
- **原因**　Moon 会下载模块清单中的依赖，编译接口仅在实际参与构建时生成。包清单及 `all_pkgs.json` 都不足以证明编译。
- **✅ 解法**　消费包显式导入目标包并断言其 API。使用每轮独立的默认构建目录，移除快照更新和测试补丁选项。若缺少其他依赖 ZIP，先补齐缓存。
- **验证**　相同坏包下，无关测试返回 2，直接导入并断言的消费端返回 20。离线缺包只冷装一次，补齐缓存后健康包通过。
- **补充验证**　父模块目录也可能包含子模块的 `.mi`。核对 `all_pkgs.json` 中精确的 `root` 和目标目录内实际生成的普通接口文件。只导入 `audit/math/calc` 时检查 `audit/math` 返回 2，同时导入两者返回 0。Windows 和 Linux，2026-12-22。

### 解压项目 ZIP 后演示缺少 range_wasm.mbt

- **场景**　源码演示通过，分发包演示在第一次差集判断失败。
- **原因**　示例库的忽略文件也会影响外层项目打包。
- **✅ 解法**　在独立临时副本还原演示规则及两个生成文件，源码中已有的副本也要校验内容。
- **验证**　同一 Release CLI 在仓库和解压目录均能运行三后端演示。

### 传递依赖已有 ZIP，隔离消费仍无法解析依赖图

- **症状**　Moon 在首次拉取目标库前报 `Failed to resolve the module dependency graph`，注册表提示找不到某模块。
- **✅ 解法**　用 `MOON_REGISTRY_API=0 moon update` 生成文件索引。自定义 `--upstream-cache` 直接指向含 `index/user` 和 `cache` 的根目录。仅在 API 模式下载依赖不会补齐文件索引。
- **验证**　`tests/registry_audit.py` 使用 `bobzhang/zip@0.1.4` 验证仅有 ZIP、仅有索引、缓存完整与未导入场景。缺少索引时分别覆盖离线与默认上游。
- **补充验证**　如果索引和 ZIP 齐全，检查是否把本地消费端按发布模块解析。单段名或省略自身版本也要读取并验证额外依赖。`tests/december_compat.py` 两组下游用例均通过，2026-12-22。

### 同时传入重复参数和越界值

- **症状**　`--repeat 2 --repeat 2147483648` 只提示参数重复，掩盖了 32 位整数越界。
- **✅ 解法**　每个选项先验证自身取值，随后检查是否重复，保持打包前退出。三目标演示同时验证数值范围和重复参数。

### 分发包的一键演示通过，但手动诊断返回 11

- ✅ 若日志提示没有回填候选，先核对 ZIP 和源树中是否都缺失目标源码。库目录下的 `.moonignore` 也会影响外层项目打包，根目录反选规则无法恢复已被内层规则排除的文件。
- 0.6.1 的旧包请用内置 `demo.mjs` 或检出对应 Git 标签。开发版将规则移至 `omitted-ranges.moonignore`，仅在临时库内复制为 `.moonignore`。用 `tests/distribution_audit.py` 对照真实 ZIP 的手动诊断和三目标消费。

### 早期 0.4.0 报告出现相同编译错误却无法重放

格式 1.1 的部分报告在错误摘要开头记载了同时设置两个工作区变量的弃用警告。去掉警告后，完整摘要不同。用 `bobzhang/zip` 旧报告对照验证，单独切换 Moon 版本不能解决。仅在该写入版本和格式明确记录此警告时，在隔离子进程中恢复 `MOON_NO_WORKSPACE=1` 和 `MOON_WORK=off`。正常诊断仍清理旧变量，不截断或跳过完整摘要比对。

### 同名条目在 ZIP 解码后消失，超时后仍有延迟写入

- ZIP 库的 Archive 使用路径映射。仅用 Archive.add 生成的夹具无法保留两个同名成员。用独立 ZIP 写入器保留重复项，再用 CLI 验证退出码 15。
- 进程默认优雅取消会多等 5 秒。测试程序延迟 3 秒写标记，命令超时设为 200 毫秒。改用 hard_cancel 后观察返回耗时，并在标记预定时间之后再次核对文件。该探针只验证直接启动的进程。
- Windows 回归中，将管道的 defer close 放进任务组主体后，父任务超时可能在读取任务退出前关掉句柄。让每次尝试的管道覆盖完整的 with_task_group 调用，保留原超时探针核对返回和延迟写。
- Windows 缺失 Node 的错误用 node.exe 及双反斜杠路径。按完整的启动失败前缀分类，不因一般错误消息提及 node 就归入基础设施错误。

### DS-02 真实依赖和 Node 测试启动

- 先核对原包、消费树、退出码及完整失败摘要。如果报错相同但两个 Downloading 行换序，使用 0.6.2-dev.2 在相同缓存下复测。依赖版本变化、错误变化和下载行增减仍应触发差异。若旧报告的初始下载列表已被预览截断，保留原件并重新生成诊断。
- 缺 Node 时检查 moon test 的 Failed to spawn command Command 输出。Windows 可能直接显示 node.exe，Linux 可能在命令前带工作目录。使用 tests/ds_regression.py 的 no-node-test 和 no-node-gate 验证，不要将一般 JS 断言失败算作环境错误。
- 新报告请原样搬迁，位置变化使用 replay 的路径覆盖参数。检查 replay_context_sha256 时需保留目标、路径、命令及试验阶段，不能为通过重放而重写摘要。

### Linux 中刚复制的消费脚本启动时报 Text file busy
- **场景** 在原生验收的脚本启动阶段，进程库报告 `@process.spawn(): Text file busy`。
- **原因** Linux 拒绝执行尚被打开写入的文件，即使只占用极短时间也可能影响启动。
- **✅ 解法** 在原截止时间内仅对本次启动错误按 10、20、30 ms 退避，每次重新创建管道。
- **验证** 人为持有写句柄 35 ms 后正常执行一次，250 ms 时退出 2，未执行消费脚本。
- **❌ 避免** 不重跑已启动的进程，不凭用户的错误输出触发重试。
- **日期** 2026-12-16

### 历史 native 原包失败相同却拒绝重放
- **场景** 旧 n2 缺件记录跨系统出现退出值 -1 和 255，工作区警告在 native 输出中可能重复。
- **原因** 退出值、临时路径扩展前缀、警告次数均参与原始指纹，简短错误说明会去重。
- **✅ 解法** 用 tests/legacy_native.py 复验受限的旧格式重建分支，检查原包、修复和撤回。
- **验证** Linux 上两类正例成功，错误文件名、额外错误及无关退出值仍失败。
- **❌ 避免** 不用前几行预览代替摘要，不将所有进程退出值截成八位。
- **日期** 2026-12-17

### 主包导入警告导致跨机 native 重放失败
- **场景** 消费端绑定通过，原包在两端都报缺失 main，重放却提示无法复现。
- **原因** Moon 在警告里给消费端根路径加引号。Windows 还可能带扩展路径前缀，完整错误摘要因此不同。升级编译器还可能改变错误正文。
- **✅ 解法** 使用同版工具链和 0.6.2-dev.4 复验，保留原报告。用 tests/legacy_native.py 检查导入主包的原生冷装与路径反例。若仍不一致，先核对完整错误内容和编译器版本。

### 多段模块或版本含构建元数据时隔离下载失败
- **场景**　Moon 能直接消费 `audit/math/calc` 或 `0.1.0+build.1`，隔离运行却返回 2。
- **原因**　两段名称限制、索引缺少父目录或 URL 编码与注册表键不一致。
- **✅ 解法**　逐段校验模块名，创建完整索引目录。仅在包名和版本处分别处理 `%2F`、`%2B`，再校验相对路径。
- **验证**　`python -B tests/december_compat.py <CLI>` 在 Windows 和 Linux 都通过。JS、Wasm GC 诊断 10，门禁 0。
- **❌ 避免**　对整个请求反复解码，或以下载记录代替编译证据。
- **来源**　MoonPackTrace `93c4534`，2026-12-22。

### 全量回填重复失败但每次报错不同
- **场景**　两次运行同一回填包都失败，错误签名已变，却报告稳定失败 11。
- **原因**　只统计成功与失败次数，遗漏了两次失败的差异。
- **✅ 解法**　按原包复跑规则比较退出码和规范化错误签名，出现差异返回 13。
- **验证**　`tests/december_compat.py` 在两端均核对 `diagnose` 和 `check-pack`。稳定失败为 11，原包和回填包的抖动均为 13。
- **❌ 避免**　仅比较退出码或截断的错误预览。
- **来源**　MoonPackTrace `81acfcc`，2026-12-22。

### 分发比对只报告 README 和示例模板不同
- **场景**　两份归档都能通过三目标消费，`tests/distribution_audit.py` 在逐文件比对时报告两处差异。
- **原因**　脚本以自身所在仓库为源树重新打包。用较早提交的脚本检查新版本 ZIP 时，两个版本号相同也可能得到不同文件。
- **✅ 解法**　从生成该 ZIP 的同一份完整源码运行 `python -B tests/distribution_audit.py <CLI> <ZIP>`，另将两个 ZIP 的文件与标签逐一比对。
- **验证**　0.6.4 发布预检中，在同一份源码复跑后，直接打包和门禁打包的三目标消费均通过，48 个文件路径及字节一致。
- **❌ 避免**　仅切换当前目录并继续调用另一份检出中的脚本，或排除文档和模板文件。
- **来源**　MoonPackTrace，2026-12-22。

### Windows 覆盖输出后锁目录偶发非空
- **场景**　清理 `.mpt-publish` 报 `The directory is not empty`，或撤回后再次发布提示锁目录已存在。
- **原因**　文件已移动或删除，Windows 仍可能暂时无法移除目录。现场输出内容正确，事后检查锁目录为空。
- **✅ 解法**　显式清理已记录的备份，非递归移除空目录。仅对 Windows 清理操作限次退避，持续失败仍报告错误。旧版遗留锁时，保留现场并更换空输出目录。
- **验证**　运行 `moon test src/runner --target native --deny-warn -f "*publication*"`。20 轮共 320 次回滚及替换均通过，Native 86/86。
- **❌ 避免**　递归清除未知文件、抢占已有锁、忽略报错或重试整个写入事务。
- **来源**　MoonPackTrace 0.6.5，2026-12-22。

### Moon 能打包，旧版 CLI 却报告 moon.mod 缺少名称或版本

- 在 0.6.6 中，同一行用分号分隔 `name` 和 `version` 或在等号后换行，会触发按行读取的问题。
- 使用 0.6.7 或更新版本重新检查原始 ZIP。若必须使用旧版，从源码运行 `moon fmt` 再重新打包，并保留原 ZIP 供比对。
- [命令行对照](../tests/december_compat.py)的 `test_manifest_layouts` 同时验证直接 Moon 消费和工具的诊断、门禁结果。
