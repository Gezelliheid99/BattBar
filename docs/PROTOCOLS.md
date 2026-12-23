# BattBar 支持协议矩阵

BattBar 采用**双层纯数据协议架构**：
- **Tier-1（内置 Swift 驱动）**：处理多状态回退、复合唤醒或系统级 API（`IOPowerSources` / `IOBluetooth` / BLE）。
- **Tier-2（纯数据 JSON 协议包）**：存放于 [Protocols/](../Protocols/) 与 `~/.config/battbar/protocols/`，零代码执行风险，支持热重载。

## Tier-1 内置协议

| 协议 ID | 说明 | 匹配规则 / 数据源 |
| --- | --- | --- |
| `builtin.aula.f75` | 狼蛛键盘（F75 / F87 Pro，有线/无线双模 + 推送帧） | `0x3554:0xFA09`, `0xFF02:0x0002`, Report `0x13` (19B in/out) |
| `builtin.compx.24g` | Compx 2.4G 通用接收器 | VID `0x3554 / 0x373B / 0x3710 / 0x1B1C / 0x3770`, Report `0x08` (16B in/out) |
| `builtin.rapoo.passive07` | 雷柏 VT 系列无线鼠标（被动推送 + `06 A5 A3` 唤醒） | VID `0x24AE` (anyPID), Report `0x07` (18B in/out) |
| `builtin.hid.battery` | 标准 HID Battery Strength / Relative State of Charge | Usage Page `0x0006:0x0020` / `0x0085:0x0064` |
| Apple / Bluetooth | MacBook 内置电池、系统配件、经典蓝牙 HID、已配对 AirPods | `IOPowerSources` / `IORegistry` / `IOBluetooth` + 6s 按需 BLE 扫描 |

## Tier-2 内置 JSON 协议包（19 个）

| 文件 | 协议 ID | 类别 | 模式 | VID:PID / 接口 | 校验 / 缩放 | 验证来源 |
| --- | --- | --- | --- | --- | --- | --- |
| `aula-f75.json` | `json.aula.f75` | keyboard | `singleQuery` | `3554:fa09` | sumByteAt (seed=0x13) | BatteryHarbor `AulaF75` + 实机抓包 |
| `aula-sc580.json` | `json.aula.sc580` | mouse | `featureQuery` | `089d:062f` (`ff00:0001`, rid `0x0f` 32B) | header `"M137"` | BatteryHarbor `AulaSC580` |
| `compx-24g.json` | `json.compx.24g` | mouse | `singleQuery` | `3554/373b/3710/1b1c/3770:*` (rid `0x08` 16B) | sumEquals `0x55` | BatteryHarbor `Compx` |
| `rapoo-24ae-07.json` | `json.rapoo.passive07` | mouse | `passiveInput` | `24ae:*` (rid `0x07` 18B) | link `0x20`, chg bit `0x02` | 实机 `24ae:1417` 抓包 + BatteryHub `rapoo.js` |
| `keychron-ultralink-8k.json` | `json.keychron.ultralink8k` | mouse | `singleQuery` | `3434:d028` (if4, `ff00:0001`, `0xb3`/`0xb4` 63B) | mask `0x7f` / chg `0x80` | BatteryHarbor `Keychron` |
| `keychron-link-kb.json` | `json.keychron.link` | keyboard | `singleQuery` | `3434:d030,d031` (`ff60:0061`, rid `0x00` 32B) | header `a7 30/31` | BatteryHarbor `KeychronLink` |
| `asus-rog-mouse.json` | `json.asus.rog-mouse` | mouse | `singleQuery` | `0b05:1ad0` (if2, `ff01:0003`, rid `0x03` 63B) | header `12 07 00 00` | BatteryHarbor `ASUS` |
| `atk-v75x-31b.json` | `json.atk.v75x-31b` | keyboard | `singleQuery` | `320f:5088` (rid `0x04` 31B) | header `01 00 1a ...` | BatteryHarbor `ATKKeyboard` |
| `vgn-evision-63b.json` | `json.vgn.evision-63b` | keyboard | `singleQuery` | `320f:5088` (rid `0x04` 63B) | header `01 00 1a ...` | BatteryHarbor `ATKKeyboard` (S99) |
| `mchose-k87-v3.json` | `json.mchose.k87-v3` | keyboard | `singleQuery` | `3837:1015` (`ff80:0001`, rid `0x4d`) | xorByteAt `1..9 -> 9` | BatteryHarbor `QHW` |
| `yjx-24g.json` | `json.yjx.24g` | mouse | `singleQuery` | `a8a5:2255` (`0xf0` 63B out / `0xab` 61B in) | header `0x30` | BatteryHarbor `YJX` |
| `steelseries-aerox.json` | `json.steelseries.aerox` | mouse | `singleQuery` | `1038:1838,1878,1852,185c,1860,1858,1874` (`ffc0`) | `(v-1)*5`, chg `0x80` | BatteryHarbor `SteelSeries` |
| `glorious-wireless.json` | `json.glorious.wireless` | mouse | `featureQuery` | `258a:2022`, `373e:001e`, `36a7:a880/a887/a868`, `2023:f013/f015` | header `a1 00 02 02 00 83` | BatteryHarbor `Glorious` |
| `endgamegear-xm2w.json` | `json.endgamegear.xm2w` | mouse | `featureQuery` | `3367:*` (`ff01:0001`, rid `0xa1` 64B) | header `b4 01` | BatteryHarbor `EndgameGear` |
| `vaxee-wireless.json` | `json.vaxee.wireless` | mouse | `featureQuery` | `3057:*` (`ff05`, rid `0x0e` 64B) | `v*5` (5% step) | BatteryHarbor `VAXEE` |
| `nordic-dongle.json` | `json.nordic.dongle` | mouse | `featureQuery` | `1915:*` (`ffa0`, rid `0x05` 32B) | header `0x15` | BatteryHarbor `NordicDongle` |
| `razer-mouse.json` | `json.razer.mouse` | mouse | `featureQuery` | `1532:00a6/00c1/00b7/00c5/00e6/00f0/00ab/00cd/00d7/00b0/00db/009f/00bf` (if0) | xorByteAt `2..88 -> 88`, `v*100/255` | BatteryHarbor `Razer` |
| `razer-keyboard.json` | `json.razer.keyboard` | keyboard | `featureQuery` | `1532:025c/02d5/0290/0296` (if2) | xorByteAt `2..88 -> 88`, `v*100/255` | BatteryHarbor `Razer` |
| `razer-keyboard-mini.json` | `json.razer.keyboard-mini` | keyboard | `featureQuery` | `1532:0271/02ba` (if3) | xorByteAt `2..88 -> 88`, `v*100/255` | BatteryHarbor `Razer` |

## 明确排除的不安全 / 未验证协议

出于硬件安全与准确性原则，以下内容**刻意未导入**：

- **Rapoo Feature Report `0x2B`**：读取会导致雷柏 2.4G 接收器断联，需重新插拔才能恢复。
- **BatteryHub `unconfirmed.js` 中的未实机确认条目**（例如 Rapoo `0xBB` / `0xBD`、`186a` `BA F7 F8`、部分尚未经过硬件确认的 NearLink / 手柄接收器）：待实机抓包验证后再纳入正式协议包。
- **需要多步私有会话或 XOR 混淆载荷的协议**（例如 MCHOSE `0x11`/`0x12` 全帧异或、PMO80 会话、Logitech HID++ 2.0 多槽位枚举、ASUS OMNI 双接口配对查询）：不强行塞进纯数据 JSON DSL，后续若需支持应在 Tier-1 Swift 实现。
