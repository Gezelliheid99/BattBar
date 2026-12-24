import CoreBluetooth
import CryptoKit
import Foundation
import IOBluetooth
import IOKit
import IOKit.ps

// MARK: - AirPods Identity & Grouping Helpers

public enum AirPodsIdentity {
    private static let caseSuffixes = ["充电盒", " charging case", " case", " - case", "-case"]

    private static let airPodsProductIDs: Set<UInt16> = [
        0x2002, 0x200F, 0x2013, 0x2019, 0x201B, // AirPods 1 / 2 / 3 / 4 / 4 ANC
        0x200E, 0x2014, 0x2024, 0x2027,         // AirPods Pro 1 / 2 / 3
        0x200A, 0x201F,                         // AirPods Max
        0x2003, 0x200B, 0x200C, 0x2011, 0x2010, // Beats / Powerbeats
        0x2005, 0x2006, 0x2009, 0x2017, 0x2012, 0x2016
    ]

    public static func stripCaseSuffix(_ rawName: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        for suffix in caseSuffixes {
            if lower.hasSuffix(suffix.lowercased()), trimmed.count > suffix.count {
                let end = trimmed.index(trimmed.endIndex, offsetBy: -suffix.count)
                let stripped = String(trimmed[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !stripped.isEmpty {
                    return stripped
                }
            }
        }
        return trimmed
    }

    public static func isAirPodsProductID(_ pid: UInt16) -> Bool {
        airPodsProductIDs.contains(pid)
    }

    public static func isAirPodsOrBeats(vendorID: UInt16, productID: UInt16, name: String, part: String?) -> Bool {
        if let part, ["left", "right", "case", "combined"].contains(part.lowercased()) {
            return true
        }
        if vendorID == 0x004C && isAirPodsProductID(productID) {
            return true
        }
        let lower = name.lowercased()
        return lower.contains("airpods") || lower.contains("beats")
    }

    public static func deviceId(forName rawName: String) -> String {
        let normalized = PairedBluetoothAllowlist.normalizedName(stripCaseSuffix(rawName))
        guard !normalized.isEmpty else { return "bt:apple:airpods-01" }
        let digest = SHA256.hash(data: Data(normalized.utf8))
        let hash8 = digest.prefix(4).map { String(format: "%02x", $0) }.joined()
        return "bt:apple:airpods:\(hash8)"
    }

    public static func anyCharging(_ values: Bool?...) -> Bool? {
        let known = values.compactMap { $0 }
        return known.isEmpty ? nil : known.contains(true)
    }

    public static func isLegacyAirPodsSplitDeviceId(_ id: String) -> Bool {
        if id == "bt:apple:airpods-01" { return true }
        return id.hasPrefix("bt:004c:") && (
            id.hasSuffix(":case") ||
            id.hasSuffix(":combined") ||
            id.hasSuffix(":left") ||
            id.hasSuffix(":right")
        )
    }
}

// MARK: - Event-Driven IOPowerSources Observer

public final class IOPowerSourcesObserver: @unchecked Sendable {
    private typealias AccNotificationCreateFn = @convention(c) (IOPowerSourceCallbackType, UnsafeMutableRawPointer?) -> Unmanaged<CFRunLoopSource>?

    private final class CallbackBox: @unchecked Sendable {
        let onChange: @Sendable () -> Void
        init(onChange: @escaping @Sendable () -> Void) {
            self.onChange = onChange
        }
    }

    private static let createAccRunLoopSource: AccNotificationCreateFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let sym = dlsym(handle, "IOPSAccNotificationCreateRunLoopSource") else {
            return nil
        }
        return unsafeBitCast(sym, to: AccNotificationCreateFn.self)
    }()

    private static let callback: IOPowerSourceCallbackType = { context in
        guard let context else { return }
        let box = Unmanaged<CallbackBox>.fromOpaque(context).takeUnretainedValue()
        box.onChange()
    }

    private let lock = NSLock()
    private var standardSource: CFRunLoopSource?
    private var accessorySource: CFRunLoopSource?
    private var retainedBox: Unmanaged<CallbackBox>?

    public init() {}

    deinit {
        stop()
    }

    public func start(onChange: @escaping @Sendable () -> Void) {
        let (std, acc) = lock.withLock { () -> (CFRunLoopSource?, CFRunLoopSource?) in
            guard standardSource == nil && accessorySource == nil else { return (nil, nil) }
            let box = Unmanaged.passRetained(CallbackBox(onChange: onChange))
            retainedBox = box
            let ctx = box.toOpaque()
            let s1 = IOPSNotificationCreateRunLoopSource(Self.callback, ctx)?.takeRetainedValue()
            let s2 = Self.createAccRunLoopSource?(Self.callback, ctx)?.takeRetainedValue()
            standardSource = s1
            accessorySource = s2
            if s1 == nil && s2 == nil {
                box.release()
                retainedBox = nil
            }
            return (s1, s2)
        }
        if let std { CFRunLoopAddSource(CFRunLoopGetMain(), std, .commonModes) }
        if let acc { CFRunLoopAddSource(CFRunLoopGetMain(), acc, .commonModes) }
    }

    public func stop() {
        let (std, acc, box) = lock.withLock { () -> (CFRunLoopSource?, CFRunLoopSource?, Unmanaged<CallbackBox>?) in
            let s1 = standardSource
            let s2 = accessorySource
            let b = retainedBox
            standardSource = nil
            accessorySource = nil
            retainedBox = nil
            return (s1, s2, b)
        }
        if let std { CFRunLoopRemoveSource(CFRunLoopGetMain(), std, .commonModes) }
        if let acc { CFRunLoopRemoveSource(CFRunLoopGetMain(), acc, .commonModes) }
        box?.release()
    }
}

// MARK: - MacBook Internal Battery (IOPowerSources)

public enum ApplePowerSourceReader {
    public static func readMacBookBattery() -> BatteryDeviceState? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return nil
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            guard type == kIOPSInternalBatteryType as String else { continue }

            let current = desc[kIOPSCurrentCapacityKey as String] as? Int
            let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int ?? 100
            let percent: Int?
            if let current, maxCap > 0 {
                percent = min(100, max(0, Int((Double(current) / Double(maxCap) * 100).rounded())))
            } else {
                percent = nil
            }
            let charging = desc[kIOPSIsChargingKey as String] as? Bool
            let powerSource = desc[kIOPSPowerSourceStateKey as String] as? String
            let onAC = powerSource == kIOPSACPowerValue as String
            let isFull = onAC && (charging == false) && (percent == 100)
            let name = (desc[kIOPSNameKey as String] as? String) ?? "MacBook"

            var remaining: Int?
            if charging == true {
                if let mins = desc[kIOPSTimeToFullChargeKey as String] as? Int, mins > 0 {
                    remaining = mins
                }
            } else if let mins = desc[kIOPSTimeToEmptyKey as String] as? Int, mins > 0 {
                remaining = mins
            }

            let reading = BatteryReading(
                percent: percent,
                charging: charging,
                full: isFull,
                online: true,
                remainingMinutes: remaining
            )
            return BatteryDeviceState(
                deviceId: "sys:apple:macbook",
                name: name == "InternalBattery-0" ? "MacBook" : name,
                category: .laptop,
                transport: .system,
                reading: reading,
                protocolId: "builtin.apple.iopowersources",
                protocolTier: .builtIn,
                updatedAt: Date()
            )
        }
        return nil
    }
}

// MARK: - System Accessory Power Sources (IOPSCopyPowerSourcesByType(0) via dlopen/dlsym)

public enum SystemAccessoryPowerSourceReader {
    private typealias CopyByTypeFn = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?

    private static let copyPowerSourcesByType: CopyByTypeFn? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let sym = dlsym(handle, "IOPSCopyPowerSourcesByType") else {
            return nil
        }
        return unsafeBitCast(sym, to: CopyByTypeFn.self)
    }()

    /// Reads accessory power sources (Magic Keyboard/Mouse/Trackpad, AirPods, Pencil, etc.)
    /// via `IOPSCopyPowerSourcesByType(0)` — zero subprocess, <1ms, zero permissions.
    public static func readDevices() -> [BatteryDeviceState] {
        guard let fn = copyPowerSourcesByType,
              let blob = fn(0)?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return []
        }

        var descriptions: [[String: Any]] = []
        for ps in list {
            if let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] {
                descriptions.append(desc)
            }
        }
        return parsePowerSourceDescriptions(descriptions)
    }

    private struct AirPodsGroupAccumulator {
        var displayName: String
        var hasNonCaseName: Bool
        var vendorID: UInt16
        var productID: UInt16
        var leftPercent: Int?
        var leftCharging: Bool?
        var rightPercent: Int?
        var rightCharging: Bool?
        var casePercent: Int?
        var caseCharging: Bool?
        var combinedPercent: Int?
        var combinedCharging: Bool?
        var combinedFull: Bool?
    }

    /// Parses raw `IOPowerSources` description dictionaries, grouping AirPods/Beats parts
    /// (`left`, `right`, `case`, `combined`) into a single `.earbuds` device state.
    public static func parsePowerSourceDescriptions(_ descriptions: [[String: Any]], now: Date = Date()) -> [BatteryDeviceState] {
        var nonAirPods: [BatteryDeviceState] = []
        var airPodsGroups: [String: AirPodsGroupAccumulator] = [:]
        var airPodsOrder: [String] = []

        for desc in descriptions {
            let type = (desc[kIOPSTypeKey as String] as? String) ?? ""
            if type == (kIOPSInternalBatteryType as String) { continue }

            let current = desc[kIOPSCurrentCapacityKey as String] as? Int
            let maxCap = (desc[kIOPSMaxCapacityKey as String] as? Int) ?? 100
            let percent: Int?
            if let current, maxCap > 0 {
                percent = min(100, max(0, Int((Double(current) / Double(maxCap) * 100).rounded())))
            } else {
                percent = nil
            }
            guard let percent else { continue }

            let rawName = (desc[kIOPSNameKey as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (rawName?.isEmpty == false) ? rawName! : "Apple Accessory"
            let charging = desc[kIOPSIsChargingKey as String] as? Bool
            let powerSource = desc[kIOPSPowerSourceStateKey as String] as? String
            let onAC = powerSource == (kIOPSACPowerValue as String)
            let isFull = onAC && (charging == false) && (percent == 100)

            let vid = (desc["Vendor ID"] as? NSNumber)?.uint16Value ?? 0
            let pid = (desc["Product ID"] as? NSNumber)?.uint16Value ?? 0
            let part = (desc["Part Identifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

            if AirPodsIdentity.isAirPodsOrBeats(vendorID: vid, productID: pid, name: name, part: part) {
                let baseName = AirPodsIdentity.stripCaseSuffix(name)
                let normalizedBase = PairedBluetoothAllowlist.normalizedName(baseName)
                let groupKey: String
                if !normalizedBase.isEmpty {
                    groupKey = normalizedBase
                } else if let gid = (desc["Group Identifier"] as? String)?.lowercased(), !gid.isEmpty {
                    groupKey = gid
                } else {
                    groupKey = "airpods"
                }

                if airPodsGroups[groupKey] == nil {
                    airPodsGroups[groupKey] = AirPodsGroupAccumulator(
                        displayName: baseName.isEmpty ? name : baseName,
                        hasNonCaseName: part != "case",
                        vendorID: vid == 0 ? 0x004C : vid,
                        productID: pid
                    )
                    airPodsOrder.append(groupKey)
                }

                var group = airPodsGroups[groupKey]!
                if part != "case", !group.hasNonCaseName, !baseName.isEmpty {
                    group.displayName = baseName
                    group.hasNonCaseName = true
                }
                if group.vendorID == 0, vid != 0 { group.vendorID = vid }
                if group.productID == 0, pid != 0 { group.productID = pid }

                switch part {
                case "left":
                    group.leftPercent = percent
                    group.leftCharging = charging
                case "right":
                    group.rightPercent = percent
                    group.rightCharging = charging
                case "case":
                    group.casePercent = percent
                    group.caseCharging = charging
                default:
                    group.combinedPercent = percent
                    group.combinedCharging = charging
                    group.combinedFull = isFull
                }
                airPodsGroups[groupKey] = group
                continue
            }

            let lower = name.lowercased()
            let category: DeviceCategory
            if lower.contains("mouse") {
                category = .mouse
            } else if lower.contains("trackpad") {
                category = .trackpad
            } else if lower.contains("keyboard") {
                category = .keyboard
            } else {
                category = .accessory
            }

            let transportRaw = (desc["Transport Type"] as? String)?.lowercased() ?? ""
            let isUSB = transportRaw.contains("usb")
            let transport: DeviceTransport = isUSB ? .usb24g : .bluetooth
            let deviceId: String
            if vid != 0 || pid != 0 {
                deviceId = StableDeviceID.make(
                    transport: isUSB ? "usb" : "bt",
                    vendorID: vid,
                    productID: pid,
                    slot: part
                )
            } else {
                let slug = name.lowercased()
                    .replacingOccurrences(of: " ", with: "-")
                    .filter { $0.isLetter || $0.isNumber || $0 == "-" }
                let slot = part.map { "-\($0)" } ?? ""
                deviceId = "bt:iops:\(slug)\(slot)"
            }

            nonAirPods.append(BatteryDeviceState(
                deviceId: deviceId,
                name: name,
                category: category,
                transport: transport,
                vendorID: vid == 0 ? nil : vid,
                productID: pid == 0 ? nil : pid,
                reading: BatteryReading(percent: percent, charging: charging, full: isFull, online: true),
                protocolId: "builtin.apple.iops-accessory",
                protocolTier: .builtIn,
                updatedAt: now
            ))
        }

        var results = nonAirPods
        for key in airPodsOrder {
            guard let group = airPodsGroups[key] else { continue }
            let hasEarbudPart = group.leftPercent != nil || group.rightPercent != nil || group.casePercent != nil
            let earbuds: EarbudBattery? = hasEarbudPart
                ? EarbudBattery(
                    leftPercent: group.leftPercent,
                    leftCharging: group.leftCharging,
                    rightPercent: group.rightPercent,
                    rightCharging: group.rightCharging,
                    casePercent: group.casePercent,
                    caseCharging: group.caseCharging,
                    lidOpen: nil
                )
                : nil
            let headlinePercent = earbuds?.lowestBudPercent ?? group.combinedPercent ?? earbuds?.casePercent
            guard let headlinePercent else { continue }
            let charging = AirPodsIdentity.anyCharging(
                group.leftCharging,
                group.rightCharging,
                group.caseCharging,
                group.combinedCharging
            )
            let isFull = (charging == true) ? false : group.combinedFull
            let deviceId = AirPodsIdentity.deviceId(forName: group.displayName)
            results.append(BatteryDeviceState(
                deviceId: deviceId,
                name: group.displayName,
                category: .earbuds,
                transport: .bluetooth,
                vendorID: group.vendorID == 0 ? 0x004C : group.vendorID,
                productID: group.productID == 0 ? nil : group.productID,
                reading: BatteryReading(percent: headlinePercent, charging: charging, full: isFull, online: true),
                earbuds: earbuds,
                protocolId: "builtin.apple.iops-accessory",
                protocolTier: .builtIn,
                updatedAt: now
            ))
        }
        return results
    }
}

// MARK: - Classic Bluetooth HID IORegistry BatteryPercent Reader

public enum ClassicBluetoothIORegistryReader {
    public static func readDevices() -> [BatteryDeviceState] {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("AppleDeviceManagementHIDEventService") else { return [] }
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var results: [BatteryDeviceState] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }
            var propsRef: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(entry, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let propsCF = propsRef?.takeRetainedValue() as? [String: Any] else {
                continue
            }
            guard let batteryPercent = propsCF["BatteryPercent"] as? Int, (0...100).contains(batteryPercent) else {
                continue
            }
            let product = (propsCF["Product"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Bluetooth Device"
            let vid = (propsCF["VendorID"] as? NSNumber)?.uint16Value ?? 0
            let pid = (propsCF["ProductID"] as? NSNumber)?.uint16Value ?? 0
            let lower = product.lowercased()
            let category: DeviceCategory
            if lower.contains("mouse") {
                category = .mouse
            } else if lower.contains("trackpad") {
                category = .trackpad
            } else if lower.contains("keyboard") {
                category = .keyboard
            } else {
                category = .accessory
            }

            let deviceId = StableDeviceID.make(transport: "bt", vendorID: vid, productID: pid)
            let state = BatteryDeviceState(
                deviceId: deviceId,
                name: product,
                category: category,
                transport: .bluetooth,
                vendorID: vid == 0 ? nil : vid,
                productID: pid == 0 ? nil : pid,
                reading: BatteryReading(percent: batteryPercent, charging: nil, full: nil, online: true),
                protocolId: "builtin.bt.ioregistry",
                protocolTier: .builtIn,
                updatedAt: Date()
            )
            results.append(state)
        }
        return results
    }
}

// MARK: - AirPods 4C 00 BLE Proximity-Pairing Decoder

public struct AirPodsParsedReading: Equatable, Sendable {
    public var modelID: UInt16?
    public var earbuds: EarbudBattery

    public init(modelID: UInt16? = nil, earbuds: EarbudBattery) {
        self.modelID = modelID
        self.earbuds = earbuds
    }

    public var deviceState: BatteryDeviceState {
        makeDeviceState()
    }

    public func makeDeviceState(displayName: String? = nil, updatedAt: Date = Date()) -> BatteryDeviceState {
        let lowest = earbuds.lowestBudPercent ?? earbuds.casePercent
        let resolvedName: String
        let resolvedDeviceId: String
        if let displayName, !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedName = displayName
            resolvedDeviceId = AirPodsIdentity.deviceId(forName: displayName)
        } else {
            resolvedName = AirPodsAdvertisementParser.modelName(for: modelID) ?? "AirPods"
            resolvedDeviceId = "bt:apple:airpods-01"
        }
        let charging = AirPodsIdentity.anyCharging(
            earbuds.leftCharging,
            earbuds.rightCharging,
            earbuds.caseCharging
        )
        return BatteryDeviceState(
            deviceId: resolvedDeviceId,
            name: resolvedName,
            category: .earbuds,
            transport: .bluetooth,
            vendorID: 0x004C,
            productID: modelID,
            reading: BatteryReading(percent: lowest, charging: charging, online: true),
            earbuds: earbuds,
            protocolId: "builtin.apple.airpods-ble",
            protocolTier: .builtIn,
            updatedAt: updatedAt
        )
    }
}

public enum AirPodsAdvertisementParser {
    public static func parse(_ manufacturerData: Data) -> AirPodsParsedReading? {
        let bytes = [UInt8](manufacturerData)
        guard bytes.count >= 25, bytes[0] == 0x4C, bytes[1] == 0x00 else { return nil }

        if bytes.count == 29, bytes[2] == 0x07 {
            let flipped = ((bytes[7] >> 4) & 0x02) == 0
            let left = parseComponent(bytes[flipped ? 15 : 14])
            let right = parseComponent(bytes[flipped ? 14 : 15])
            let caseLevel = parseComponent(bytes[16])
            let modelID = (UInt16(bytes[6]) << 8) | UInt16(bytes[5])
            return AirPodsParsedReading(
                modelID: modelID,
                earbuds: EarbudBattery(
                    leftPercent: left.percent,
                    leftCharging: left.charging,
                    rightPercent: right.percent,
                    rightCharging: right.charging,
                    casePercent: caseLevel.percent,
                    caseCharging: caseLevel.charging,
                    lidOpen: true
                )
            )
        }

        if bytes.count == 25, bytes[2] == 0x12 {
            let caseLevel = parseComponent(bytes[12])
            let left = parseComponent(bytes[13])
            let right = parseComponent(bytes[14])
            return AirPodsParsedReading(
                modelID: nil,
                earbuds: EarbudBattery(
                    leftPercent: left.percent,
                    leftCharging: left.charging,
                    rightPercent: right.percent,
                    rightCharging: right.charging,
                    casePercent: caseLevel.percent,
                    caseCharging: caseLevel.charging,
                    lidOpen: false
                )
            )
        }

        return nil
    }

    private static func parseComponent(_ byte: UInt8) -> (percent: Int?, charging: Bool?) {
        guard byte != 0xFF else { return (nil, nil) }
        let level = Int(byte & 0x7F)
        guard level <= 100 else { return (nil, nil) }
        return (level, (byte & 0x80) != 0)
    }

    public static func modelName(for id: UInt16?) -> String? {
        guard let id else { return nil }
        switch id {
        case 0x0220: return "AirPods"
        case 0x0F20: return "AirPods (2nd gen)"
        case 0x1320: return "AirPods (3rd gen)"
        case 0x1920, 0x1B20: return "AirPods (4th gen)"
        case 0x0E20: return "AirPods Pro"
        case 0x1420, 0x2420: return "AirPods Pro (2nd gen)"
        case 0x2720: return "AirPods Pro (3rd gen)"
        case 0x0A20, 0x1F20: return "AirPods Max"
        default: return "AirPods"
        }
    }
}

// MARK: - Paired Bluetooth Ownership Allowlist (IOBluetooth)

public enum PairedBluetoothAllowlist {
    /// Normalizes a Bluetooth device name for case/whitespace-insensitive ownership matching.
    public static func normalizedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// Returns `[normalizedName: displayName]` for all currently paired macOS Bluetooth devices
    /// via pure in-process `IOBluetoothDevice.pairedDevices()` (zero subprocesses).
    public static func readPairedNames() -> [String: String] {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
            return [:]
        }
        var map: [String: String] = [:]
        for device in paired {
            guard let rawName = device.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawName.isEmpty else { continue }
            let key = normalizedName(rawName)
            if !key.isEmpty {
                map[key] = rawName
            }
        }
        return map
    }
}

// MARK: - On-Demand CoreBluetooth Scanner (5–8s window, stopScan() immediately after)

public final class OnDemandBLEScanner: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    public static var batteryServiceUUID: CBUUID { CBUUID(string: "180F") }
    public static var batteryLevelCharUUID: CBUUID { CBUUID(string: "2A19") }

    private let queue = DispatchQueue(label: "com.battbar.ble.scanner", qos: .utility)
    private var central: CBCentralManager?
    private var stopWorkItem: DispatchWorkItem?
    private var activePeripherals: [UUID: CBPeripheral] = [:]
    private var knownNames: [String: String] = [:]
    private var scanWindowSeconds: TimeInterval = 12.0
    private var isScanning: Bool = false
    private var onDeviceUpdated: (@Sendable (BatteryDeviceState) -> Void)?

    public init(onDeviceUpdated: (@Sendable (BatteryDeviceState) -> Void)? = nil) {
        self.onDeviceUpdated = onDeviceUpdated
        super.init()
    }

    public func setUpdateHandler(_ handler: (@Sendable (BatteryDeviceState) -> Void)?) {
        queue.async { self.onDeviceUpdated = handler }
    }

    public func updateKnownNames(_ names: [String: String]) {
        queue.async { self.knownNames = names }
    }

    /// Triggers an on-demand 5–15s BLE scan window. Allows `.notDetermined` only inside a `.app` bundle
    /// so macOS can show the one-time Bluetooth permission prompt.
    public func triggerScanWindow(duration: TimeInterval = 12.0) {
        let auth = CBCentralManager.authorization
        let canPrompt = (auth == .notDetermined && Bundle.main.bundleURL.path.hasSuffix(".app"))
        guard auth == .allowedAlways || canPrompt else { return }
        let clamped = min(15.0, max(5.0, duration))
        queue.async {
            self.scanWindowSeconds = clamped
            if self.central == nil {
                self.central = CBCentralManager(delegate: self, queue: self.queue, options: [CBCentralManagerOptionShowPowerAlertKey: false])
            } else if self.central?.state == .poweredOn {
                self.beginScan(extend: true)
            }
        }
    }

    public func stop() {
        queue.async {
            self.stopWorkItem?.cancel()
            self.stopWorkItem = nil
            self.central?.stopScan()
            self.isScanning = false
        }
    }

    private func beginScan(extend: Bool = true) {
        guard let central, central.state == .poweredOn else { return }
        if !isScanning {
            central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            isScanning = true
        } else if !extend {
            return
        }
        stopWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.central?.stopScan()
            self?.isScanning = false
            self?.stopWorkItem = nil
        }
        stopWorkItem = item
        queue.asyncAfter(deadline: .now() + scanWindowSeconds, execute: item)
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            beginScan(extend: true)
        } else {
            isScanning = false
            stopWorkItem?.cancel()
            stopWorkItem = nil
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        if let mfg = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
           let parsed = AirPodsAdvertisementParser.parse(mfg) {
            let advName = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            guard let advName, !advName.isEmpty else { return }
            let key = PairedBluetoothAllowlist.normalizedName(advName)
            guard let displayName = knownNames[key] else { return }
            let state = parsed.makeDeviceState(displayName: displayName, updatedAt: Date())
            onDeviceUpdated?(state)
            return
        }

        if let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID],
           services.contains(Self.batteryServiceUUID),
           activePeripherals[peripheral.identifier] == nil {
            activePeripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral, options: nil)
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.batteryServiceUUID])
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.batteryServiceUUID }) else { return }
        peripheral.discoverCharacteristics([Self.batteryLevelCharUUID], for: service)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let ch = service.characteristics?.first(where: { $0.uuid == Self.batteryLevelCharUUID }) else { return }
        if ch.properties.contains(.notify) {
            peripheral.setNotifyValue(true, for: ch)
        }
        if ch.properties.contains(.read) {
            peripheral.readValue(for: ch)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil,
              characteristic.uuid == Self.batteryLevelCharUUID,
              let data = characteristic.value,
              let level = data.first,
              level <= 100 else { return }
        let name = peripheral.name ?? "BLE Device"
        let id = "bt:ble:\(peripheral.identifier.uuidString.prefix(8).lowercased())"
        let state = BatteryDeviceState(
            deviceId: id,
            name: name,
            category: .accessory,
            transport: .bluetooth,
            reading: BatteryReading(percent: Int(level), charging: nil, full: nil, online: true),
            protocolId: "builtin.ble.gatt-bas",
            protocolTier: .builtIn,
            updatedAt: Date()
        )
        onDeviceUpdated?(state)
    }
}
