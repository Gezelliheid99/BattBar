# Contributing to BattBar

感谢你参与贡献！BattBar 坚持**轻量、安全、纯数据可扩展**的设计原则。

## 开发环境

- macOS 14.0+
- Swift 6.0+（仅需 Command Line Tools，不需要完整 Xcode）

### macOS SDK 兼容规范

- 凡引用高于 `LSMinimumSystemVersion`（macOS 14）的新增 AppKit / SwiftUI 符号（例如 macOS 26 的 `NSGlassEffectView`），除运行时 `#available(...)` 检查外，**必须**同时提供编译期兼容兜底（如 `#if compiler(>=6.2)` 配 `NSClassFromString` 回退）。
- 确保 macOS 15 SDK 环境（含开源贡献者与 GitHub Actions runner）可直接编译通过。

## 本地构建与验证

```bash
# 运行全部核心单元测试
swift run BattBarCoreTests

# 校验所有内置 JSON 协议包
for f in Protocols/*.json; do swift run battbar-probe test "$f" || exit 1; done

# 构建 release 应用包
bash scripts/build-app.sh
```

## 贡献新的 JSON 协议包

1. 使用只读命令收集设备信息与抓包帧：
   ```bash
   swift run battbar-probe list --json
   swift run battbar-probe inspect --device <vid:pid> --watch 10 --json
   ```
2. 参考 [Protocols/README.md](Protocols/README.md) 与 [docs/AI-ADAPTATION-SKILL.md](docs/AI-ADAPTATION-SKILL.md) 在 `Protocols/` 下新建 `<vendor>-<model>.json`。
3. 务必遵循安全红线：
   - **禁止**提交任何脚本型协议或需要危险写操作/配对刷写的指令。
   - **必须**包含至少 2 条 `fixtures`（至少 1 条有效电量帧 + 1 条异常/拒绝帧）。
   - 在 `verification` 字段注明验证来源（实机抓包或可追溯开源参考）。
   - 未经确认的协议请命名 `.draft.json`，勿直接放入正式包列表。
4. 在 `docs/PROTOCOLS.md` 补充对应条目。
5. 运行 `make test && make test-protocols` 确保全部通过后提交 Pull Request。

## 分支与提交规范

- 使用 `feature/<topic>` 或 `fix/<topic>` 分支名。
- 保持提交聚焦单一变更，提交信息简明描述动机与结果。
- 切勿提交 `.tmp/`、`.build/`、`dist/` 或任何本地签名证书/私钥（`*.p12`, `*.key`, `*.pem`）。
