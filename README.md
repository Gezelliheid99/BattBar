<p align="center">
  <img src="assets/icon/AppIcon-1024.png" width="96" height="96" alt="BattBar App Icon" />
</p>

# BattBar

> Lightweight native macOS menu bar battery monitor for 2.4G wireless peripherals, Bluetooth accessories, and extensible pure-data JSON protocol packs.
>
> 轻量级原生 macOS 状态栏电量监控工具：开箱支持 2.4G 无线键鼠与蓝牙配件，同协议设备自动识别，未知协议可通过纯数据 JSON 协议包零重编译扩展。

![macOS](https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple)
![Swift](https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white)
![License](https://img.shields.io/badge/License-MIT-22c55e)

---

## 特性 Highlights

- **原生 Liquid Glass 体验**：纯 SwiftUI + AppKit 构建，兼容 macOS 26 玻璃面板质感与浅/深色壁纸自适应，无 Electron 运行时开销。
- **双层可扩展协议架构（无外部脚本风险）**：
  - **Tier-1 内置驱动**：覆盖狼蛛（AULA F75 / F87 Pro 有线/无线双模）、Compx 2.4G 多品牌通用接收器、雷柏（Rapoo VT 系列被动推送 + 主动唤醒）、以及 macOS 标准 HID Battery Strength / Apple / 经典蓝牙与已配对 AirPods 按需扫描。
  - **Tier-2 纯数据 JSON 协议包**：内置 **19 个已验证安全协议包**（见 [docs/PROTOCOLS.md](docs/PROTOCOLS.md)），支持 `passiveInput`、`singleQuery`、`featureQuery` 以及线性缩放；新设备可丢入 `~/.config/battbar/protocols/` 即刻生效。
- **零命令行普通用户体验**：
  - 图形化「输入监控」拖拽授权引导，无需在访达中手动查找 App。
  - 一键复制未适配设备的 HID 描述符与被动抓包 Prompt，交给 AI 直接生成 JSON 协议包并导入。
- **三车道可视化菜单栏编排**：拖拽管理「常驻状态栏 / 仅弹层显示 / 隐藏」，实时预览宽度占用，支持 `native-minimal`、`pill`、`bar`、`stacked` 四种样式。
- **单一实时配置源**：`~/.config/battbar/config.json` 原子写入、损坏自动回滚、保留未知字段、支持手动编辑与热重载。
- **可复用诊断 CLI (`battbar-probe`)**：内置 `list`、`inspect`、`send --confirm-write`、`test` 四个正交命令，与主 App 通过 `ProbeIPC` 协调通道占用，避免争用。

## 已验证支持协议

| 类别 | 代表设备 / 接收器 | 协议包数量 |
| --- | --- | --- |
| 狼蛛 (AULA) | F75 / F87 Pro (2.4G & BLE), SC580 | 2 |
| 雷柏 (Rapoo) | VT 系列 (`0x24AE`, Report `0x07` 通用匹配) | 1 |
| Compx 2.4G | Pulsar, VXE, VGN, ATK, Corsair, Hitscan 等 | 1 |
| Keychron | Ultra-Link 8K, Keychron Link 键盘 | 2 |
| ASUS ROG | Harpe II Ace / Extreme | 1 |
| ATK / VGN (Evision) | ATK V75X (31B), VGN S99 (63B) | 2 |
| MCHOSE | K87 V3 (2.4G) | 1 |
| YJX / XUNSHE | 2.4G 通用接收器 (`0xA8A5:0x2255`) | 1 |
| SteelSeries | Aerox 3 / 5 / 9 Wireless | 1 |
| Glorious / LAMZU / WLmouse | Model O, Maya X 8K, Beast X 系列, MCHOSE A5 Pro Max | 1 |
| Endgame Gear | XM2w / OP1W | 1 |
| VAXEE / ZYGEN | 无线接收器 | 1 |
| Nordic Dongle | `0x1915` 参考接收器 | 1 |
| Razer HyperSpeed | Viper / DeathAdder / Basilisk / Cobra / BlackWidow / DeathStalker | 3 |
| 系统原生 | MacBook 电池、Apple 配件、经典蓝牙 HID、已配对 AirPods | 内置 |

完整 VID:PID 与安全边界（已排除未在硬件验证或存在断联风险的指令，如 Rapoo Feature `0x2B`）见 [docs/PROTOCOLS.md](docs/PROTOCOLS.md)。

## 快速开始

### 下载安装包（GitHub Releases）

前往 [Releases](https://github.com/Gezelliheid99/BattBar/releases/latest) 下载最新的 `BattBar-v*.dmg`（以及可选的 `battbar-probe-v*-macos.zip` CLI 工具），打开后将 `BattBar.app` 拖入 `/Applications`。

> 当前 Release 包默认在 GitHub Actions 使用 ad-hoc 签名打包。首次打开若被 macOS Gatekeeper 拦截，请在终端执行：
> ```bash
> xattr -cr /Applications/BattBar.app
> ```
> 如需自动升级版本号并打包发布新版本：打开仓库 **Actions → Release → Run workflow**，选择 `patch` / `minor` / `major` 即可自动递增 `VERSION`、更新 `CHANGELOG.md`、打 tag 并上传 `.dmg` 到 GitHub Releases（也可本地推送 `v*` 标签触发）。

### 从源码构建与安装

#### 环境要求
- macOS 14.0+（推荐使用 Swift 6.0 / Command Line Tools）

### 构建与安装

```bash
# 1. 可选：创建本地固定自签证书（防止每次重新构建导致 macOS「输入监控」权限失效）
bash scripts/setup-dev-cert.sh

# 2. 构建并安装到 /Applications/BattBar.app
make install

# 3. 启动
open /Applications/BattBar.app
```

> 本地签名证书信任步骤详见 [docs/RELEASE-SIGNING.md](docs/RELEASE-SIGNING.md)。

### 常用开发命令

```bash
make build           # 编译 release 版本 BattBar 与 battbar-probe
make test            # 运行零依赖单元测试 BattBarCoreTests
make test-protocols  # 校验 Protocols/*.json 中全部协议包与 fixtures
make app             # 打包 dist/BattBar.app（不安装到 /Applications）
make install         # 打包并安装到 /Applications/BattBar.app
make clean           # 清理构建产物
```

## `battbar-probe` CLI 用法

```bash
# 列出当前连接的 HID 设备与协议匹配结果（纯只读）
dist/battbar-probe list --json

# 查看指定设备的描述符、report shape 与被动输入帧
dist/battbar-probe inspect --device 24ae:1417 --watch 10 --json

# 校验 JSON 协议包 schema 与内联测试向量
dist/battbar-probe test Protocols/rapoo-24ae-07.json

# 发送单次已确认的查询帧（需显式加 --confirm-write）
dist/battbar-probe send --device 3554:fa09 --report-id 0x13 --hex "4a 00 ..." --type output --confirm-write --timeout 600
```

## 添加自定义 JSON 协议包

将验证通过的纯数据 `.json` 文件放入 `~/.config/battbar/protocols/`，然后在 BattBar 设置 →「设备与协议」点击「重新加载协议」即可生效。

- 快速上手与 Schema 说明：[Protocols/README.md](Protocols/README.md)
- AI 辅助适配工作流：[docs/AI-ADAPTATION-SKILL.md](docs/AI-ADAPTATION-SKILL.md)

## 目录结构

```text
BattBar/
├── Package.swift
├── Makefile
├── Sources/
│   ├── BattBarCore/          # 核心库（零 UI 依赖）
│   │   ├── Models/           # 数据模型与稳定设备 ID
│   │   ├── Config/           # config.json Schema、原子保存与目录监听
│   │   ├── Protocols/        # Tier-1 内置驱动与 Tier-2 JSON 协议引擎
│   │   ├── Transport/        # IOHIDManager 事件驱动传输、蓝牙/Apple 电源、ProbeIPC
│   │   └── Engine/           # 电量聚合、去重、低电量告警与抓包 Prompt 生成
│   ├── BattBarApp/           # 原生 macOS 应用
│   │   ├── App/              # 应用入口与 AppViewModel
│   │   ├── MenuBar/          # 状态栏视图、Liquid Glass 面板与图标
│   │   ├── Settings/         # 设置窗口、三车道编排、协议管理与配置编辑
│   │   └── Permissions/      # 输入监控拖拽授权引导窗口
│   └── BattBarProbeCLI/      # battbar-probe 诊断 CLI
├── Tests/BattBarCoreTests/   # 零依赖测试运行器（无需完整 Xcode）
├── Protocols/                # 19 个已验证 Tier-2 JSON 协议包
├── assets/icon/              # AppIcon 生成脚本
├── docs/                     # 规格、协议矩阵、AI 适配与签名文档
├── scripts/                  # 构建打包与本地证书脚本
└── .github/                  # CI 工作流与 Issue/PR 模板
```

## 致谢 Credits

协议研究与安全设计参考了以下开源项目（均采用 MIT 许可证）：

- [caigg188/BatteryHarbor](https://github.com/caigg188/BatteryHarbor) — 众多 2.4G 外设协议帧定义、测试向量及 macOS 26 玻璃面板视觉启发。
- [BatteryHub](https://github.com/nicklas/batteryhub)（参考文档）— 雷柏 `0x07` 充电位与 `06 A5 A3` 唤醒触发等实机验证结论。

## License

[MIT](LICENSE) © 2026 Pan Junjie
