# Changelog

All notable changes to BattBar will be documented in this file.

## [0.1.2] - 2026-12-24

### Changed
- fix(airpods): merge multi-source readings, show case charging, and refine tri-column UI
- docs(contributing): document macOS SDK compile-time compatibility rule

## [0.1.1] - 2026-12-23

### Changed
- ci(release): fix macOS 15 SDK build and add auto-bump DMG release workflow
- feat(icon): adopt Aurora Energy Pulse app icon
- feat: initial open-source release of BattBar with 19 verified protocol packs

## [0.1.0] - 2026-12-23

### Added
- Native macOS 14+ (SwiftUI + AppKit) menu bar battery monitor with macOS 26 Liquid Glass status panel (`StatusPanelWindow`).
- Two-tier protocol architecture: Tier-1 built-in Swift drivers + Tier-2 pure-data JSON protocol packs (no external script execution).
- Extended Tier-2 `ProtocolPack` schema (`schemaVersion: 1`, backward compatible) with `featureQuery`, `usagePages`, `interfaceNumber`, `featureDelayMs`, `responseLength`, and integer linear scaling (`subtract`/`multiply`/`divide`).
- **19 verified pure-data JSON protocol packs** covering AULA, Rapoo, Compx (Pulsar/VXE/VGN/ATK/Corsair/Hitscan), Keychron, ASUS ROG, ATK/VGN (Evision), MCHOSE, YJX, SteelSeries, Glorious/LAMZU/WLmouse, Endgame Gear, VAXEE, Nordic Dongle, and Razer HyperSpeed.
- Expanded `CompxProtocol` Tier-1 matching across all 5 verified VIDs (`0x3554`, `0x373B`, `0x3710`, `0x1B1C`, `0x3770`).
- Reusable 4-command `battbar-probe` CLI (`list`, `inspect`, `send --confirm-write`, `test`) with `ProbeIPC` coordination.
- Drag-and-drop Input Monitoring permission guide (`InputMonitoringGuidePanel`) with race-free relaunch and stable local dev signing (`scripts/setup-dev-cert.sh`).
- Snug-style 3-lane menu bar layout editor and live-reloading `~/.config/battbar/config.json` store.
- Open-source repository layout, `Makefile`, GitHub Actions macOS CI, Issue/PR templates, and MIT license.
