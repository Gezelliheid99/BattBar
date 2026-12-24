import Foundation

public struct LowBatteryAlertEvent: Equatable, Sendable {
    public var deviceId: String
    public var deviceName: String
    public var percent: Int
    public var threshold: Int

    public init(deviceId: String, deviceName: String, percent: Int, threshold: Int) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.percent = percent
        self.threshold = threshold
    }
}

public final class BatteryEngine: @unchecked Sendable {
    public let configStore: ConfigStore
    public let probeIPC: ProbeIPC
    public let hidMonitor: HIDTransportMonitor
    public let bleScanner: OnDemandBLEScanner
    public let bleFreshnessSeconds: TimeInterval

    private let powerSourcesObserver = IOPowerSourcesObserver()
    private let lock = NSLock()
    private var devicesById: [String: BatteryDeviceState] = [:]
    private var lastDedupById: [String: BatteryDeviceState.DedupKey] = [:]
    private var lastSeenAtById: [String: Date] = [:]
    private var iopsAirPodsById: [String: BatteryDeviceState] = [:]
    private var bleAirPodsById: [String: (state: BatteryDeviceState, lastSeen: Date)] = [:]
    private var iopsNotifyDebounceItem: DispatchWorkItem?
    private var matchedInfoById: [String: HIDDeviceInfo] = [:]
    private var matchedProtocolById: [String: DeviceMatchDecision] = [:]
    private var unmatchedById: [String: HIDDeviceInfo] = [:]
    private var alertedDeviceIds = Set<String>()
    private var loadedJsonPacks: [LoadedProtocolPack] = []
    private var protocolLoadErrors: [LoadedProtocolInfo] = []
    private var pollTimer: DispatchSourceTimer?
    private var bleTimer: DispatchSourceTimer?
    private let timerQueue = DispatchQueue(label: "com.battbar.engine.timers", qos: .utility)
    private let queryQueue = DispatchQueue(label: "com.battbar.engine.query", qos: .utility)

    private var onDevicesChanged: (@Sendable ([BatteryDeviceState]) -> Void)?
    private var onProtocolsChanged: (@Sendable ([LoadedProtocolInfo]) -> Void)?
    private var onLowBatteryAlert: (@Sendable (LowBatteryAlertEvent) -> Void)?
    private var onConfigChanged: (@Sendable (BattBarConfig, String?) -> Void)?
    private var onUnmatchedDevicesChanged: (@Sendable ([HIDDeviceInfo]) -> Void)?

    private let bundledProtocolsDirectory: URL?
    private let userProtocolsDirectory: URL

    public init(
        configStore: ConfigStore = ConfigStore(),
        probeIPC: ProbeIPC = ProbeIPC(),
        bundledProtocolsDirectory: URL? = nil,
        userProtocolsDirectory: URL = ProtocolPackLoader.defaultUserDirectoryURL,
        bleFreshnessSeconds: TimeInterval = 15 * 60
    ) {
        self.configStore = configStore
        self.probeIPC = probeIPC
        self.hidMonitor = HIDTransportMonitor()
        self.bleScanner = OnDemandBLEScanner()
        self.bleFreshnessSeconds = bleFreshnessSeconds
        self.bundledProtocolsDirectory = bundledProtocolsDirectory
        self.userProtocolsDirectory = userProtocolsDirectory

        self.bleScanner.setUpdateHandler { [weak self] state in
            if state.protocolId == "builtin.apple.airpods-ble" {
                self?.handleBLEAirPodsUpdate(state)
            } else {
                self?.upsertDevice(state)
            }
        }
        self.configStore.setChangeHandler { [weak self] config, err in
            self?.handleConfigChange(config, error: err)
        }
        self.configureHIDMonitor()
        self.reloadProtocols()
    }

    deinit {
        stop()
    }

    public func setCallbacks(
        onDevicesChanged: (@Sendable ([BatteryDeviceState]) -> Void)? = nil,
        onProtocolsChanged: (@Sendable ([LoadedProtocolInfo]) -> Void)? = nil,
        onLowBatteryAlert: (@Sendable (LowBatteryAlertEvent) -> Void)? = nil,
        onConfigChanged: (@Sendable (BattBarConfig, String?) -> Void)? = nil,
        onUnmatchedDevicesChanged: (@Sendable ([HIDDeviceInfo]) -> Void)? = nil
    ) {
        lock.withLock {
            self.onDevicesChanged = onDevicesChanged
            self.onProtocolsChanged = onProtocolsChanged
            self.onLowBatteryAlert = onLowBatteryAlert
            self.onConfigChanged = onConfigChanged
            self.onUnmatchedDevicesChanged = onUnmatchedDevicesChanged
        }
    }

    public var currentDevices: [BatteryDeviceState] {
        lock.withLock { sortedDevicesLocked() }
    }

    public var unmatchedDevices: [HIDDeviceInfo] {
        lock.withLock { sortedUnmatchedLocked() }
    }

    public var loadedProtocols: [LoadedProtocolInfo] {
        lock.withLock { buildProtocolListLocked() }
    }

    public func requestInputMonitoringPermission() {
        HIDEnumerator.requestInputMonitoringAccess()
    }

    /// Safely runs a read-only descriptor dump + short passive input capture for a device
    /// (temporarily pausing its open channel in `hidMonitor`, then resuming) and returns a
    /// ready-to-paste AI prompt containing VID/PID, descriptor hex, shapes, frames, and JSON schema.
    public func captureAdaptationPrompt(vendorID: UInt16, productID: UInt16, watchSeconds: TimeInterval = 4.0) -> String {
        let vidPid = String(format: "%04x:%04x", vendorID, productID)
        hidMonitor.pauseDevice(vendorID: vendorID, productID: productID)
        defer { hidMonitor.resumeAllPaused() }

        let handles = HIDEnumerator.findMatchingHandles(vendorID: vendorID, productID: productID)
        var lines: [String] = [
            "请帮我为以下外设编写一个 BattBar Tier-2 JSON 协议包（纯数据，禁止脚本）：",
            "",
            "- 目标设备：`\(vidPid)`",
            "- 采样时长：`\(String(format: "%.1f", max(0.5, watchSeconds)))s`（纯被动监听，ZERO 写入）",
            ""
        ]

        if handles.isEmpty {
            lines.append("未找到连接的 HID 接口（请确认设备已插上并处于唤醒状态）。")
        }

        for (info, device) in handles {
            let iface = info.interfaceNumber.map { "if\($0)" } ?? "if?"
            let shapes = HIDReportMatcher.parseShapes(info.reportDescriptor)
            let isVendor = info.usagePage >= 0xFF00 || HIDEnumerator.reportDescriptorDeclaresVendorUsagePage(info.reportDescriptor)
            lines.append("### 接口 \(iface) — \(info.product ?? "Unknown")")
            lines.append("- Transport: `\(info.transport)`")
            lines.append("- PrimaryUsage: `\(String(format: "0x%04X:0x%04X", info.usagePage, info.usage))`")
            lines.append("- HasVendorUsagePage: `\(isVendor)`")
            if !info.batteryElements.isEmpty {
                let elems = info.batteryElements.map {
                    String(format: "page=0x%04X usage=0x%04X rid=0x%02X range=%d..%d", $0.usagePage, $0.usage, $0.reportID, $0.logicalMinimum, $0.logicalMaximum)
                }.joined(separator: "; ")
                lines.append("- StandardBatteryElements: \(elems)")
            }
            if !shapes.isEmpty {
                let shapeStr = shapes.map {
                    String(format: "id=0x%02X type=%@ len=%dB", $0.reportID, $0.type, $0.byteLength)
                }.joined(separator: ", ")
                lines.append("- ReportShapes: \(shapeStr)")
            }
            if !info.reportDescriptor.isEmpty {
                let descHex = HexCoding.encode([UInt8](info.reportDescriptor))
                lines.append("- ReportDescriptor (\(info.reportDescriptor.count)B): `\(descHex)`")
            }

            if isVendor {
                let box = CapturedFramesBox()
                let rc = HIDEnumerator.watchInputReports(device: device, duration: max(0.5, watchSeconds)) { frame in
                    box.append(frame)
                }
                let frames = box.snapshot()
                if rc != kIOReturnSuccess {
                    lines.append("- PassiveCaptureError: `IOReturn \(rc)`（如为权限不足，请在系统设置→隐私与安全性→输入监控中开启 BattBar）")
                } else if frames.isEmpty {
                    lines.append("- CapturedFrames: 0（抓包期间请轻动鼠标或按键盘唤醒设备）")
                } else {
                    lines.append("- CapturedFrames (\(frames.count) 条，最多展示 20 条):")
                    for frame in frames.prefix(20) {
                        lines.append(String(format: "  - rid=0x%02X (%dB): `%@`", frame.reportID, frame.data.count, HexCoding.encode([UInt8](frame.data))))
                    }
                }
            }
            lines.append("")
        }

        lines.append("""
        ### BattBar Tier-2 JSON Protocol Schema (schemaVersion: 1)
        ```json
        {
          "schemaVersion": 1,
          "id": "json.<vendor>.<model>",
          "displayName": "<设备名称>",
          "category": "mouse | keyboard | headphones | gamepad | accessory",
          "mode": "passiveInput | singleQuery",
          "match": {
            "vids": ["0xXXXX"],
            "pids": ["0xXXXX"],
            "anyPID": false,
            "shapes": [{ "reportID": "0xXX", "type": "input", "payloadLength": 18 }]
          },
          "transport": {
            "reportID": "0xXX",
            "allowedInputReports": ["0xXX"],
            "pollIntervalSec": 60
          },
          "decode": {
            "reportIDIncludedInBuffer": "auto",
            "expectedPayloadLengths": [18],
            "headerEquals": [{ "offset": 0, "mask": "0xF0", "value": "0x20" }],
            "percent": { "offset": 7, "validRange": [1, 100] }
          },
          "fixtures": [
            { "name": "real-frame", "reportID": "0xXX", "hex": "...", "expectValid": true, "expectedPercent": 50 }
          ]
        }
        ```
        请输出完整 JSON 并保存至 `~/.config/battbar/protocols/`，随后用 `battbar-probe test <path>` 校验。
        """)
        return lines.joined(separator: "\n")
    }

    public func start() {
        configStore.startWatching()
        probeIPC.startListening(
            onPause: { [weak self] vid, pid, _, _ in
                self?.hidMonitor.pauseDevice(vendorID: vid, productID: pid)
            },
            onResume: { [weak self] _ in
                self?.hidMonitor.resumeAllPaused()
            }
        )
        powerSourcesObserver.start { [weak self] in
            self?.schedulePowerSourcesRefresh()
        }
        hidMonitor.start()
        refreshNow()
        rescheduleTimers()
    }

    public func stop() {
        let debounce = lock.withLock { () -> DispatchWorkItem? in
            pollTimer?.cancel()
            pollTimer = nil
            bleTimer?.cancel()
            bleTimer = nil
            let item = iopsNotifyDebounceItem
            iopsNotifyDebounceItem = nil
            return item
        }
        debounce?.cancel()
        powerSourcesObserver.stop()
        bleScanner.stop()
        hidMonitor.stop()
        probeIPC.stopListening()
        configStore.stopWatching()
    }

    public func reloadProtocols() {
        let cfg = configStore.current
        let result = ProtocolPackLoader.loadAll(
            bundledDirectory: bundledProtocolsDirectory,
            userDirectory: userProtocolsDirectory,
            includeExternal: cfg.protocols.externalJsonEnabled
        )
        let (infos, cb) = lock.withLock { () -> ([LoadedProtocolInfo], (@Sendable ([LoadedProtocolInfo]) -> Void)?) in
            loadedJsonPacks = result.packs
            protocolLoadErrors = result.errors
            return (buildProtocolListLocked(), onProtocolsChanged)
        }
        cb?(infos)
    }

    public func refreshNow() {
        refreshSystemAndBluetoothSources()
        bleScanner.updateKnownNames(PairedBluetoothAllowlist.readPairedNames())
        hidMonitor.ensureChannelsOpen()
        refreshActiveHIDChannels()
        bleScanner.triggerScanWindow(duration: 12.0)
    }

    public func refreshLightweight() {
        refreshSystemAndBluetoothSources()
        bleScanner.updateKnownNames(PairedBluetoothAllowlist.readPairedNames())
        bleScanner.triggerScanWindow(duration: 12.0)
    }

    private func refreshSystemAndBluetoothSources(now: Date = Date()) {
        if let mac = ApplePowerSourceReader.readMacBookBattery() {
            upsertDevice(mac)
        }
        ingestSystemAccessorySnapshot(SystemAccessoryPowerSourceReader.readDevices(), now: now)
        ingestClassicBluetoothSnapshot(ClassicBluetoothIORegistryReader.readDevices(), now: now)
        expireStaleBLEReadings(now: now)
    }

    private func schedulePowerSourcesRefresh() {
        let item = DispatchWorkItem { [weak self] in
            self?.refreshSystemAndBluetoothSources()
        }
        lock.withLock {
            iopsNotifyDebounceItem?.cancel()
            iopsNotifyDebounceItem = item
        }
        timerQueue.asyncAfter(deadline: .now() + .milliseconds(250), execute: item)
    }

    /// Processes a full BLE AirPods advertisement update, merging it with any active IOPS reading.
    public func handleBLEAirPodsUpdate(_ state: BatteryDeviceState) {
        lock.withLock {
            bleAirPodsById[state.deviceId] = (state: state, lastSeen: state.updatedAt)
        }
        reconcileAirPods(ids: [state.deviceId], now: state.updatedAt)
    }

    /// Ingests a complete snapshot of system accessories from `IOPSCopyPowerSourcesByType(0)`.
    /// AirPods are reconciled with BLE readings; missing non-AirPods accessories transition offline.
    public func ingestSystemAccessorySnapshot(_ devices: [BatteryDeviceState], now: Date = Date()) {
        var newAirPods: [String: BatteryDeviceState] = [:]
        var others: [BatteryDeviceState] = []
        for dev in devices {
            if dev.category == .earbuds {
                newAirPods[dev.deviceId] = dev
            } else {
                others.append(dev)
            }
        }

        let affectedAirPodsIds = lock.withLock { () -> Set<String> in
            let oldKeys = Set(iopsAirPodsById.keys)
            iopsAirPodsById = newAirPods
            return oldKeys.union(newAirPods.keys).union(bleAirPodsById.keys)
        }
        reconcileAirPods(ids: affectedAirPodsIds, now: now)

        var seenOtherIds = Set<String>()
        for dev in others {
            seenOtherIds.insert(dev.deviceId)
            upsertDevice(dev)
        }

        let missingOthers = lock.withLock { () -> [BatteryDeviceState] in
            devicesById.values.compactMap { existing in
                guard existing.protocolId == "builtin.apple.iops-accessory",
                      existing.category != .earbuds,
                      !seenOtherIds.contains(existing.deviceId),
                      existing.reading.online != false else {
                    return nil
                }
                return existing
            }
        }
        for var offline in missingOthers {
            offline.reading.online = false
            offline.reading.charging = nil
            offline.reading.full = nil
            offline.updatedAt = now
            upsertDevice(offline)
        }
    }

    /// Ingests a complete snapshot of Classic Bluetooth HID devices from IORegistry.
    /// Previously seen devices missing from the snapshot transition offline.
    public func ingestClassicBluetoothSnapshot(_ devices: [BatteryDeviceState], now: Date = Date()) {
        var seenIds = Set<String>()
        for dev in devices {
            seenIds.insert(dev.deviceId)
            upsertDevice(dev)
        }

        let missing = lock.withLock { () -> [BatteryDeviceState] in
            devicesById.values.compactMap { existing in
                guard existing.protocolId == "builtin.bt.ioregistry",
                      !seenIds.contains(existing.deviceId),
                      existing.reading.online != false else {
                    return nil
                }
                return existing
            }
        }
        for var offline in missing {
            offline.reading.online = false
            offline.reading.charging = nil
            offline.reading.full = nil
            offline.updatedAt = now
            upsertDevice(offline)
        }
    }

    /// Marks stale BLE AirPods and BLE GATT devices offline once their last seen time exceeds `bleFreshnessSeconds`.
    public func expireStaleBLEReadings(now: Date = Date()) {
        let airPodsIds = lock.withLock { Set(bleAirPodsById.keys) }
        reconcileAirPods(ids: airPodsIds, now: now)

        let staleGatt = lock.withLock { () -> [BatteryDeviceState] in
            devicesById.values.compactMap { existing in
                guard existing.protocolId == "builtin.ble.gatt-bas",
                      existing.reading.online != false,
                      let lastSeen = lastSeenAtById[existing.deviceId],
                      now.timeIntervalSince(lastSeen) > bleFreshnessSeconds else {
                    return nil
                }
                return existing
            }
        }
        for var offline in staleGatt {
            offline.reading.online = false
            offline.reading.charging = nil
            offline.reading.full = nil
            offline.updatedAt = now
            upsertDevice(offline)
        }
    }

    private func reconcileAirPods(ids: Set<String>, now: Date) {
        guard !ids.isEmpty else { return }
        var updates: [BatteryDeviceState] = []

        lock.withLock {
            for id in ids {
                let iops = iopsAirPodsById[id]
                let bleEntry = bleAirPodsById[id]
                let bleFresh = bleEntry.map { now.timeIntervalSince($0.lastSeen) <= bleFreshnessSeconds } ?? false

                if let iops, bleFresh, let bleEntry {
                    let ble = bleEntry.state
                    let leftPercent = ble.earbuds?.leftPercent ?? iops.earbuds?.leftPercent
                    let leftCharging = (ble.earbuds?.leftPercent != nil) ? ble.earbuds?.leftCharging : iops.earbuds?.leftCharging
                    let rightPercent = ble.earbuds?.rightPercent ?? iops.earbuds?.rightPercent
                    let rightCharging = (ble.earbuds?.rightPercent != nil) ? ble.earbuds?.rightCharging : iops.earbuds?.rightCharging

                    let useIopsCase = (iops.earbuds?.casePercent != nil) && (iops.updatedAt >= bleEntry.lastSeen)
                    let casePercent: Int?
                    let caseCharging: Bool?
                    if useIopsCase {
                        casePercent = iops.earbuds?.casePercent
                        caseCharging = iops.earbuds?.caseCharging
                    } else if ble.earbuds?.casePercent != nil {
                        casePercent = ble.earbuds?.casePercent
                        caseCharging = ble.earbuds?.caseCharging
                    } else {
                        casePercent = iops.earbuds?.casePercent
                        caseCharging = iops.earbuds?.caseCharging
                    }

                    let mergedEarbuds = EarbudBattery(
                        leftPercent: leftPercent,
                        leftCharging: leftCharging,
                        rightPercent: rightPercent,
                        rightCharging: rightCharging,
                        casePercent: casePercent,
                        caseCharging: caseCharging,
                        lidOpen: ble.earbuds?.lidOpen
                    )
                    let headline = mergedEarbuds.lowestBudPercent ?? iops.reading.percent ?? mergedEarbuds.casePercent
                    let charging = AirPodsIdentity.anyCharging(
                        mergedEarbuds.leftCharging,
                        mergedEarbuds.rightCharging,
                        mergedEarbuds.caseCharging,
                        iops.reading.charging
                    )
                    let merged = BatteryDeviceState(
                        deviceId: id,
                        name: iops.name,
                        category: .earbuds,
                        transport: .bluetooth,
                        vendorID: iops.vendorID ?? ble.vendorID ?? 0x004C,
                        productID: iops.productID ?? ble.productID,
                        reading: BatteryReading(
                            percent: headline,
                            charging: charging,
                            full: (charging == true) ? false : iops.reading.full,
                            online: true
                        ),
                        earbuds: mergedEarbuds,
                        protocolId: "builtin.apple.airpods-merged",
                        protocolTier: .builtIn,
                        updatedAt: max(iops.updatedAt, bleEntry.lastSeen)
                    )
                    updates.append(merged)
                } else if let iops {
                    updates.append(iops)
                } else if bleFresh, let bleEntry {
                    updates.append(bleEntry.state)
                } else if let existing = devicesById[id], existing.reading.online != false {
                    var offline = existing
                    offline.reading.online = false
                    offline.reading.charging = nil
                    offline.reading.full = nil
                    if var earbuds = offline.earbuds {
                        earbuds.leftCharging = nil
                        earbuds.rightCharging = nil
                        earbuds.caseCharging = nil
                        offline.earbuds = earbuds
                    }
                    offline.updatedAt = now
                    updates.append(offline)
                }
            }
        }

        for state in updates {
            upsertDevice(state)
        }
    }

    public func handleSystemWake() {
        guard configStore.current.general.wakeAutoRefresh else { return }
        refreshNow()
    }

    public func matchDevice(_ info: HIDDeviceInfo) -> DeviceMatchDecision {
        let disabled = Set(configStore.current.protocols.disabledIds)
        if let builtIn = BuiltInProtocolCatalog.match(info, disabledIds: disabled) {
            return builtIn
        }
        let packs = lock.withLock { loadedJsonPacks }
        var firstUnmet: String?
        for entry in packs where !disabled.contains(entry.pack.id) {
            let decision = entry.pack.matches(info)
            if decision.isMatched { return decision }
            if firstUnmet == nil { firstUnmet = decision.firstUnmetRequirement }
        }
        return DeviceMatchDecision(firstUnmetRequirement: firstUnmet ?? "no matching protocol")
    }

    /// Inserts or updates a device reading, deduplicating identical `(percent, charging, full, online, earbuds)`.
    /// Returns `true` if the update changed observable state and triggered publishing.
    @discardableResult
    public func upsertDevice(_ state: BatteryDeviceState) -> Bool {
        let newKey = state.dedupKey
        let (published, devices, alertEvent, devCb, alertCb) = lock.withLock {
            () -> (Bool, [BatteryDeviceState], LowBatteryAlertEvent?, (@Sendable ([BatteryDeviceState]) -> Void)?, (@Sendable (LowBatteryAlertEvent) -> Void)?) in
            if state.reading.online != false {
                lastSeenAtById[state.deviceId] = state.updatedAt
            }
            if lastDedupById[state.deviceId] == newKey {
                // Ignore timestamp-only ticks to prevent unnecessary UI redraws.
                return (false, [], nil, nil, nil)
            }
            lastDedupById[state.deviceId] = newKey
            devicesById[state.deviceId] = state
            let event = evaluateAlertLocked(for: state)
            return (true, sortedDevicesLocked(), event, onDevicesChanged, onLowBatteryAlert)
        }
        if published {
            devCb?(devices)
            if let alertEvent { alertCb?(alertEvent) }
        }
        return published
    }

    public func evaluateAlert(for state: BatteryDeviceState) -> LowBatteryAlertEvent? {
        lock.withLock { evaluateAlertLocked(for: state) }
    }

    private func evaluateAlertLocked(for state: BatteryDeviceState) -> LowBatteryAlertEvent? {
        let alerts = configStore.current.alerts
        guard alerts.lowBatteryEnabled else { return nil }
        guard let percent = state.displayPercent else { return nil }

        let isCharging = state.reading.charging == true
        if isCharging {
            // Re-arm alert once device starts charging or recovers above threshold.
            alertedDeviceIds.remove(state.deviceId)
            if alerts.muteWhileCharging { return nil }
        }

        if percent > alerts.lowBatteryThreshold {
            alertedDeviceIds.remove(state.deviceId)
            return nil
        }

        if alerts.notifyOncePerDischarge && alertedDeviceIds.contains(state.deviceId) {
            return nil
        }

        alertedDeviceIds.insert(state.deviceId)
        return LowBatteryAlertEvent(
            deviceId: state.deviceId,
            deviceName: configStore.current.devices[state.deviceId]?.alias ?? state.name,
            percent: percent,
            threshold: alerts.lowBatteryThreshold
        )
    }

    private func handleConfigChange(_ config: BattBarConfig, error: String?) {
        reloadProtocols()
        rescheduleTimers()
        let cb = lock.withLock { onConfigChanged }
        cb?(config, error)
    }

    private func rescheduleTimers() {
        let interval = max(10, configStore.current.general.pollIntervalSeconds)
        // Coalesced timers with tolerance >= 10% to keep idle wakeups <= 2/min.
        let pollLeeway = max(6, Int(Double(interval) * 0.15))

        lock.withLock {
            pollTimer?.cancel()
            let pTimer = DispatchSource.makeTimerSource(queue: timerQueue)
            pTimer.schedule(
                deadline: .now() + .seconds(interval),
                repeating: .seconds(interval),
                leeway: .seconds(pollLeeway)
            )
            pTimer.setEventHandler { [weak self] in
                guard let self else { return }
                self.refreshSystemAndBluetoothSources()
                self.refreshActiveHIDChannels()
            }
            pollTimer = pTimer
            pTimer.resume()

            bleTimer?.cancel()
            let bTimer = DispatchSource.makeTimerSource(queue: timerQueue)
            bTimer.schedule(
                deadline: .now() + .seconds(45),
                repeating: .seconds(45),
                leeway: .seconds(5)
            )
            bTimer.setEventHandler { [weak self] in
                guard let self else { return }
                self.bleScanner.updateKnownNames(PairedBluetoothAllowlist.readPairedNames())
                self.bleScanner.triggerScanWindow(duration: 12.0)
                self.expireStaleBLEReadings()
            }
            bleTimer = bTimer
            bTimer.resume()
        }
    }

    private func sortedDevicesLocked() -> [BatteryDeviceState] {
        devicesById.values.sorted {
            if $0.transport != $1.transport { return $0.transport.rawValue < $1.transport.rawValue }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private func sortedUnmatchedLocked() -> [HIDDeviceInfo] {
        unmatchedById.values.sorted {
            if $0.vendorID != $1.vendorID { return $0.vendorID < $1.vendorID }
            return $0.productID < $1.productID
        }
    }

    private func configureHIDMonitor() {
        hidMonitor.shouldOpenDevice = { [weak self] info in
            guard let self else { return false }
            if self.matchDevice(info).isMatched { return true }
            if !info.batteryElements.isEmpty { return true }
            return false
        }

        hidMonitor.onDeviceMatched = { [weak self] info in
            self?.handleHIDDeviceMatched(info)
        }

        hidMonitor.onDeviceRemoved = { [weak self] info in
            self?.handleHIDDeviceRemoved(info)
        }

        hidMonitor.onInputFrame = { [weak self] info, frame in
            self?.handleHIDInputFrame(info, frame: frame)
        }
    }

    private func handleHIDDeviceMatched(_ info: HIDDeviceInfo) {
        let decision = matchDevice(info)
        if decision.isMatched, let protoId = decision.matchedProtocolId {
            let removedUnmatched = lock.withLock { () -> ([HIDDeviceInfo], (@Sendable ([HIDDeviceInfo]) -> Void)?)? in
                matchedInfoById[info.deviceId] = info
                matchedProtocolById[info.deviceId] = decision
                guard unmatchedById.removeValue(forKey: info.deviceId) != nil else { return nil }
                return (sortedUnmatchedLocked(), onUnmatchedDevicesChanged)
            }
            if let (list, cb) = removedUnmatched {
                cb?(list)
            }

            let existing = lock.withLock { devicesById[info.deviceId] }
            let isPassive = isPassiveProtocol(id: protoId)
            let category = inferCategory(for: info, protocolId: protoId)
            let displayName = decision.displayName ?? info.product ?? info.vidPidHex

            if let existing {
                if existing.reading.online != true {
                    var updated = existing
                    updated.reading.online = true
                    updated.updatedAt = Date()
                    upsertDevice(updated)
                }
            } else {
                let initial = BatteryDeviceState(
                    deviceId: info.deviceId,
                    name: displayName,
                    category: category,
                    transport: info.transport.lowercased().contains("bluetooth") ? .bluetooth : .usb24g,
                    vendorID: info.vendorID,
                    productID: info.productID,
                    reading: BatteryReading(percent: nil, charging: nil, full: nil, online: true),
                    protocolId: protoId,
                    protocolTier: decision.tier,
                    updatedAt: Date(),
                    statusNote: isPassive ? "等待设备推送电量（轻动设备即可刷新）" : "正在读取电量…"
                )
                upsertDevice(initial)
            }

            if !isPassive || protoId == RapooPassive07Protocol.id {
                queryQueue.async { [weak self] in
                    self?.queryActiveHIDDevice(info: info, decision: decision)
                }
            }
            return
        }

        if !info.batteryElements.isEmpty {
            let stdDecision = DeviceMatchDecision(
                matchedProtocolId: "builtin.hid.battery",
                tier: .builtIn,
                displayName: info.product ?? "HID Device"
            )
            lock.withLock {
                matchedInfoById[info.deviceId] = info
                matchedProtocolById[info.deviceId] = stdDecision
            }
            queryQueue.async { [weak self] in
                self?.queryStandardHIDBattery(info: info)
            }
            return
        }

        let isVendor = info.usagePage >= 0xFF00 || HIDEnumerator.reportDescriptorDeclaresVendorUsagePage(info.reportDescriptor)
        if isVendor {
            let changed = lock.withLock { () -> ([HIDDeviceInfo], (@Sendable ([HIDDeviceInfo]) -> Void)?)? in
                guard matchedInfoById[info.deviceId] == nil else { return nil }
                if let existing = unmatchedById[info.deviceId], existing.usagePage >= 0xFF00 && info.usagePage < 0xFF00 {
                    return nil
                }
                guard unmatchedById[info.deviceId] != info else { return nil }
                unmatchedById[info.deviceId] = info
                return (sortedUnmatchedLocked(), onUnmatchedDevicesChanged)
            }
            if let (list, cb) = changed {
                cb?(list)
            }
        }
    }

    private func handleHIDDeviceRemoved(_ info: HIDDeviceInfo) {
        let (existingState, removedUnmatched) = lock.withLock { () -> (BatteryDeviceState?, ([HIDDeviceInfo], (@Sendable ([HIDDeviceInfo]) -> Void)?)?) in
            let state: BatteryDeviceState?
            if let matched = matchedInfoById[info.deviceId], matched.locationID == info.locationID && matched.interfaceNumber == info.interfaceNumber {
                matchedInfoById.removeValue(forKey: info.deviceId)
                matchedProtocolById.removeValue(forKey: info.deviceId)
                state = devicesById[info.deviceId]
            } else if !hidMonitor.hasOpenChannel(for: info.deviceId), matchedInfoById[info.deviceId] != nil {
                matchedInfoById.removeValue(forKey: info.deviceId)
                matchedProtocolById.removeValue(forKey: info.deviceId)
                state = devicesById[info.deviceId]
            } else {
                state = nil
            }
            let unmatched: ([HIDDeviceInfo], (@Sendable ([HIDDeviceInfo]) -> Void)?)?
            if unmatchedById.removeValue(forKey: info.deviceId) != nil {
                unmatched = (sortedUnmatchedLocked(), onUnmatchedDevicesChanged)
            } else {
                unmatched = nil
            }
            return (state, unmatched)
        }

        if var offline = existingState, offline.reading.online != false {
            offline.reading.online = false
            offline.updatedAt = Date()
            upsertDevice(offline)
        }
        if let (list, cb) = removedUnmatched {
            cb?(list)
        }
    }

    private func handleHIDInputFrame(_ info: HIDDeviceInfo, frame: HIDReportFrame) {
        guard let decision = lock.withLock({ matchedProtocolById[info.deviceId] }),
              let protoId = decision.matchedProtocolId else { return }

        let reading: BatteryReading?
        switch protoId {
        case AulaF75Protocol.id:
            reading = AulaF75Protocol.decode(frame.data, reportID: frame.reportID)
        case CompxProtocol.id:
            reading = CompxProtocol.decode(frame.data, reportID: frame.reportID, command: 4)
        case RapooPassive07Protocol.id:
            reading = RapooPassive07Protocol.decode(frame.data, reportID: frame.reportID)
        default:
            let pack = lock.withLock { loadedJsonPacks.first { $0.pack.id == protoId }?.pack }
            reading = pack?.decodeReport(frame.data, reportID: frame.reportID)
        }

        guard let reading else { return }
        let name = decision.displayName ?? info.product ?? info.vidPidHex
        let state = BatteryDeviceState(
            deviceId: info.deviceId,
            name: name,
            category: inferCategory(for: info, protocolId: protoId),
            transport: info.transport.lowercased().contains("bluetooth") ? .bluetooth : .usb24g,
            vendorID: info.vendorID,
            productID: info.productID,
            reading: reading,
            protocolId: protoId,
            protocolTier: decision.tier,
            updatedAt: frame.timestamp,
            statusNote: nil
        )
        upsertDevice(state)
    }

    private func refreshActiveHIDChannels() {
        let targets = lock.withLock { () -> [(HIDDeviceInfo, DeviceMatchDecision)] in
            matchedInfoById.compactMap { id, info in
                guard let decision = matchedProtocolById[id] else { return nil }
                return (info, decision)
            }
        }
        guard !targets.isEmpty else { return }
        queryQueue.async { [weak self] in
            guard let self else { return }
            for (info, decision) in targets {
                guard self.hidMonitor.hasOpenChannel(for: info.deviceId) else { continue }
                if decision.matchedProtocolId == "builtin.hid.battery" {
                    self.queryStandardHIDBattery(info: info)
                } else if let protoId = decision.matchedProtocolId,
                          !self.isPassiveProtocol(id: protoId) || protoId == RapooPassive07Protocol.id {
                    self.queryActiveHIDDevice(info: info, decision: decision)
                }
            }
        }
    }

    private func queryActiveHIDDevice(info: HIDDeviceInfo, decision: DeviceMatchDecision) {
        guard let protoId = decision.matchedProtocolId else { return }
        let reading: BatteryReading?

        switch protoId {
        case AulaF75Protocol.id:
            let reply = hidMonitor.performQuery(
                deviceKey: info.deviceId,
                reportID: AulaF75Protocol.reportID,
                payload: AulaF75Protocol.query(),
                timeout: 0.7
            ) { frame in
                AulaF75Protocol.decode(frame.data, reportID: frame.reportID) != nil
            }
            reading = reply.flatMap { AulaF75Protocol.decode($0.data, reportID: $0.reportID) }

        case CompxProtocol.id:
            guard let query = CompxProtocol.query(command: 4) else { return }
            let reply = hidMonitor.performQuery(
                deviceKey: info.deviceId,
                reportID: CompxProtocol.reportID,
                payload: query,
                timeout: 0.7
            ) { frame in
                CompxProtocol.decode(frame.data, reportID: frame.reportID, command: 4) != nil
            }
            reading = reply.flatMap { CompxProtocol.decode($0.data, reportID: $0.reportID, command: 4) }

        case RapooPassive07Protocol.id:
            let reply = hidMonitor.performQuery(
                deviceKey: info.deviceId,
                reportID: RapooPassive07Protocol.pokeReportID,
                payload: RapooPassive07Protocol.pokeQuery(),
                timeout: 1.5
            ) { frame in
                RapooPassive07Protocol.decode(frame.data, reportID: frame.reportID) != nil
            }
            reading = reply.flatMap { RapooPassive07Protocol.decode($0.data, reportID: $0.reportID) }

        default:
            let pack = lock.withLock { loadedJsonPacks.first { $0.pack.id == protoId }?.pack }
            guard let pack,
                  let reportID = pack.transport.parsedReportID,
                  let query = pack.transport.buildQueryPacket() else { return }
            if pack.mode == .featureQuery {
                let delaySec = Double(max(10, pack.transport.featureDelayMs ?? 50)) / 1000.0
                let readLen = (pack.transport.responseLength ?? pack.transport.queryLength ?? 64) + (reportID == 0 ? 0 : 1)
                var decoded: BatteryReading?
                for attempt in 0..<2 {
                    let rc = hidMonitor.sendFeatureReport(deviceKey: info.deviceId, reportID: reportID, payload: query)
                    guard rc == kIOReturnSuccess else { break }
                    Thread.sleep(forTimeInterval: attempt == 0 ? delaySec : 0.08)
                    if let data = hidMonitor.readFeatureReport(deviceKey: info.deviceId, reportID: reportID, byteCount: readLen),
                       let parsed = pack.decodeReport(data, reportID: reportID) {
                        decoded = parsed
                        break
                    }
                }
                reading = decoded
            } else if pack.mode == .singleQuery {
                let reply = hidMonitor.performQuery(
                    deviceKey: info.deviceId,
                    reportID: reportID,
                    payload: query,
                    timeout: 0.7
                ) { frame in
                    pack.decodeReport(frame.data, reportID: frame.reportID) != nil
                }
                reading = reply.flatMap { pack.decodeReport($0.data, reportID: $0.reportID) }
            } else {
                return
            }
        }

        guard let reading else { return }
        let state = BatteryDeviceState(
            deviceId: info.deviceId,
            name: decision.displayName ?? info.product ?? info.vidPidHex,
            category: inferCategory(for: info, protocolId: protoId),
            transport: info.transport.lowercased().contains("bluetooth") ? .bluetooth : .usb24g,
            vendorID: info.vendorID,
            productID: info.productID,
            reading: reading,
            protocolId: protoId,
            protocolTier: decision.tier,
            updatedAt: Date(),
            statusNote: nil
        )
        upsertDevice(state)
    }

    private func queryStandardHIDBattery(info: HIDDeviceInfo) {
        for elem in info.batteryElements {
            let expectedBytes = max(2, (elem.reportSize * elem.reportCount + 7) / 8 + 1)
            guard let data = hidMonitor.readFeatureReport(deviceKey: info.deviceId, reportID: elem.reportID, byteCount: expectedBytes) else {
                continue
            }
            let rawByte: Int?
            if elem.reportID != 0 && data.first == elem.reportID && data.count >= 2 {
                rawByte = Int(data[1])
            } else {
                rawByte = data.first.map(Int.init)
            }
            guard let raw = rawByte,
                  let percent = StandardHIDBattery.percent(raw: raw, logicalMin: elem.logicalMinimum, logicalMax: elem.logicalMaximum) else {
                continue
            }
            let state = BatteryDeviceState(
                deviceId: info.deviceId,
                name: info.product ?? "HID Device",
                category: inferCategory(for: info, protocolId: "builtin.hid.battery"),
                transport: info.transport.lowercased().contains("bluetooth") ? .bluetooth : .usb24g,
                vendorID: info.vendorID,
                productID: info.productID,
                reading: BatteryReading(percent: percent, online: true),
                protocolId: "builtin.hid.battery",
                protocolTier: .builtIn,
                updatedAt: Date(),
                statusNote: nil
            )
            upsertDevice(state)
            return
        }
    }

    private func isPassiveProtocol(id: String) -> Bool {
        if id == RapooPassive07Protocol.id { return true }
        if id == AulaF75Protocol.id || id == CompxProtocol.id { return false }
        let pack = lock.withLock { loadedJsonPacks.first { $0.pack.id == id }?.pack }
        return pack?.mode == .passiveInput
    }

    private func inferCategory(for info: HIDDeviceInfo, protocolId: String) -> DeviceCategory {
        if protocolId == AulaF75Protocol.id { return .keyboard }
        if protocolId == RapooPassive07Protocol.id { return .mouse }
        if let packCat = lock.withLock({ loadedJsonPacks.first { $0.pack.id == protocolId }?.pack.category }) {
            return packCat
        }
        let lower = (info.product ?? "").lowercased()
        if lower.contains("mouse") || lower.contains("鼠标") { return .mouse }
        if lower.contains("keyboard") || lower.contains("键盘") { return .keyboard }
        if lower.contains("headphone") || lower.contains("headset") { return .headphones }
        if lower.contains("pad") || lower.contains("gamepad") { return .gamepad }
        return .accessory
    }

    private func buildProtocolListLocked() -> [LoadedProtocolInfo] {
        let disabled = Set(configStore.current.protocols.disabledIds)
        var list = BuiltInProtocolCatalog.listInfo(disabledIds: disabled)
        for entry in loadedJsonPacks {
            list.append(LoadedProtocolInfo(
                id: entry.pack.id,
                displayName: entry.pack.displayName,
                tier: .jsonPack,
                enabled: !disabled.contains(entry.pack.id),
                sourcePath: entry.sourceURL.path,
                status: entry.pack.verification?.status ?? "loaded"
            ))
        }
        list.append(contentsOf: protocolLoadErrors)
        return list
    }
}

private final class CapturedFramesBox: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [HIDReportFrame] = []

    func append(_ frame: HIDReportFrame) {
        lock.withLock {
            if frames.count < 50 {
                frames.append(frame)
            }
        }
    }

    func snapshot() -> [HIDReportFrame] {
        lock.withLock { frames }
    }
}
