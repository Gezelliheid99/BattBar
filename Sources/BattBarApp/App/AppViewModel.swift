import AppKit
import BattBarCore
import Foundation
import Observation
import ServiceManagement
import UniformTypeIdentifiers

enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    case layout
    case general
    case protocols
    case config

    var id: String { rawValue }

    var title: String {
        switch self {
        case .layout: return "状态栏编排"
        case .general: return "通用与提醒"
        case .protocols: return "设备与协议"
        case .config: return "config.json"
        }
    }
}

@MainActor
@Observable
final class AppViewModel {
    let engine: BatteryEngine
    var onMenuBarLayoutChange: (() -> Void)?
    var onLowBatteryAlert: ((LowBatteryAlertEvent) -> Void)?
    var onRequestOpenSettings: (() -> Void)?
    var onRequestClosePopover: (() -> Void)?
    var onRequestOpenAuthGuide: (() -> Void)?

    var devices: [BatteryDeviceState] = []
    var unmatchedDevices: [HIDDeviceInfo] = []
    var protocols: [LoadedProtocolInfo] = []
    var config: BattBarConfig

    var hasInputMonitoringAccess: Bool = true
    var capturingDeviceKey: String?

    var isRefreshing: Bool = false
    var isReconnecting: Bool = false
    var expandedDeviceId: String?
    var selectedTab: SettingsTab = .layout

    var jsonDraft: String = ""
    var jsonDirty: Bool = false
    var jsonError: String?

    var statusToast: String?
    var statusToastIsError: Bool = false
    var loginItemMessage: String?

    private var toastTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var refreshAnimTask: Task<Void, Never>?
    private var lastPopoverRefreshAt: Date = .distantPast

    init(engine: BatteryEngine? = nil) {
        let resolvedEngine = engine ?? BatteryEngine(
            bundledProtocolsDirectory: Bundle.main.resourceURL?.appendingPathComponent("Protocols", isDirectory: true)
        )
        self.engine = resolvedEngine
        self.config = resolvedEngine.configStore.current
        self.devices = resolvedEngine.currentDevices
        self.unmatchedDevices = resolvedEngine.unmatchedDevices
        self.protocols = resolvedEngine.loadedProtocols
        self.hasInputMonitoringAccess = HIDEnumerator.hasInputMonitoringAccess()
        self.jsonDraft = (try? config.formattedJSON()) ?? "{}\n"

        resolvedEngine.setCallbacks(
            onDevicesChanged: { [weak self] newDevices in
                Task { @MainActor [weak self] in
                    self?.handleDevicesUpdated(newDevices)
                }
            },
            onProtocolsChanged: { [weak self] newProtocols in
                Task { @MainActor [weak self] in
                    self?.protocols = newProtocols
                }
            },
            onLowBatteryAlert: { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.onLowBatteryAlert?(event)
                }
            },
            onConfigChanged: { [weak self] newConfig, validationError in
                Task { @MainActor [weak self] in
                    self?.handleExternalConfigUpdate(newConfig, error: validationError)
                }
            },
            onUnmatchedDevicesChanged: { [weak self] newUnmatched in
                Task { @MainActor [weak self] in
                    self?.unmatchedDevices = newUnmatched
                }
            }
        )
    }

    func start() {
        refreshPermissionStatus()
        engine.start()
        devices = engine.currentDevices
        unmatchedDevices = engine.unmatchedDevices
        protocols = engine.loadedProtocols
        reconcileDeviceLanesIfNeeded()
        onMenuBarLayoutChange?()
    }

    func refreshPermissionStatus() {
        hasInputMonitoringAccess = HIDEnumerator.hasInputMonitoringAccess()
    }

    func requestInputMonitoringPermission() {
        onRequestClosePopover?()
        onRequestOpenAuthGuide?()
        engine.requestInputMonitoringPermission()
        refreshPermissionStatus()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func stop() {
        toastTask?.cancel()
        reconnectTask?.cancel()
        refreshAnimTask?.cancel()
        engine.stop()
    }

    // MARK: - Device Helpers

    var deviceMap: [String: BatteryDeviceState] {
        Dictionary(uniqueKeysWithValues: devices.map { ($0.deviceId, $0) })
    }

    func displayName(for device: BatteryDeviceState) -> String {
        if let alias = config.devices[device.deviceId]?.alias?.trimmingCharacters(in: .whitespacesAndNewlines),
           !alias.isEmpty {
            return alias
        }
        return device.name
    }

    func iconSymbol(for device: BatteryDeviceState) -> String {
        let overrideIcon = config.devices[device.deviceId]?.icon
        return DeviceIcons.symbolName(for: device.category, override: overrideIcon)
    }

    var shownDevices: [BatteryDeviceState] {
        let map = deviceMap
        return config.menuBar.lanes.shown.compactMap { map[$0] }
    }

    var popoverDevices: [BatteryDeviceState] {
        let map = deviceMap
        let orderedIds = config.menuBar.lanes.shown + config.menuBar.lanes.popover
        var seen = Set<String>()
        var result: [BatteryDeviceState] = []
        for id in orderedIds where seen.insert(id).inserted {
            if let dev = map[id] {
                result.append(dev)
            }
        }
        for dev in devices where !config.menuBar.lanes.hidden.contains(dev.deviceId) && seen.insert(dev.deviceId).inserted {
            result.append(dev)
        }
        return result
    }

    func devices(in lane: LaneKey) -> [BatteryDeviceState] {
        let map = deviceMap
        let ids = laneIds(lane)
        return ids.compactMap { map[$0] }
    }

    func laneIds(_ lane: LaneKey) -> [String] {
        switch lane {
        case .shown: return config.menuBar.lanes.shown
        case .popover: return config.menuBar.lanes.popover
        case .hidden: return config.menuBar.lanes.hidden
        }
    }

    var onlinePopoverCount: Int {
        popoverDevices.filter { $0.reading.online != false }.count
    }

    func isLowForAlert(_ device: BatteryDeviceState) -> Bool {
        guard config.alerts.lowBatteryEnabled else { return false }
        guard device.reading.online != false else { return false }
        if config.alerts.muteWhileCharging && device.reading.charging == true { return false }
        guard let pct = device.displayPercent else { return false }
        return pct < config.alerts.lowBatteryThreshold
    }

    func isLowForMenuBar(_ device: BatteryDeviceState) -> Bool {
        guard config.menuBar.lowBatteryHighlight else { return false }
        return isLowForAlert(device)
    }

    // MARK: - Refresh & Wake

    func refreshNow() {
        refreshPermissionStatus()
        isRefreshing = true
        engine.refreshNow()
        refreshAnimTask?.cancel()
        refreshAnimTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(720))
            self?.isRefreshing = false
        }
    }

    func refreshOnPopoverOpen() {
        let now = Date()
        guard now.timeIntervalSince(lastPopoverRefreshAt) >= 5.0 else { return }
        lastPopoverRefreshAt = now
        engine.refreshLightweight()
    }

    func handleSystemWake() {
        guard config.general.wakeAutoRefresh else { return }
        isReconnecting = true
        engine.handleSystemWake()
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            self?.isReconnecting = false
        }
    }

    // MARK: - Lane Ordering & Aliases

    func moveDevice(_ deviceId: String, to targetLane: LaneKey, insertIndex: Int? = nil) {
        var lanes = config.menuBar.lanes
        var adjustedIndex = insertIndex

        func removeFrom(_ arr: inout [String], isTarget: Bool) {
            if let fromIdx = arr.firstIndex(of: deviceId) {
                arr.remove(at: fromIdx)
                if isTarget, let idx = adjustedIndex, fromIdx < idx {
                    adjustedIndex = idx - 1
                }
            }
        }

        removeFrom(&lanes.shown, isTarget: targetLane == .shown)
        removeFrom(&lanes.popover, isTarget: targetLane == .popover)
        removeFrom(&lanes.hidden, isTarget: targetLane == .hidden)

        func insertInto(_ arr: inout [String]) {
            if let idx = adjustedIndex {
                let clamped = max(0, min(arr.count, idx))
                arr.insert(deviceId, at: clamped)
            } else {
                arr.append(deviceId)
            }
        }

        switch targetLane {
        case .shown: insertInto(&lanes.shown)
        case .popover: insertInto(&lanes.popover)
        case .hidden: insertInto(&lanes.hidden)
        }

        config.menuBar.lanes = lanes
        saveConfig()
    }

    func setDeviceAlias(_ deviceId: String, alias: String) {
        var override = config.devices[deviceId] ?? DeviceOverride()
        let trimmed = alias.trimmingCharacters(in: .newlines)
        override.alias = trimmed.isEmpty ? nil : trimmed
        config.devices[deviceId] = override
        saveConfig()
    }

    func setMenuBarStyle(_ style: MenuBarStyle) {
        config.menuBar.style = style
        saveConfig()
    }

    // MARK: - General & Alert Toggles

    func setLaunchAtLogin(_ enabled: Bool) {
        config.general.launchAtLogin = enabled
        saveConfig()
        applyLoginItemRegistration(enabled: enabled)
    }

    private func applyLoginItemRegistration(enabled: Bool) {
        let bundlePath = Bundle.main.bundleURL.path
        guard bundlePath.hasSuffix(".app") else {
            loginItemMessage = "当前以开发二进制运行；打包为 BattBar.app 并放入 /Applications 后方可注册开机自启。"
            return
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
                loginItemMessage = nil
                showToast("已开启开机自启", isError: false)
            } else {
                try SMAppService.mainApp.unregister()
                loginItemMessage = nil
                showToast("已关闭开机自启", isError: false)
            }
        } catch {
            loginItemMessage = "无法更新开机自启状态：\(error.localizedDescription)（请确认应用位于 /Applications）"
        }
    }

    func setWakeAutoRefresh(_ enabled: Bool) {
        config.general.wakeAutoRefresh = enabled
        saveConfig()
    }

    func setPollInterval(_ seconds: Int) {
        config.general.pollIntervalSeconds = seconds
        saveConfig()
    }

    func setLowBatteryEnabled(_ enabled: Bool) {
        config.alerts.lowBatteryEnabled = enabled
        saveConfig()
    }

    func setLowBatteryThreshold(_ threshold: Int) {
        config.alerts.lowBatteryThreshold = max(5, min(40, threshold))
        saveConfig()
    }

    func setLowBatteryHighlight(_ enabled: Bool) {
        config.menuBar.lowBatteryHighlight = enabled
        saveConfig()
    }

    func setNotifyOncePerDischarge(_ enabled: Bool) {
        config.alerts.notifyOncePerDischarge = enabled
        saveConfig()
    }

    func setMuteWhileCharging(_ enabled: Bool) {
        config.alerts.muteWhileCharging = enabled
        saveConfig()
    }

    // MARK: - Protocols

    func toggleProtocol(id: String, enabled: Bool) {
        var disabled = Set(config.protocols.disabledIds)
        if enabled {
            disabled.remove(id)
        } else {
            disabled.insert(id)
        }
        config.protocols.disabledIds = disabled.sorted()
        saveConfig()
    }

    func reloadProtocols() {
        engine.reloadProtocols()
        protocols = engine.loadedProtocols
        showToast("已重新加载 \(protocols.count) 个协议", isError: false)
    }

    func openProtocolsDirectory() {
        let dir = ProtocolPackLoader.defaultUserDirectoryURL
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    func importProtocolJSON() {
        let panel = NSOpenPanel()
        panel.title = "导入 BattBar JSON 协议包"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let selectedURL = panel.url else { return }

        let result = ProtocolPackTester.testFile(at: selectedURL)
        if !result.isPassing {
            let reason: String
            if !result.schemaErrors.isEmpty {
                reason = result.schemaErrors.joined(separator: "；")
            } else {
                let failed = result.fixtureResults.filter { !$0.passed }.map { "\($0.name): \($0.detail)" }
                reason = failed.joined(separator: "；")
            }
            showToast("协议校验失败：\(reason)", isError: true)
            return
        }

        let userDir = ProtocolPackLoader.defaultUserDirectoryURL
        do {
            try FileManager.default.createDirectory(at: userDir, withIntermediateDirectories: true)
            let destURL = userDir.appendingPathComponent(selectedURL.lastPathComponent)
            if FileManager.default.fileExists(atPath: destURL.path) {
                try FileManager.default.removeItem(at: destURL)
            }
            try FileManager.default.copyItem(at: selectedURL, to: destURL)
            engine.reloadProtocols()
            protocols = engine.loadedProtocols
            showToast("已导入并验证：\(selectedURL.lastPathComponent)", isError: false)
        } catch {
            showToast("导入失败：\(error.localizedDescription)", isError: true)
        }
    }

    func importProtocolFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              let data = raw.data(using: .utf8) else {
            showToast("剪贴板中没有可用的 JSON 文本", isError: true)
            return
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("battbar-clipboard-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        do {
            try data.write(to: tempURL, options: .atomic)
            let result = ProtocolPackTester.testFile(at: tempURL)
            if !result.isPassing {
                let reason: String
                if !result.schemaErrors.isEmpty {
                    reason = result.schemaErrors.joined(separator: "；")
                } else {
                    let failed = result.fixtureResults.filter { !$0.passed }.map { "\($0.name): \($0.detail)" }
                    reason = failed.joined(separator: "；")
                }
                showToast("剪贴板协议校验失败：\(reason)", isError: true)
                return
            }

            let pack = try JSONDecoder().decode(ProtocolPack.self, from: data)
            let userDir = ProtocolPackLoader.defaultUserDirectoryURL
            try FileManager.default.createDirectory(at: userDir, withIntermediateDirectories: true)
            let fileName = "\(pack.id).json"
            let destURL = userDir.appendingPathComponent(fileName)
            try data.write(to: destURL, options: .atomic)
            engine.reloadProtocols()
            protocols = engine.loadedProtocols
            showToast("已从剪贴板导入并验证：\(fileName)", isError: false)
        } catch {
            showToast("剪贴板导入失败：\(error.localizedDescription)", isError: true)
        }
    }

    func captureAndCopyAdaptationPrompt(for device: HIDDeviceInfo) {
        let key = device.deviceId
        guard capturingDeviceKey == nil else { return }
        capturingDeviceKey = key
        let engineRef = engine
        let vid = device.vendorID
        let pid = device.productID

        Task.detached(priority: .userInitiated) {
            let prompt = engineRef.captureAdaptationPrompt(vendorID: vid, productID: pid, watchSeconds: 4.0)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(prompt, forType: .string)
                self.capturingDeviceKey = nil
                self.showToast("已采集设备信息并复制到剪贴板，直接粘贴给 AI 即可", isError: false)
            }
        }
    }

    // MARK: - Config JSON Editor

    func updateJsonDraft(_ text: String) {
        jsonDraft = text
        let formatted = (try? config.formattedJSON()) ?? ""
        jsonDirty = text != formatted
    }

    func revertJsonDraft() {
        jsonDraft = (try? config.formattedJSON()) ?? "{}\n"
        jsonDirty = false
        jsonError = nil
        showToast("已还原为当前生效配置", isError: false)
    }

    func applyJsonDraft() {
        // Validate syntax, schema, duplicates, and warn on unknown device IDs
        guard let data = jsonDraft.data(using: .utf8) else {
            jsonError = "无法编码为 UTF-8 文本"
            return
        }
        do {
            let decoded = try BattBarConfig.decodeJSON(from: data)
            let knownIds = Set(devices.map(\.deviceId))
            if !knownIds.isEmpty {
                let unknownLaneIds = decoded.menuBar.lanes.allIds.filter { !knownIds.contains($0) && !config.menuBar.lanes.allIds.contains($0) }
                if !unknownLaneIds.isEmpty {
                    jsonError = "lanes 中存在未识别的设备 ID：\(unknownLaneIds.joined(separator: ", "))"
                    return
                }
            }
            let applied = try engine.configStore.applyRawJSON(jsonDraft)
            config = applied
            jsonDraft = (try? applied.formattedJSON()) ?? jsonDraft
            jsonDirty = false
            jsonError = nil
            onMenuBarLayoutChange?()
            showToast("已应用并保存 config.json", isError: false)
        } catch {
            jsonError = error.localizedDescription
        }
    }

    func revealConfigInFinder() {
        let url = engine.configStore.configURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? engine.configStore.save(config)
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openConfigInExternalEditor() {
        let url = engine.configStore.configURL
        if !FileManager.default.fileExists(atPath: url.path) {
            try? engine.configStore.save(config)
        }
        NSWorkspace.shared.open(url)
    }

    func copyToClipboard(_ text: String, label: String = "已复制命令") {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showToast(label, isError: false)
    }

    func showToast(_ message: String, isError: Bool) {
        statusToast = message
        statusToastIsError = isError
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            self?.statusToast = nil
        }
    }

    // MARK: - Internal

    private func saveConfig() {
        do {
            try engine.configStore.save(config)
            if !jsonDirty {
                jsonDraft = (try? config.formattedJSON()) ?? jsonDraft
            }
            jsonError = nil
            onMenuBarLayoutChange?()
        } catch {
            jsonError = error.localizedDescription
            showToast("保存配置失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func handleDevicesUpdated(_ newDevices: [BatteryDeviceState]) {
        devices = newDevices
        reconcileDeviceLanesIfNeeded()
        onMenuBarLayoutChange?()
    }

    private func handleExternalConfigUpdate(_ newConfig: BattBarConfig, error: String?) {
        config = newConfig
        if let error {
            jsonError = "外部配置文件校验失败（已保留上一有效配置）：\(error)"
        } else {
            jsonError = nil
            if !jsonDirty {
                jsonDraft = (try? newConfig.formattedJSON()) ?? jsonDraft
            }
        }
        onMenuBarLayoutChange?()
    }

    private func reconcileDeviceLanesIfNeeded() {
        let activeIds = Set(devices.map(\.deviceId))
        var changed = false

        let legacyInShown = config.menuBar.lanes.shown.contains { AirPodsIdentity.isLegacyAirPodsSplitDeviceId($0) && !activeIds.contains($0) }
        let legacyInPopover = config.menuBar.lanes.popover.contains { AirPodsIdentity.isLegacyAirPodsSplitDeviceId($0) && !activeIds.contains($0) }
        let legacyInHidden = config.menuBar.lanes.hidden.contains { AirPodsIdentity.isLegacyAirPodsSplitDeviceId($0) && !activeIds.contains($0) }
        let hasDeadLegacy = legacyInShown || legacyInPopover || legacyInHidden

        if hasDeadLegacy {
            let oldShownCount = config.menuBar.lanes.shown.count
            let oldPopoverCount = config.menuBar.lanes.popover.count
            let oldHiddenCount = config.menuBar.lanes.hidden.count
            config.menuBar.lanes.shown.removeAll { AirPodsIdentity.isLegacyAirPodsSplitDeviceId($0) && !activeIds.contains($0) }
            config.menuBar.lanes.popover.removeAll { AirPodsIdentity.isLegacyAirPodsSplitDeviceId($0) && !activeIds.contains($0) }
            config.menuBar.lanes.hidden.removeAll { AirPodsIdentity.isLegacyAirPodsSplitDeviceId($0) && !activeIds.contains($0) }
            if config.menuBar.lanes.shown.count != oldShownCount ||
                config.menuBar.lanes.popover.count != oldPopoverCount ||
                config.menuBar.lanes.hidden.count != oldHiddenCount {
                changed = true
            }
        }

        let assigned = Set(config.menuBar.lanes.allIds)
        for device in devices where !assigned.contains(device.deviceId) {
            if device.deviceId.hasPrefix("bt:apple:airpods:"), hasDeadLegacy {
                if legacyInShown {
                    config.menuBar.lanes.shown.append(device.deviceId)
                } else if legacyInPopover {
                    config.menuBar.lanes.popover.append(device.deviceId)
                } else {
                    config.menuBar.lanes.hidden.append(device.deviceId)
                }
            } else if config.menuBar.lanes.shown.count < 2 && device.transport == .usb24g {
                config.menuBar.lanes.shown.append(device.deviceId)
            } else {
                config.menuBar.lanes.popover.append(device.deviceId)
            }
            changed = true
        }
        if changed {
            saveConfig()
        }
    }
}
