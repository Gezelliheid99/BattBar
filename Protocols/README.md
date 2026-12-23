# BattBar JSON Protocol Packs

本目录存放随 App 内置分发的 **Tier-2 纯数据 JSON 协议包**（`schemaVersion: 1`）。

- 用户自定义协议包请放入 `~/.config/battbar/protocols/`。
- 以 `.draft.json` 结尾的草稿文件会被 `ProtocolPackLoader` 自动跳过。
- `scripts/build-app.sh` 仅将 `*.json` 文件打包进 `BattBar.app/Contents/Resources/Protocols/`。

## 校验方式

```bash
# 校验单个协议包
swift run battbar-probe test Protocols/rapoo-24ae-07.json

# 校验全部内置协议包
make test-protocols
```

## 模式 (`mode`)

| 模式 | 说明 |
| --- | --- |
| `passiveInput` | 设备主动上报 Input Report（如雷柏 `0x07`） |
| `singleQuery` | 发送一帧 Output Report，等待匹配的 Input Report 回复 |
| `featureQuery` | 发送一帧 Feature Report，等待 `featureDelayMs` 后读取 Feature Report |

完整字段说明见 [docs/AI-ADAPTATION-SKILL.md](../docs/AI-ADAPTATION-SKILL.md)，协议清单与验证来源见 [docs/PROTOCOLS.md](../docs/PROTOCOLS.md)。
