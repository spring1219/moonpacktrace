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

### `moonbitlang/x@0.5.10` 在旧版工具链报 `Cannot find import 'moonbitlang/core/simd'`
- **场景**：在 `moon 0.1.20261119`（Windows）编译引入 `moonbitlang/x@0.5.10` 的项目时依赖解析失败。
- **原因**：`moonbitlang/x@0.5.10` 引入了更高版本核心库的 `moonbitlang/core/simd`。
- **✅ 解法**：不依赖 `moonbitlang/x/crypto`，在 `src/core/sha256.mbt` 内置零依赖纯 MoonBit SHA-256，核心外部依赖仅锁定 `moonbitlang/async@0.22.10` 与 `bobzhang/zip@0.1.4`。
- **验证**：`moon 0.1.20261119`（Windows Native）与 `moon 0.1.20261126`（Linux）均正常解析依赖并编译。
- **❌ 避免**：引入仅在最新单日工具链可用的实验包导致跨机无法复现。
- **日期**：2026-12-06
