# 项目状态 STATE — MoonPackTrace

- 公开版为 `v0.4.0` @ `376f6767`，Linux/Windows CI 均通过。
- 本期为 `MPT-06`，候选版本为 `0.5.0`。
- 最后更新 2026-12-10。

## 当前

- 规则位置与打包建议已接入差集和诊断报告。恢复后的建议聚焦已验证的文件，健康门禁的建议列表为空。
- `guided` 新增类型、错误和 trait 声明线索。`check-pack` 和 `diagnose` 支持 GitHub Actions 注解。
- Linux 已通过核心和全量测试、Release 构建、三目标演示及 Typst 历史报告重放。

## 下一步

- 在同一提交上核对 Windows 和 Linux 的试验执行证据、深目录兼容性和最终二进制。
- Linux 已复核嵌套 Git 反选、执行位、旧报告，以及两项静态归档和两项双目标重放。
