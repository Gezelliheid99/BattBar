import Foundation

public enum DeviceCategory: String, Codable, CaseIterable, Sendable {
    case keyboard
    case mouse
    case earbuds
    case headphones
    case laptop
    case trackpad
    case gamepad
    case accessory
}

public enum DeviceTransport: String, Codable, CaseIterable, Sendable {
    case usb24g = "usb"
    case bluetooth = "bt"
    case system = "sys"
}

public enum ChargeState: String, Codable, Equatable, Sendable {
    case charging
    case full
    case discharging
    case unknown

    public init(charging: Bool?, full: Bool?) {
        switch (charging, full) {
        case (true, _): self = .charging
        case (_, true): self = .full
        case (false, false), (false, nil), (nil, false): self = .discharging
        default: self = .unknown
        }
    }

    public var chineseLabel: String? {
        switch self {
        case .charging: return "充电中"
        case .full: return "已充满"
        case .discharging: return "未充电"
        case .unknown: return nil
        }
    }
}

public struct BatteryReading: Codable, Equatable, Sendable {
    public var percent: Int?
    public var charging: Bool?
    public var full: Bool?
    public var online: Bool?
    public var approximate: Bool
    public var percentStep: Int
    public var remainingMinutes: Int?

    public init(
        percent: Int?,
        charging: Bool? = nil,
        full: Bool? = nil,
        online: Bool? = nil,
        approximate: Bool = false,
        percentStep: Int = 1,
        remainingMinutes: Int? = nil
    ) {
        self.percent = percent
        self.charging = charging
        self.full = full
        self.online = online
        self.approximate = approximate
        self.percentStep = percentStep
        self.remainingMinutes = remainingMinutes
    }

    public var chargeState: ChargeState {
        ChargeState(charging: charging, full: full)
    }

    public static func percent(_ level: UInt8, charging: Bool, full: Bool? = nil) -> BatteryReading? {
        guard level <= 100 else { return nil }
        return BatteryReading(percent: Int(level), charging: charging, full: full)
    }
}

public struct EarbudBattery: Codable, Equatable, Sendable {
    public var leftPercent: Int?
    public var leftCharging: Bool?
    public var rightPercent: Int?
    public var rightCharging: Bool?
    public var casePercent: Int?
    public var caseCharging: Bool?
    public var lidOpen: Bool?

    public init(
        leftPercent: Int? = nil,
        leftCharging: Bool? = nil,
        rightPercent: Int? = nil,
        rightCharging: Bool? = nil,
        casePercent: Int? = nil,
        caseCharging: Bool? = nil,
        lidOpen: Bool? = nil
    ) {
        self.leftPercent = leftPercent
        self.leftCharging = leftCharging
        self.rightPercent = rightPercent
        self.rightCharging = rightCharging
        self.casePercent = casePercent
        self.caseCharging = caseCharging
        self.lidOpen = lidOpen
    }

    public var lowestBudPercent: Int? {
        let buds = [leftPercent, rightPercent].compactMap { $0 }
        return buds.min()
    }
}

public enum ProtocolTier: String, Codable, Equatable, Sendable {
    case builtIn = "built-in"
    case jsonPack = "json-pack"
}

public struct LoadedProtocolInfo: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var displayName: String
    public var tier: ProtocolTier
    public var enabled: Bool
    public var sourcePath: String?
    public var status: String?
    public var error: String?

    public init(
        id: String,
        displayName: String,
        tier: ProtocolTier,
        enabled: Bool,
        sourcePath: String? = nil,
        status: String? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.tier = tier
        self.enabled = enabled
        self.sourcePath = sourcePath
        self.status = status
        self.error = error
    }
}

public struct HIDElementInfo: Codable, Equatable, Sendable {
    public var usagePage: UInt16
    public var usage: UInt16
    public var reportID: UInt8
    public var reportSize: Int
    public var reportCount: Int
    public var logicalMinimum: Int
    public var logicalMaximum: Int
    public var isFeature: Bool

    public init(
        usagePage: UInt16,
        usage: UInt16,
        reportID: UInt8,
        reportSize: Int,
        reportCount: Int,
        logicalMinimum: Int,
        logicalMaximum: Int,
        isFeature: Bool
    ) {
        self.usagePage = usagePage
        self.usage = usage
        self.reportID = reportID
        self.reportSize = reportSize
        self.reportCount = reportCount
        self.logicalMinimum = logicalMinimum
        self.logicalMaximum = logicalMaximum
        self.isFeature = isFeature
    }
}

public struct HIDDeviceInfo: Codable, Equatable, Sendable {
    public var deviceId: String
    public var vendorID: UInt16
    public var productID: UInt16
    public var product: String?
    public var manufacturer: String?
    public var transport: String
    public var usagePage: UInt16
    public var usage: UInt16
    public var locationID: UInt32
    public var interfaceNumber: Int?
    public var reportDescriptor: Data
    public var batteryElements: [HIDElementInfo]

    public init(
        deviceId: String? = nil,
        vendorID: UInt16,
        productID: UInt16,
        product: String? = nil,
        manufacturer: String? = nil,
        transport: String = "USB",
        usagePage: UInt16 = 0,
        usage: UInt16 = 0,
        locationID: UInt32 = 0,
        interfaceNumber: Int? = nil,
        reportDescriptor: Data = Data(),
        batteryElements: [HIDElementInfo] = []
    ) {
        self.vendorID = vendorID
        self.productID = productID
        let prefix = transport.lowercased().contains("bluetooth") ? "bt" : "usb"
        self.deviceId = deviceId ?? StableDeviceID.make(transport: prefix, vendorID: vendorID, productID: productID)
        self.product = product
        self.manufacturer = manufacturer
        self.transport = transport
        self.usagePage = usagePage
        self.usage = usage
        self.locationID = locationID
        self.interfaceNumber = interfaceNumber
        self.reportDescriptor = reportDescriptor
        self.batteryElements = batteryElements
    }

    public var vidPidHex: String {
        String(format: "%04x:%04x", vendorID, productID)
    }
}

public enum StableDeviceID {
    public static func make(transport: String, vendorID: UInt16, productID: UInt16, slot: String? = nil) -> String {
        let base = String(format: "%@:%04x:%04x", transport.lowercased(), vendorID, productID)
        if let slot, !slot.isEmpty {
            return "\(base):\(slot)"
        }
        return base
    }

    public static func parseVidPid(_ text: String) -> (vid: UInt16, pid: UInt16)? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = cleaned.split(separator: ":").map(String.init)
        let candidate: [String]
        if parts.count == 2 {
            candidate = parts
        } else if parts.count >= 3, parts[0] == "usb" || parts[0] == "bt" {
            candidate = [parts[1], parts[2]]
        } else {
            return nil
        }
        let vStr = candidate[0].hasPrefix("0x") ? String(candidate[0].dropFirst(2)) : candidate[0]
        let pStr = candidate[1].hasPrefix("0x") ? String(candidate[1].dropFirst(2)) : candidate[1]
        guard let vid = UInt16(vStr, radix: 16), let pid = UInt16(pStr, radix: 16) else { return nil }
        return (vid, pid)
    }
}

public struct DeviceMatchDecision: Codable, Equatable, Sendable {
    public var matchedProtocolId: String?
    public var tier: ProtocolTier?
    public var displayName: String?
    public var firstUnmetRequirement: String?

    public init(
        matchedProtocolId: String? = nil,
        tier: ProtocolTier? = nil,
        displayName: String? = nil,
        firstUnmetRequirement: String? = nil
    ) {
        self.matchedProtocolId = matchedProtocolId
        self.tier = tier
        self.displayName = displayName
        self.firstUnmetRequirement = firstUnmetRequirement
    }

    public var isMatched: Bool { matchedProtocolId != nil }
}

public struct BatteryDeviceState: Identifiable, Codable, Equatable, Sendable {
    public var id: String { deviceId }
    public var deviceId: String
    public var name: String
    public var category: DeviceCategory
    public var transport: DeviceTransport
    public var vendorID: UInt16?
    public var productID: UInt16?
    public var reading: BatteryReading
    public var earbuds: EarbudBattery?
    public var protocolId: String?
    public var protocolTier: ProtocolTier?
    public var updatedAt: Date
    public var statusNote: String?

    public init(
        deviceId: String,
        name: String,
        category: DeviceCategory,
        transport: DeviceTransport,
        vendorID: UInt16? = nil,
        productID: UInt16? = nil,
        reading: BatteryReading,
        earbuds: EarbudBattery? = nil,
        protocolId: String? = nil,
        protocolTier: ProtocolTier? = nil,
        updatedAt: Date = Date(),
        statusNote: String? = nil
    ) {
        self.deviceId = deviceId
        self.name = name
        self.category = category
        self.transport = transport
        self.vendorID = vendorID
        self.productID = productID
        self.reading = reading
        self.earbuds = earbuds
        self.protocolId = protocolId
        self.protocolTier = protocolTier
        self.updatedAt = updatedAt
        self.statusNote = statusNote
    }

    /// Dedup key ignoring timestamp-only ticks and transient notes.
    public struct DedupKey: Equatable, Sendable {
        public let percent: Int?
        public let charging: Bool?
        public let full: Bool?
        public let online: Bool?
        public let earbuds: EarbudBattery?
        public let remainingMinutes: Int?
    }

    public var dedupKey: DedupKey {
        DedupKey(
            percent: reading.percent,
            charging: reading.charging,
            full: reading.full,
            online: reading.online,
            earbuds: earbuds,
            remainingMinutes: reading.remainingMinutes
        )
    }

    public var displayPercent: Int? {
        if let earbuds, let lowest = earbuds.lowestBudPercent {
            return lowest
        }
        return reading.percent
    }

    public var vidPidHex: String? {
        guard let vendorID, let productID else { return nil }
        return String(format: "%04x:%04x", vendorID, productID)
    }
}

public enum HexCoding {
    public static func decode(_ text: String) -> [UInt8]? {
        let cleaned = text
            .replacingOccurrences(of: ",", with: " ")
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")
        let tokens = cleaned.split(whereSeparator: { $0.isWhitespace })
        if tokens.isEmpty {
            let compact = cleaned.filter { !$0.isWhitespace }
            guard compact.isEmpty else { return nil }
            return []
        }
        var out: [UInt8] = []
        out.reserveCapacity(tokens.count)
        for token in tokens {
            let str = String(token)
            if str.count == 2 {
                guard let byte = UInt8(str, radix: 16) else { return nil }
                out.append(byte)
            } else if str.count == 1 {
                guard let byte = UInt8(str, radix: 16) else { return nil }
                out.append(byte)
            } else if str.count.isMultiple(of: 2) {
                var idx = str.startIndex
                while idx < str.endIndex {
                    let next = str.index(idx, offsetBy: 2)
                    guard let byte = UInt8(str[idx..<next], radix: 16) else { return nil }
                    out.append(byte)
                    idx = next
                }
            } else {
                return nil
            }
        }
        return out
    }

    public static func encode(_ bytes: [UInt8], separator: String = " ") -> String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: separator)
    }

    public static func parseUInt8(_ text: String) -> UInt8? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hex = cleaned.hasPrefix("0x") ? String(cleaned.dropFirst(2)) : cleaned
        return UInt8(hex, radix: 16)
    }

    public static func parseUInt16(_ text: String) -> UInt16? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hex = cleaned.hasPrefix("0x") ? String(cleaned.dropFirst(2)) : cleaned
        return UInt16(hex, radix: 16)
    }
}
