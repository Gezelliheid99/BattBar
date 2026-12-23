import Foundation

// MARK: - HID Report Descriptor Bit-Sum Matcher

public struct ParsedReportShape: Codable, Equatable, Sendable {
    public var reportID: UInt8
    public var type: String // "input", "output", "feature"
    public var bitLength: Int
    public var byteLength: Int { bitLength / 8 }

    public init(reportID: UInt8, type: String, bitLength: Int) {
        self.reportID = reportID
        self.type = type
        self.bitLength = bitLength
    }
}

public enum HIDReportMatcher {
    /// Parses HID report descriptor bytes and returns bit totals for each (reportID, mainTag).
    public static func parseShapes(_ descriptor: Data?) -> [ParsedReportShape] {
        guard let descriptor, !descriptor.isEmpty else { return [] }
        let bytes = [UInt8](descriptor)
        var index = 0
        var size = 0, count = 0, id = 0
        var stack: [(size: Int, count: Int, id: Int)] = []
        var totals: [UInt32: Int] = [:]

        while index < bytes.count {
            let prefix = bytes[index]; index += 1
            if prefix == 0xfe { return [] }
            var length = Int(prefix & 3)
            if length == 3 { length = 4 }
            if length > bytes.count - index { return [] }
            var value = 0
            for offset in 0..<length { value |= Int(bytes[index + offset]) << (8 * offset) }
            index += length
            let type = (prefix >> 2) & 3
            let tag = prefix >> 4

            if type == 1 {
                switch tag {
                case 7: size = value
                case 8: id = value
                case 9: count = value
                case 10:
                    if stack.count == 16 { return [] }
                    stack.append((size, count, id))
                case 11:
                    guard let restored = stack.popLast() else { return [] }
                    size = restored.size; count = restored.count; id = restored.id
                default: break
                }
            }
            if type == 0 && (tag == 8 || tag == 9 || tag == 11) {
                if size > 4096 || count > 4096 { return [] }
                let key = (UInt32(tag) << 8) | UInt32(id & 0xff)
                let newBits = (totals[key] ?? 0) + size * count
                if newBits > 4096 * 8 { return [] }
                totals[key] = newBits
            }
        }

        return totals.compactMap { key, bits -> ParsedReportShape? in
            guard bits > 0 else { return nil }
            let tag = UInt8(key >> 8)
            let reportID = UInt8(key & 0xff)
            let typeName: String
            switch tag {
            case 8: typeName = "input"
            case 9: typeName = "output"
            case 11: typeName = "feature"
            default: return nil
            }
            return ParsedReportShape(reportID: reportID, type: typeName, bitLength: bits)
        }.sorted {
            if $0.reportID != $1.reportID { return $0.reportID < $1.reportID }
            return $0.type < $1.type
        }
    }

    /// Sums the bit size of every main item with `mainTag` (8=Input, 9=Output, 11=Feature)
    /// belonging to `reportID`, requiring exact match with `payloadLength * 8`.
    public static func matches(_ descriptor: Data?, reportID: UInt8, mainTag: UInt8, payloadLength: Int) -> Bool {
        let typeName: String
        switch mainTag {
        case 8: typeName = "input"
        case 9: typeName = "output"
        case 11: typeName = "feature"
        default: return false
        }
        return parseShapes(descriptor).contains {
            $0.reportID == reportID && $0.type == typeName && $0.bitLength == payloadLength * 8
        }
    }
}

// MARK: - Tier-2 Pure-Data JSON Protocol Pack

public enum ProtocolMode: String, Codable, Equatable, Sendable {
    case passiveInput
    case singleQuery
    case featureQuery
}

public enum ChecksumKind: String, Codable, Equatable, Sendable {
    case sumEquals
    case sumByteAt
    case xorByteAt
}

public enum ChecksumScope: String, Codable, Equatable, Sendable {
    case beforeStrip
    case afterStrip
}

public struct ReportShape: Codable, Equatable, Sendable {
    public var reportID: String
    public var type: String // "input", "output", "feature"
    public var payloadLength: Int

    public init(reportID: String, type: String, payloadLength: Int) {
        self.reportID = reportID
        self.type = type
        self.payloadLength = payloadLength
    }

    public var parsedReportID: UInt8? { HexCoding.parseUInt8(reportID) }
    public var mainTag: UInt8? {
        switch type.lowercased() {
        case "input": return 8
        case "output": return 9
        case "feature": return 11
        default: return nil
        }
    }
}

public struct MatchSpec: Codable, Equatable, Sendable {
    public var vids: [String]
    public var pids: [String]?
    public var anyPID: Bool?
    public var usagePage: String?
    public var usagePages: [String]?
    public var usage: String?
    public var interfaceNumber: Int?
    public var shapes: [ReportShape]?

    public init(
        vids: [String],
        pids: [String]? = nil,
        anyPID: Bool? = nil,
        usagePage: String? = nil,
        usagePages: [String]? = nil,
        usage: String? = nil,
        interfaceNumber: Int? = nil,
        shapes: [ReportShape]? = nil
    ) {
        self.vids = vids
        self.pids = pids
        self.anyPID = anyPID
        self.usagePage = usagePage
        self.usagePages = usagePages
        self.usage = usage
        self.interfaceNumber = interfaceNumber
        self.shapes = shapes
    }

    public func unmetRequirement(for info: HIDDeviceInfo) -> String? {
        let parsedVids = vids.compactMap(HexCoding.parseUInt16)
        if !parsedVids.contains(info.vendorID) {
            return "vendorID \(String(format: "0x%04X", info.vendorID)) not in \(vids)"
        }
        if anyPID != true, let pids, !pids.isEmpty {
            let parsedPids = pids.compactMap(HexCoding.parseUInt16)
            if !parsedPids.contains(info.productID) {
                return "productID \(String(format: "0x%04X", info.productID)) not in \(pids)"
            }
        }
        if let usagePage, let expectedPage = HexCoding.parseUInt16(usagePage), info.usagePage != expectedPage {
            return "usagePage \(String(format: "0x%04X", info.usagePage)) != \(usagePage)"
        }
        if let usagePages, !usagePages.isEmpty {
            let parsedPages = usagePages.compactMap(HexCoding.parseUInt16)
            if !parsedPages.contains(info.usagePage) {
                return "usagePage \(String(format: "0x%04X", info.usagePage)) not in \(usagePages)"
            }
        }
        if let usage, let expectedUsage = HexCoding.parseUInt16(usage), info.usage != expectedUsage {
            return "usage \(String(format: "0x%04X", info.usage)) != \(usage)"
        }
        if let interfaceNumber, info.interfaceNumber != interfaceNumber {
            return "interfaceNumber \(info.interfaceNumber.map(String.init) ?? "nil") != \(interfaceNumber)"
        }
        if let shapes, !shapes.isEmpty {
            for shape in shapes {
                guard let rid = shape.parsedReportID, let tag = shape.mainTag else {
                    return "invalid shape \(shape.type) \(shape.reportID)"
                }
                if !HIDReportMatcher.matches(info.reportDescriptor, reportID: rid, mainTag: tag, payloadLength: shape.payloadLength) {
                    return "missing report shape \(shape.type) id=\(shape.reportID) len=\(shape.payloadLength)"
                }
            }
        }
        return nil
    }
}

public struct TransportSpec: Codable, Equatable, Sendable {
    public var reportID: String
    public var allowedInputReports: [String]?
    public var queryHex: String?
    public var queryLength: Int?
    public var responseLength: Int?
    public var featureDelayMs: Int?
    public var pollIntervalSec: Int?

    public init(
        reportID: String,
        allowedInputReports: [String]? = nil,
        queryHex: String? = nil,
        queryLength: Int? = nil,
        responseLength: Int? = nil,
        featureDelayMs: Int? = nil,
        pollIntervalSec: Int? = nil
    ) {
        self.reportID = reportID
        self.allowedInputReports = allowedInputReports
        self.queryHex = queryHex
        self.queryLength = queryLength
        self.responseLength = responseLength
        self.featureDelayMs = featureDelayMs
        self.pollIntervalSec = pollIntervalSec
    }

    public var parsedReportID: UInt8? { HexCoding.parseUInt8(reportID) }

    public func buildQueryPacket() -> Data? {
        guard let queryHex, let bytes = HexCoding.decode(queryHex), !bytes.isEmpty else { return nil }
        guard let targetLen = queryLength else { return Data(bytes) }
        guard targetLen >= bytes.count else { return nil }
        var padded = bytes
        if padded.count < targetLen {
            padded.append(contentsOf: repeatElement(0x00, count: targetLen - padded.count))
        }
        return Data(padded)
    }
}

public struct HeaderExpectation: Codable, Equatable, Sendable {
    public var offset: Int
    public var mask: String?
    public var value: String

    public init(offset: Int, mask: String? = nil, value: String) {
        self.offset = offset
        self.mask = mask
        self.value = value
    }
}

public struct ChecksumSpec: Codable, Equatable, Sendable {
    public var kind: ChecksumKind
    public var scope: ChecksumScope
    public var start: Int?
    public var end: Int?
    public var targetOffset: Int?
    public var seed: String?
    public var equals: String?

    public init(
        kind: ChecksumKind,
        scope: ChecksumScope,
        start: Int? = nil,
        end: Int? = nil,
        targetOffset: Int? = nil,
        seed: String? = nil,
        equals: String? = nil
    ) {
        self.kind = kind
        self.scope = scope
        self.start = start
        self.end = end
        self.targetOffset = targetOffset
        self.seed = seed
        self.equals = equals
    }

    public func verify(raw: [UInt8], payload: [UInt8], reportID: UInt8) -> Bool {
        let buffer = (scope == .beforeStrip) ? raw : payload
        let rangeStart = start ?? 0
        let rangeEnd = end ?? buffer.count
        guard rangeStart >= 0, rangeEnd <= buffer.count, rangeStart <= rangeEnd else { return false }

        let initialSeed: Int
        if let seedStr = seed {
            if seedStr.lowercased() == "reportid" {
                initialSeed = Int(reportID)
            } else if let parsed = HexCoding.parseUInt8(seedStr) {
                initialSeed = Int(parsed)
            } else {
                return false
            }
        } else {
            initialSeed = 0
        }

        switch kind {
        case .sumEquals:
            guard let equalsStr = equals, let expected = HexCoding.parseUInt8(equalsStr) else { return false }
            var sum = initialSeed
            for byte in buffer[rangeStart..<rangeEnd] { sum += Int(byte) }
            return UInt8(truncatingIfNeeded: sum) == expected
        case .sumByteAt:
            guard let targetOffset, targetOffset >= 0, targetOffset < buffer.count else { return false }
            var sum = initialSeed
            for byte in buffer[rangeStart..<rangeEnd] { sum += Int(byte) }
            return UInt8(truncatingIfNeeded: sum) == buffer[targetOffset]
        case .xorByteAt:
            guard let targetOffset, targetOffset >= 0, targetOffset < buffer.count else { return false }
            var xor = UInt8(truncatingIfNeeded: initialSeed)
            for byte in buffer[rangeStart..<rangeEnd] { xor ^= byte }
            return xor == buffer[targetOffset]
        }
    }
}

public struct FieldByteSpec: Codable, Equatable, Sendable {
    public var offset: Int
    public var mask: String?
    public var validRange: [Int]?
    public var equals: String?
    public var subtract: Int?
    public var multiply: Int?
    public var divide: Int?

    public init(
        offset: Int,
        mask: String? = nil,
        validRange: [Int]? = nil,
        equals: String? = nil,
        subtract: Int? = nil,
        multiply: Int? = nil,
        divide: Int? = nil
    ) {
        self.offset = offset
        self.mask = mask
        self.validRange = validRange
        self.equals = equals
        self.subtract = subtract
        self.multiply = multiply
        self.divide = divide
    }
}

public struct DecodeSpec: Codable, Equatable, Sendable {
    public var reportIDIncludedInBuffer: String? // "auto", "always", "never"
    public var expectedPayloadLengths: [Int]?
    public var headerEquals: [HeaderExpectation]?
    public var checksum: ChecksumSpec?
    public var percent: FieldByteSpec
    public var charging: FieldByteSpec?
    public var full: FieldByteSpec?
    public var online: FieldByteSpec?

    public init(
        reportIDIncludedInBuffer: String? = "auto",
        expectedPayloadLengths: [Int]? = nil,
        headerEquals: [HeaderExpectation]? = nil,
        checksum: ChecksumSpec? = nil,
        percent: FieldByteSpec,
        charging: FieldByteSpec? = nil,
        full: FieldByteSpec? = nil,
        online: FieldByteSpec? = nil
    ) {
        self.reportIDIncludedInBuffer = reportIDIncludedInBuffer
        self.expectedPayloadLengths = expectedPayloadLengths
        self.headerEquals = headerEquals
        self.checksum = checksum
        self.percent = percent
        self.charging = charging
        self.full = full
        self.online = online
    }
}

public struct ProtocolFixture: Codable, Equatable, Sendable {
    public var name: String
    public var reportID: String
    public var hex: String
    public var expectValid: Bool
    public var expectedPercent: Int?
    public var expectedCharging: Bool?
    public var expectedFull: Bool?
    public var expectedOnline: Bool?

    public init(
        name: String,
        reportID: String,
        hex: String,
        expectValid: Bool = true,
        expectedPercent: Int? = nil,
        expectedCharging: Bool? = nil,
        expectedFull: Bool? = nil,
        expectedOnline: Bool? = nil
    ) {
        self.name = name
        self.reportID = reportID
        self.hex = hex
        self.expectValid = expectValid
        self.expectedPercent = expectedPercent
        self.expectedCharging = expectedCharging
        self.expectedFull = expectedFull
        self.expectedOnline = expectedOnline
    }
}

public struct ProtocolVerification: Codable, Equatable, Sendable {
    public var status: String
    public var source: String?
    public var notes: String?

    public init(status: String, source: String? = nil, notes: String? = nil) {
        self.status = status
        self.source = source
        self.notes = notes
    }
}

public struct ProtocolPack: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var id: String
    public var displayName: String
    public var category: DeviceCategory
    public var mode: ProtocolMode
    public var match: MatchSpec
    public var transport: TransportSpec
    public var decode: DecodeSpec
    public var fixtures: [ProtocolFixture]?
    public var verification: ProtocolVerification?

    public init(
        schemaVersion: Int = 1,
        id: String,
        displayName: String,
        category: DeviceCategory,
        mode: ProtocolMode,
        match: MatchSpec,
        transport: TransportSpec,
        decode: DecodeSpec,
        fixtures: [ProtocolFixture]? = nil,
        verification: ProtocolVerification? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.displayName = displayName
        self.category = category
        self.mode = mode
        self.match = match
        self.transport = transport
        self.decode = decode
        self.fixtures = fixtures
        self.verification = verification
    }

    public func matches(_ info: HIDDeviceInfo) -> DeviceMatchDecision {
        if let reason = match.unmetRequirement(for: info) {
            return DeviceMatchDecision(firstUnmetRequirement: reason)
        }
        return DeviceMatchDecision(
            matchedProtocolId: id,
            tier: .jsonPack,
            displayName: displayName
        )
    }

    public func decodeReport(_ report: Data, reportID: UInt8) -> BatteryReading? {
        let raw = [UInt8](report)
        guard !raw.isEmpty else { return nil }

        let expectedID = transport.parsedReportID
        if let expectedID, reportID != expectedID {
            let allowed = (transport.allowedInputReports ?? []).compactMap(HexCoding.parseUInt8)
            if !allowed.contains(reportID) {
                return nil
            }
        }

        let payload = stripReportIDIfNeeded(raw: raw, reportID: reportID)
        if let lengths = decode.expectedPayloadLengths, !lengths.isEmpty, !lengths.contains(payload.count) {
            return nil
        }

        if let headers = decode.headerEquals {
            for exp in headers {
                guard exp.offset >= 0, exp.offset < payload.count,
                      let expectedVal = HexCoding.parseUInt8(exp.value) else { return nil }
                let mask = exp.mask.flatMap(HexCoding.parseUInt8) ?? 0xff
                if (payload[exp.offset] & mask) != expectedVal {
                    return nil
                }
            }
        }

        if let checksum = decode.checksum {
            guard checksum.verify(raw: raw, payload: payload, reportID: reportID) else {
                return nil
            }
        }

        guard decode.percent.offset >= 0, decode.percent.offset < payload.count else { return nil }
        let percentMask = decode.percent.mask.flatMap(HexCoding.parseUInt8) ?? 0xff
        let rawValue = Int(payload[decode.percent.offset] & percentMask)
        if let validRange = decode.percent.validRange, !validRange.isEmpty {
            let minR = validRange.first ?? 0
            let maxR = validRange.last ?? 100
            guard rawValue >= minR, rawValue <= maxR else { return nil }
        }
        let percentValue: Int
        if decode.percent.subtract != nil || decode.percent.multiply != nil || decode.percent.divide != nil {
            let div = decode.percent.divide ?? 1
            guard div > 0 else { return nil }
            let sub = decode.percent.subtract ?? 0
            let mul = decode.percent.multiply ?? 1
            percentValue = ((rawValue - sub) * mul + div / 2) / div
            guard percentValue >= 0, percentValue <= 100 else { return nil }
        } else {
            guard rawValue >= 0, rawValue <= 100 else { return nil }
            percentValue = rawValue
        }

        let charging = evaluateFlag(decode.charging, in: payload)
        let full = evaluateFlag(decode.full, in: payload)
        let online = evaluateFlag(decode.online, in: payload)

        return BatteryReading(
            percent: percentValue,
            charging: charging,
            full: full,
            online: online
        )
    }

    private func stripReportIDIfNeeded(raw: [UInt8], reportID: UInt8) -> [UInt8] {
        let mode = decode.reportIDIncludedInBuffer ?? "auto"
        switch mode {
        case "always":
            return raw.first == reportID ? Array(raw.dropFirst()) : raw
        case "never":
            return raw
        default:
            if let lengths = decode.expectedPayloadLengths,
               lengths.contains(raw.count - 1),
               raw.first == reportID {
                return Array(raw.dropFirst())
            }
            return raw
        }
    }

    private func evaluateFlag(_ spec: FieldByteSpec?, in payload: [UInt8]) -> Bool? {
        guard let spec, spec.offset >= 0, spec.offset < payload.count else { return nil }
        let mask = spec.mask.flatMap(HexCoding.parseUInt8) ?? 0xff
        let value = payload[spec.offset] & mask
        if let equals = spec.equals, let expected = HexCoding.parseUInt8(equals) {
            return value == expected
        }
        return value != 0
    }
}

// MARK: - Validation & Fixture Testing

public struct ProtocolTestResult: Codable, Equatable, Sendable {
    public var packId: String?
    public var schemaErrors: [String]
    public var fixtureResults: [FixtureResult]

    public struct FixtureResult: Codable, Equatable, Sendable {
        public var name: String
        public var passed: Bool
        public var detail: String
        public var reading: BatteryReading?

        public init(name: String, passed: Bool, detail: String, reading: BatteryReading? = nil) {
            self.name = name
            self.passed = passed
            self.detail = detail
            self.reading = reading
        }
    }

    public init(packId: String? = nil, schemaErrors: [String] = [], fixtureResults: [FixtureResult] = []) {
        self.packId = packId
        self.schemaErrors = schemaErrors
        self.fixtureResults = fixtureResults
    }

    public var isPassing: Bool {
        schemaErrors.isEmpty && fixtureResults.allSatisfy(\.passed)
    }
}

public enum ProtocolPackTester {
    public static func validateSchema(_ pack: ProtocolPack) -> [String] {
        var errors: [String] = []
        if pack.schemaVersion != 1 {
            errors.append("Unsupported schemaVersion: \(pack.schemaVersion) (expected 1)")
        }
        if pack.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("id must not be empty")
        }
        if pack.match.vids.isEmpty {
            errors.append("match.vids must contain at least one VID")
        }
        for v in pack.match.vids where HexCoding.parseUInt16(v) == nil {
            errors.append("Invalid VID hex: \(v)")
        }
        for p in pack.match.pids ?? [] where HexCoding.parseUInt16(p) == nil {
            errors.append("Invalid PID hex: \(p)")
        }
        for up in pack.match.usagePages ?? [] where HexCoding.parseUInt16(up) == nil {
            errors.append("Invalid usagePages hex: \(up)")
        }
        if let div = pack.decode.percent.divide, div <= 0 {
            errors.append("decode.percent.divide must be > 0")
        }
        if pack.transport.parsedReportID == nil {
            errors.append("Invalid transport.reportID hex: \(pack.transport.reportID)")
        }
        if pack.mode == .singleQuery || pack.mode == .featureQuery {
            guard pack.transport.buildQueryPacket() != nil else {
                errors.append("\(pack.mode.rawValue) mode requires a valid transport.queryHex")
                return errors
            }
        }
        if let cs = pack.decode.checksum {
            if cs.kind == .sumEquals && cs.equals == nil {
                errors.append("checksum kind 'sumEquals' requires 'equals'")
            }
            if (cs.kind == .sumByteAt || cs.kind == .xorByteAt) && cs.targetOffset == nil {
                errors.append("checksum kind '\(cs.kind.rawValue)' requires 'targetOffset'")
            }
        }
        return errors
    }

    public static func test(pack: ProtocolPack) -> ProtocolTestResult {
        let schemaErrors = validateSchema(pack)
        var fixtureResults: [ProtocolTestResult.FixtureResult] = []
        for fixture in pack.fixtures ?? [] {
            guard let rid = HexCoding.parseUInt8(fixture.reportID),
                  let bytes = HexCoding.decode(fixture.hex) else {
                fixtureResults.append(.init(
                    name: fixture.name,
                    passed: false,
                    detail: "Invalid fixture hex or reportID"
                ))
                continue
            }
            let reading = pack.decodeReport(Data(bytes), reportID: rid)
            if !fixture.expectValid {
                let passed = reading == nil
                fixtureResults.append(.init(
                    name: fixture.name,
                    passed: passed,
                    detail: passed ? "Correctly rejected invalid frame" : "Expected nil, got \(String(describing: reading))",
                    reading: reading
                ))
                continue
            }
            guard let reading else {
                fixtureResults.append(.init(
                    name: fixture.name,
                    passed: false,
                    detail: "Expected valid reading, got nil"
                ))
                continue
            }
            var mismatches: [String] = []
            if let exp = fixture.expectedPercent, reading.percent != exp {
                mismatches.append("percent expected \(exp) got \(String(describing: reading.percent))")
            }
            if let exp = fixture.expectedCharging, reading.charging != exp {
                mismatches.append("charging expected \(exp) got \(String(describing: reading.charging))")
            }
            if let exp = fixture.expectedFull, reading.full != exp {
                mismatches.append("full expected \(exp) got \(String(describing: reading.full))")
            }
            if let exp = fixture.expectedOnline, reading.online != exp {
                mismatches.append("online expected \(exp) got \(String(describing: reading.online))")
            }
            fixtureResults.append(.init(
                name: fixture.name,
                passed: mismatches.isEmpty,
                detail: mismatches.isEmpty ? "OK" : mismatches.joined(separator: "; "),
                reading: reading
            ))
        }
        return ProtocolTestResult(packId: pack.id, schemaErrors: schemaErrors, fixtureResults: fixtureResults)
    }

    public static func testFile(at url: URL) -> ProtocolTestResult {
        do {
            let data = try Data(contentsOf: url)
            let pack = try JSONDecoder().decode(ProtocolPack.self, from: data)
            return test(pack: pack)
        } catch {
            return ProtocolTestResult(schemaErrors: ["Failed to parse \(url.lastPathComponent): \(error.localizedDescription)"])
        }
    }
}

// MARK: - Loader (Startup + Manual Reload Only — No Permanent ProtocolWatcher)

public struct LoadedProtocolPack: Sendable {
    public var pack: ProtocolPack
    public var sourceURL: URL
}

public enum ProtocolPackLoader {
    public static var defaultUserDirectoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/battbar/protocols", isDirectory: true)
    }

    public static func loadAll(
        bundledDirectory: URL? = nil,
        userDirectory: URL = ProtocolPackLoader.defaultUserDirectoryURL,
        includeExternal: Bool = true
    ) -> (packs: [LoadedProtocolPack], errors: [LoadedProtocolInfo]) {
        var loadedById: [String: LoadedProtocolPack] = [:]
        var errors: [LoadedProtocolInfo] = []

        var directories: [URL] = []
        if let bundledDirectory {
            directories.append(bundledDirectory)
        } else if let resURL = Bundle.main.resourceURL?.appendingPathComponent("Protocols", isDirectory: true) {
            directories.append(resURL)
        }
        if includeExternal {
            directories.append(userDirectory)
        }

        let fm = FileManager.default
        let decoder = JSONDecoder()
        for dir in directories where fm.fileExists(atPath: dir.path) {
            guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard file.pathExtension.lowercased() == "json",
                      !file.lastPathComponent.hasSuffix(".draft.json") else { continue }
                do {
                    let data = try Data(contentsOf: file)
                    let pack = try decoder.decode(ProtocolPack.self, from: data)
                    let schemaErrors = ProtocolPackTester.validateSchema(pack)
                    if !schemaErrors.isEmpty {
                        errors.append(LoadedProtocolInfo(
                            id: pack.id,
                            displayName: pack.displayName,
                            tier: .jsonPack,
                            enabled: false,
                            sourcePath: file.path,
                            status: "invalid",
                            error: schemaErrors.joined(separator: "; ")
                        ))
                        continue
                    }
                    loadedById[pack.id] = LoadedProtocolPack(pack: pack, sourceURL: file)
                } catch {
                    errors.append(LoadedProtocolInfo(
                        id: file.lastPathComponent,
                        displayName: file.lastPathComponent,
                        tier: .jsonPack,
                        enabled: false,
                        sourcePath: file.path,
                        status: "invalid",
                        error: error.localizedDescription
                    ))
                }
            }
        }

        let packs = loadedById.values.sorted { $0.pack.id < $1.pack.id }
        return (packs, errors)
    }
}
