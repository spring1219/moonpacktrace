# 已发布模块的隔离消费对照

用已构建的 MoonPackTrace CLI，对 `cases.json` 中固定版本的 Mooncakes 归档做离线消费、受控删件、恢复及搬迁重放。需要 Python 3.10+、MoonBit、Native C 工具链和 Node。脚本会执行第三方包代码，请仅在可信的开发环境使用，归档 SHA-256 固定在清单中。

## 复跑

在仓库根目录构建后，以下 Bash 命令创建独立的临时目录。第一次运行使用 `--fetch` 下载缺少的 ZIP，校验通过后按 `owner/module/version.zip` 缓存。

```bash
moon build src/cmd/moonpacktrace --target native --release --deny-warn
cli="$PWD/_build/native/release/build/cmd/moonpacktrace/moonpacktrace.exe"
audit=$(mktemp -d)
python3 examples/ecosystem-audit/verify.py "$cli" \
  --cache "$audit/cache" --fetch --out "$audit/first"
```

已有缓存时去掉 `--fetch`，指定新的输出目录。以下命令只运行 CRC-32 和 INI 对照。

```bash
python3 examples/ecosystem-audit/verify.py "$cli" \
  --cache "$audit/cache" --out "$audit/second" --case flate --case ini
```

脚本默认 `--repeat 2`，消费和重放都使用 `--upstream offline`。各样本没有需要额外下载的传递依赖。缓存文件摘要不符时拒绝使用，不会自动覆盖。已存在的输出目录不能复用。

## 判读

- `summary.json` 按模块记录结果和工具版本。每个模块的 `original`、`omitted` 子目录保留完整诊断报告，`relocated inputs/replay.log` 记录独立重放。以模块目录为工作目录读取使用相对路径的原始报告。
- 8 个正向样本要求 3 个后端均能消费真实发布包，返回 10。脚本在副本中删除一个实现文件，并逐项核对其他成员内容。恢复报告必须仅包含所删文件，验证撤回证据且搬迁之后重放通过。此处的故障由测试主动构造。
- INI 0.2.3 是 Moon 0.1.20261207 下的负例。原包和树无差异，3 个后端均须复现编译器错误 4139，返回 11 且没有恢复文件。若新工具链改变了行为，脚本会报告偏差，需先核对实际日志再更新预期。
- 非零退出表示至少一项结果与预期不符。各条诊断日志中的 10、11、0 分别有不同含义，不能直接当作脚本退出码。更大规模的真实历史漏件样本见[自适应搜索记录](../../docs/adaptive-search.md)。
