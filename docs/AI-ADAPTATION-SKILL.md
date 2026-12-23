# BattBar AI Protocol Adaptation Skill

Use this guide when adding support for a new USB 2.4G wireless keyboard, mouse, or headset via a **Tier-2 pure-data JSON protocol pack**.

> **Safety Rules**
> - BattBar V1 does **not** run Tier-3 external scripts.
> - Always start with **read-only** inspection (`list`, `inspect`).
> - Never run `battbar-probe send --confirm-write` against real hardware unless the user explicitly approves sending a specific verified query frame.

## 1. The 4 `battbar-probe` Commands

1. **List connected devices & match decisions** (read-only, no device open):
   ```bash
   battbar-probe list --json
   ```
2. **Inspect descriptor, report shapes, optional feature reports, or passive input frames**:
   ```bash
   battbar-probe inspect --device <vid:pid> --read-feature --json
   battbar-probe inspect --device <vid:pid> --watch 10 --json
   ```
   If `BattBar.app` is running, `inspect` automatically requests a pause via `ProbeIPC` (`com.battbar.probe.pause`) and resumes on exit.
3. **Send a single verified frame** (explicit write, requires `--confirm-write`):
   ```bash
   battbar-probe send --device <vid:pid> --report-id 0x13 --hex "4a 00 ..." --type output --confirm-write --timeout 600
   ```
   Refuses to execute if `BattBar.app` is running and `pauseAck` is not received.
4. **Validate schema & run inline fixtures offline**:
   ```bash
   battbar-probe test ~/.config/battbar/protocols/<name>.json
   ```

## 2. Authoring a Tier-2 JSON Protocol Pack

Save verified packs to `~/.config/battbar/protocols/<vendor-model>.json`.
Draft files still awaiting live capture should end with `.draft.json` so `ProtocolPackLoader` skips them.

Required fields (`schemaVersion: 1`):
- `id`: unique dot-delimited identifier (e.g. `json.vendor.model`).
- `displayName`: human-readable name.
- `category`: `keyboard | mouse | earbuds | headphones | laptop | trackpad | gamepad | accessory`.
- `mode`: `passiveInput` (device pushes battery frames), `singleQuery` (one fixed Output `queryHex` request → one Input reply), or `featureQuery` (one fixed Feature `queryHex` request → wait `featureDelayMs` → read Feature reply).
- `match`: `vids`, optional `pids` / `anyPID`, `usagePage` or `usagePages`, `usage`, `interfaceNumber`, and `shapes` (`reportID`, `type`, `payloadLength`).
- `transport`: `reportID`, optional `allowedInputReports`, `queryHex` + `queryLength` (for `singleQuery` / `featureQuery`), `responseLength`, `featureDelayMs`, `pollIntervalSec`.
- `decode`:
  - `reportIDIncludedInBuffer`: `"auto"` | `"always"` | `"never"`
  - `expectedPayloadLengths`: array of payload byte counts (after report ID stripping)
  - `headerEquals`: list of `{ offset, mask?, value }`
  - `checksum`: optional `{ kind: "sumEquals" | "sumByteAt" | "xorByteAt", scope: "beforeStrip" | "afterStrip", start?, end?, targetOffset?, seed?, equals? }`
  - `percent`: `{ offset, mask?, validRange?, subtract?, multiply?, divide? }` (integer scaling: `((raw - subtract) * multiply + divide / 2) / divide`)
  - `charging` / `full` / `online`: optional `{ offset, mask?, equals? }`
- `fixtures`: inline test vectors verifying valid decodes and invalid-frame rejections.

## 3. Verify & Reload

1. Run `battbar-probe test ~/.config/battbar/protocols/<name>.json` and confirm every fixture passes.
2. In BattBar Settings → `设备与协议`, click **重新加载协议**.
3. If a device requires multi-step handshakes or conditional multi-mode rules (like AULA F75 cable mode), implement it in **Tier-1 Built-in Swift** (`Sources/BattBarCore/Protocols/BuiltInProtocols.swift`) instead of JSON.
