import Foundation

// MARK: - Tier-1 Built-In Protocols (Verified against BatteryHarbor)

public enum AulaF75Protocol {
    public static let id = "builtin.aula.f75"
    public static let displayName = "狼蛛键盘"
    public static let vendorID: UInt16 = 0x3554
    public static let productID: UInt16 = 0xFA09
    public static let usagePage: UInt16 = 0xFF02
    public static let usage: UInt16 = 0x0002
    public static let reportID: UInt8 = 0x13
    public static let payloadLength = 19

    public static func query() -> Data {
        var packet = [UInt8](repeating: 0, count: payloadLength)
        packet[0] = 0x4a
        packet[18] = 0x5d
        return Data(packet)
    }

    public static func matches(_ info: HIDDeviceInfo) -> DeviceMatchDecision {
        guard info.vendorID == vendorID else {
            return DeviceMatchDecision(firstUnmetRequirement: "vendorID != 0x3554")
        }
        guard info.productID == productID else {
            return DeviceMatchDecision(firstUnmetRequirement: "productID != 0xFA09")
        }
        guard info.usagePage == usagePage, info.usage == usage else {
            return DeviceMatchDecision(firstUnmetRequirement: "usage \(String(format: "0x%04X:0x%04X", info.usagePage, info.usage)) != 0xFF02:0x0002")
        }
        guard HIDReportMatcher.matches(info.reportDescriptor, reportID: reportID, mainTag: 8, payloadLength: payloadLength),
              HIDReportMatcher.matches(info.reportDescriptor, reportID: reportID, mainTag: 9, payloadLength: payloadLength) else {
            return DeviceMatchDecision(firstUnmetRequirement: "report shape 0x13 (19B in/out) missing")
        }
        return DeviceMatchDecision(matchedProtocolId: id, tier: .builtIn, displayName: displayName)
    }

    public static func decode(_ report: Data?, reportID: UInt8) -> BatteryReading? {
        guard reportID == self.reportID, let report, !report.isEmpty else { return nil }
        var payload = [UInt8](report)
        if payload.count >= 20 && payload[0] == reportID { payload.removeFirst() }

        // Push status / offline frames: 13 0A 01 00 04 <cmd> ...
        if payload.count >= 6, payload[0] == 0x0A, payload[1] == 0x01, payload[2] == 0x00, payload[3] == 0x04 {
            if payload[4] == 0x02 && payload[5] == 0x00 {
                return BatteryReading(percent: nil, charging: nil, online: false)
            }
            if payload[4] == 0x05, payload.count >= 7 {
                let level = payload[5]
                let flags = payload[6]
                let charging = (flags & 0xF0) != 0 && (flags & 0x0F) == 0
                if charging {
                    return BatteryReading(percent: nil, charging: true, online: true)
                }
                guard level >= 1, level <= 100 else { return nil }
                return BatteryReading(percent: Int(level), charging: false, online: true)
            }
            return nil
        }

        guard payload.count == payloadLength else { return nil }
        guard payload[0] & 0x7f == 0x4a, payload[1] == 1, payload[2] == 0, payload[3] == 2 else { return nil }
        var sum = Int(reportID)
        for value in payload[0..<18] { sum += Int(value) }
        guard UInt8(truncatingIfNeeded: sum) == payload[18] else { return nil }
        let flags = payload[5]
        let charging = (flags & 0xF0) != 0 && (flags & 0x0F) == 0
        // Cable mode pins the reported level at 100; expose charging without a false percent.
        if charging { return BatteryReading(percent: nil, charging: true) }
        guard payload[4] >= 1, payload[4] <= 100 else { return nil }
        return BatteryReading(percent: Int(payload[4]), charging: false)
    }
}

public enum CompxProtocol {
    public static let id = "builtin.compx.24g"
    public static let displayName = "Compx 2.4G Wireless"
    public static let vendorIDs: Set<UInt16> = [0x3554, 0x373B, 0x3710, 0x1B1C, 0x3770]
    public static let usagePage: UInt16 = 0xFF02
    public static let usage: UInt16 = 0x0002
    public static let reportID: UInt8 = 0x08
    public static let payloadLength = 16

    public static func query(command: UInt8 = 4) -> Data? {
        guard command == 3 || command == 4 else { return nil }
        var packet = [UInt8](repeating: 0, count: payloadLength)
        packet[0] = command
        packet[15] = UInt8(truncatingIfNeeded: 0x55 - 8 - Int(command))
        return Data(packet)
    }

    public static func matches(_ info: HIDDeviceInfo) -> DeviceMatchDecision {
        guard vendorIDs.contains(info.vendorID) else {
            return DeviceMatchDecision(firstUnmetRequirement: "vendorID \(String(format: "0x%04X", info.vendorID)) not in Compx VIDs")
        }
        guard HIDReportMatcher.matches(info.reportDescriptor, reportID: reportID, mainTag: 8, payloadLength: payloadLength),
              HIDReportMatcher.matches(info.reportDescriptor, reportID: reportID, mainTag: 9, payloadLength: payloadLength) else {
            return DeviceMatchDecision(firstUnmetRequirement: "report shape 0x08 (16B in/out) missing")
        }
        return DeviceMatchDecision(matchedProtocolId: id, tier: .builtIn, displayName: displayName)
    }

    public static func decode(_ report: Data?, reportID: UInt8, command: UInt8 = 4) -> BatteryReading? {
        guard reportID == self.reportID, command == 3 || command == 4, let report, !report.isEmpty else { return nil }
        var payload = [UInt8](report)
        if payload.count == 17 && payload[0] == reportID { payload.removeFirst() }
        guard payload.count == payloadLength, payload[0] == command, payload[1] == 0, payload[2] == 0,
              payload[3] == 0, payload[4] == (command == 3 ? 1 : 2) else { return nil }
        var sum = Int(reportID)
        for value in payload { sum += Int(value) }
        guard UInt8(truncatingIfNeeded: sum) == 0x55 else { return nil }
        if command == 3 {
            guard payload[5] <= 1 else { return nil }
            return BatteryReading(percent: nil, online: payload[5] == 1)
        }
        guard payload[6] <= 1 else { return nil }
        return BatteryReading.percent(payload[5], charging: payload[6] == 1)
    }
}

public enum RapooPassive07Protocol {
    public static let id = "builtin.rapoo.passive07"
    public static let displayName = "雷柏鼠标"
    public static let vendorID: UInt16 = 0x24AE
    public static let reportID: UInt8 = 0x07
    public static let payloadLength = 18
    public static let pokeReportID: UInt8 = 0x06
    public static let pokePayloadLength = 32

    public static func pokeQuery() -> Data {
        var packet = [UInt8](repeating: 0, count: pokePayloadLength)
        packet[0] = 0xA5
        packet[1] = 0xA3
        return Data(packet)
    }

    public static func matches(_ info: HIDDeviceInfo) -> DeviceMatchDecision {
        guard info.vendorID == vendorID else {
            return DeviceMatchDecision(firstUnmetRequirement: "vendorID != 0x24AE")
        }
        // Rapoo 0x07 vendor collection sits inside an interface whose PrimaryUsagePage is 0x0001:0x0006,
        // so match solely on VID + report descriptor shapes (never require primaryUsagePage == 0xFF00).
        guard HIDReportMatcher.matches(info.reportDescriptor, reportID: reportID, mainTag: 8, payloadLength: payloadLength),
              HIDReportMatcher.matches(info.reportDescriptor, reportID: reportID, mainTag: 9, payloadLength: payloadLength) else {
            return DeviceMatchDecision(firstUnmetRequirement: "report shape 0x07 (18B in/out) missing")
        }
        return DeviceMatchDecision(matchedProtocolId: id, tier: .builtIn, displayName: displayName)
    }

    public static func decode(_ report: Data?, reportID: UInt8) -> BatteryReading? {
        guard reportID == self.reportID, let report, !report.isEmpty else { return nil }
        var payload = [UInt8](report)
        if payload.count == payloadLength + 1 && payload[0] == reportID { payload.removeFirst() }
        guard payload.count == payloadLength else { return nil }
        let link = payload[0] & 0xF0
        guard link == 0x20 || link == 0x10 else { return nil }
        let level = payload[7]
        guard level >= 2, level <= 100 else { return nil }
        // Per battery-hub rapoo.js: charging bit is byte[7] (payload[6]) & 0x02.
        let charging = (payload[6] & 0x02) != 0
        return BatteryReading(percent: Int(level), charging: charging, online: true)
    }
}

public enum StandardHIDBattery {
    public static let usages: [(page: UInt16, usage: UInt16, label: String)] = [
        (0x0006, 0x0020, "Battery Strength"),
        (0x0085, 0x0064, "Relative State of Charge")
    ]

    public static func label(page: UInt16, usage: UInt16) -> String? {
        usages.first { $0.page == page && $0.usage == usage }?.label
    }

    public static func percent(raw: Int, logicalMin: Int = 0, logicalMax: Int) -> Int? {
        guard logicalMax > logicalMin, raw >= logicalMin, raw <= logicalMax else { return nil }
        let span = Double(logicalMax - logicalMin)
        return Int(((Double(raw - logicalMin) / span) * 100).rounded())
    }
}

public enum BuiltInProtocolCatalog {
    public static func listInfo(disabledIds: Set<String>) -> [LoadedProtocolInfo] {
        [
            LoadedProtocolInfo(
                id: AulaF75Protocol.id,
                displayName: AulaF75Protocol.displayName,
                tier: .builtIn,
                enabled: !disabledIds.contains(AulaF75Protocol.id),
                status: "verified"
            ),
            LoadedProtocolInfo(
                id: CompxProtocol.id,
                displayName: CompxProtocol.displayName,
                tier: .builtIn,
                enabled: !disabledIds.contains(CompxProtocol.id),
                status: "verified"
            ),
            LoadedProtocolInfo(
                id: RapooPassive07Protocol.id,
                displayName: RapooPassive07Protocol.displayName,
                tier: .builtIn,
                enabled: !disabledIds.contains(RapooPassive07Protocol.id),
                status: "verified"
            )
        ]
    }

    public static func match(_ info: HIDDeviceInfo, disabledIds: Set<String>) -> DeviceMatchDecision? {
        if !disabledIds.contains(AulaF75Protocol.id) {
            let decision = AulaF75Protocol.matches(info)
            if decision.isMatched { return decision }
        }
        if !disabledIds.contains(CompxProtocol.id) {
            let decision = CompxProtocol.matches(info)
            if decision.isMatched { return decision }
        }
        if !disabledIds.contains(RapooPassive07Protocol.id) {
            let decision = RapooPassive07Protocol.matches(info)
            if decision.isMatched { return decision }
        }
        return nil
    }
}
