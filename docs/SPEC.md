# BattBar V1 Specification

> **Status:** Locked V1 design (Phase 3 live HID auto-reading + Rapoo `0x07`).
> **Target:** macOS 14+ (primary runtime macOS 26 Tahoe), Swift 6, zero external dependencies.

## 1. Scope & Non-Goals

BattBar is a native macOS menu bar battery monitor for USB 2.4G wireless peripherals, Bluetooth accessories, AirPods, and MacBook battery.

### Included in V1
- **2-Tier Protocol Architecture:**
  - **Tier-1 Built-in Swift:** `AulaF75` (`0x3554:0xFA09`, Report `0x13`, 19B), `Compx` (`0x3554`, Report `0x08`, 16B), and `RapooPassive07` (`0x24AE`, `anyPID`, Report `0x07`, 18B passive payload inside secondary vendor collection).
  - **Tier-2 Pure-Data JSON Protocol Packs:** Loaded from bundled `Protocols/` and `~/.config/battbar/protocols/*.json` on startup and on manual `reloadProtocols()`. Supports `passiveInput` and `singleQuery` only.
- **Native Transports:** Event-driven `IOHIDManager` on a dedicated serial `CFRunLoop` thread (with open live channels, active `singleQuery` retries, and `StandardHIDBattery` Feature reads), `IOPowerSources` MacBook battery + `IOPSCopyPowerSourcesByType(0)` system accessories, Classic BT IORegistry `BatteryPercent`, and on-demand 5–8s `CoreBluetooth` AirPods `4C 00` / BLE GATT `0x180F`/`0x2A19` scan windows.
- **Unified `config.json`:** Single source of truth at `~/.config/battbar/config.json`.
- **4-Command `battbar-probe` CLI:** `list`, `inspect`, `send --confirm-write`, `test` with `DistributedNotificationCenter` pause/resume IPC and TTL lockfiles.
- **Layout A v2 Native Glass UI:** Borderless monochrome `native-minimal` menu bar (plus `pill`, `bar`, `stacked`), serene zero-scroll popover, and 4-tab Settings window (`状态栏编排`, `通用与提醒`, `设备与协议`, `config.json`).

### Explicitly Excluded from V1
- **NO Tier-3 external script adapters** (prevents TCC privilege inheritance and orphan HID-locking processes).
- **NO `DischargeHistory` / JSONL logging** (maintains `0 B/s` steady-state disk IO).
- **NO permanent `ProtocolWatcher`** (protocols load at startup + manual reload button).
- **NO `system_profiler` in polling paths.**
- **NO unverified HID write frames** sent to connected hardware.

## 2. Energy & Performance Budgets

| Metric | Target | Guardrail |
|---|---|---|
| Idle RAM | ≤ 25 MB | Lazy popover lifecycle; no history engine |
| Peak RAM (popover open) | ≤ 45 MB | Minimal view state; no cached media |
| Idle CPU | < 0.1% | Event-driven `IOHIDManager` matching/removal (no 10s enumeration) |
| Idle Wakeups | ≤ 2/min | Timers use `tolerance >= 10%` |
| Energy Impact | < 0.1 | On-demand 5–8s BLE scan window (`stopScan()` immediately after) |
| UI Redraws | Value-change only | Deduplicate `(percent, charging, full, online, earbuds)` before publishing |
| Steady-State Disk IO | 0 B/s | Atomic config write only on user edit |

## 3. Unified `config.json` Schema

Location: `~/.config/battbar/config.json`.

Stable `deviceId` format: `<transport>:<vid>:<pid>[:<slot>]` (e.g. `usb:3554:fa09`, `bt:046d:b034`, `bt:apple:airpods-01`, `sys:apple:macbook`).

```json
{
  "schemaVersion": 1,
  "menuBar": {
    "style": "native-minimal",
    "lowBatteryHighlight": true,
    "lanes": {
      "shown": ["usb:3554:fa09"],
      "popover": ["sys:apple:macbook"],
      "hidden": []
    }
  },
  "devices": {
    "usb:3554:fa09": { "alias": "狼蛛键盘", "icon": "keyboard" }
  },
  "general": {
    "launchAtLogin": false,
    "wakeAutoRefresh": true,
    "pollIntervalSeconds": 60
  },
  "alerts": {
    "lowBatteryEnabled": true,
    "lowBatteryThreshold": 20,
    "notifyOncePerDischarge": true,
    "muteWhileCharging": true
  },
  "protocols": {
    "externalJsonEnabled": true,
    "disabledIds": []
  }
}
```

Persistence guarantees:
1. Custom `Codable` preserves unknown top-level and nested JSON keys on round-trip save.
2. Atomic write via temp file + `fsync` + `rename`.
3. SHA-256 content-hash self-write suppression.
4. Parent-directory `DispatchSource` watcher (survives atomic `rename`).
5. Corrupt JSON retains last valid in-memory config and exposes `lastValidationError`.

## 4. Tier-2 Pure-Data JSON Protocol Pack

- Modes: `passiveInput`, `singleQuery`.
- Query payloads use unified `hex` string templates only (space-separated hex bytes).
- Checksum declares explicit `scope`: `beforeStrip` (raw frame including leading report ID) or `afterStrip` (payload after stripping report ID).
- Validation and inline fixture execution via `ProtocolPackTester` / `battbar-probe test <path>`.

## 5. `battbar-probe` CLI & IPC

| Command | Safety | Behavior |
|---|---|---|
| `battbar-probe list [--json]` | Read-only | Enumerate HID + Apple/BT devices with match decision and first unmet requirement. |
| `battbar-probe inspect [--device <id|vid:pid>] [--read-feature] [--watch <sec>] [--json]` | Read-only | Dump descriptor hex, report shapes, optional feature reports, or passive input frames. |
| `battbar-probe send --device <id|vid:pid> --report-id <hex> --hex <bytes> [--type output|feature] --confirm-write [--timeout <ms>]` | Explicit write | Hard-refuses if `BattBarApp` is running without `pauseAck`; always sends `resume` on exit. |
| `battbar-probe test <path/to/protocol.json>` | Offline | Validates schema and runs inline fixtures. |

IPC uses `DistributedNotificationCenter`:
- `com.battbar.probe.pause`
- `com.battbar.probe.pauseAck`
- `com.battbar.probe.resume`
- TTL lockfile: `~/Library/Caches/battbar/<vid>-<pid>.lock`

## 6. UI Layout A v2

- **Menu bar styles:** `native-minimal` (default borderless monochrome icon + tabular `%`), `pill`, `bar`, `stacked` (micro-icon over `%`). Calm static semantic color for low battery when `lowBatteryHighlight` is enabled.
- **Popover:** Grouped by `2.4G 无线` / `蓝牙` / `本机与 Apple`; click-to-expand technical drawer; AirPods L/R/Case tri-slot readout; footer with `设置 ⌘,` and `⋯` menu.
- **Settings (`780×580`):** 4 tabs — `状态栏编排`, `通用与提醒`, `设备与协议`, `config.json`.

## 7. Build, Packaging & Signing

`scripts/build-app.sh` (with optional `--install` to copy into `/Applications/BattBar.app`) builds `BattBar` and `battbar-probe`, packages `dist/BattBar.app` (`LSUIElement=true`, `NSBluetoothAlwaysUsageDescription`, `CFBundleIdentifier=com.battbar.app`, `CFBundleIconFile=AppIcon`, version `0.1.0`), copies `Protocols/` and `docs/AI-ADAPTATION-SKILL.md` into `Contents/Resources`, copies `battbar-probe` to `dist/battbar-probe` and `Contents/Helpers/battbar-probe`, and registers with LaunchServices.

Signing identity priority (so rebuilds/updates keep TCC Input Monitoring grants stable instead of resetting on every `cdhash` change):
1. Explicit `$BATTBAR_SIGN_IDENTITY`
2. First valid `Developer ID Application` identity (`--options runtime --timestamp`)
3. Local fixed `BattBar Local Dev` certificate created via `scripts/setup-dev-cert.sh` (`--timestamp=none`)
4. Ad-hoc `-` fallback only if none exist

See `docs/RELEASE-SIGNING.md` for local dev setup and production notarization workflow.
