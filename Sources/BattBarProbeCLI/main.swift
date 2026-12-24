import BattBarCore
import Foundation
import IOKit.hid

// MARK: - Output DTOs

struct HIDDeviceListEntry: Codable {
    var deviceId: String
    var vidPid: String
    var vendorID: String
    var productID: String
    var product: String?
    var manufacturer: String?
    var transport: String
    var usagePage: String
    var usage: String
    var interfaceNumber: Int?
    var descriptorLength: Int
    var batteryElementCount: Int
    var matched: Bool
    var matchedProtocolId: String?
    var matchedTier: String?
    var matchedDisplayName: String?
    var firstUnmetRequirement: String?
}

struct AppleBTListEntry: Codable {
    var deviceId: String
    var name: String
    var category: String
    var transport: String
    var vidPid: String?
    var percent: Int?
    var charging: Bool?
    var full: Bool?
    var protocolId: String?
}

struct ListOutput: Codable {
    var inputMonitoringAccess: Bool
    var appRunning: Bool
    var hidDevices: [HIDDeviceListEntry]
    var appleAndBluetoothDevices: [AppleBTListEntry]
}

struct FeatureReadEntry: Codable {
    var reportID: String
    var ok: Bool
    var hex: String?
    var length: Int?
    var error: String?
}

struct CapturedFrameEntry: Codable {
    var timestamp: String
    var interfaceNumber: Int?
    var usagePage: String
    var usage: String
    var reportID: String
    var length: Int
    var hex: String
}

struct WatchErrorEntry: Codable {
    var interfaceNumber: Int?
    var usagePage: String
    var usage: String
    var error: String
}

struct InspectInterfaceEntry: Codable {
    var deviceId: String
    var vidPid: String
    var product: String?
    var manufacturer: String?
    var transport: String
    var usagePage: String
    var usage: String
    var interfaceNumber: Int?
    var locationID: UInt32
    var descriptorLength: Int
    var descriptorHex: String
    var reportShapes: [ParsedReportShape]
    var batteryElements: [HIDElementInfo]
    var match: DeviceMatchDecision
    var featureReports: [FeatureReadEntry]?
}

struct InspectOutput: Codable {
    var inputMonitoringAccess: Bool
    var appRunning: Bool
    var ipcPauseAttempted: Bool
    var ipcPauseAcked: Bool?
    var watchSeconds: Double?
    var watchWarning: String?
    var interfaces: [InspectInterfaceEntry]
    var capturedFrames: [CapturedFrameEntry]?
    var watchErrors: [WatchErrorEntry]?
}

struct SendOutput: Codable {
    var deviceId: String
    var vidPid: String
    var type: String
    var reportID: String
    var sentHex: String
    var sendResult: String
    var ok: Bool
    var ipcPaused: Bool
    var replies: [CapturedFrameEntry]
    var error: String?
}

// MARK: - Helpers

enum CLIError: Error, LocalizedError {
    case usage(String)
    case runtime(String, exitCode: Int32)

    var errorDescription: String? {
        switch self {
        case .usage(let msg): return msg
        case .runtime(let msg, _): return msg
        }
    }

    var exitCode: Int32 {
        switch self {
        case .usage: return 2
        case .runtime(_, let code): return code
        }
    }
}

func makeEngine() -> BatteryEngine {
    let cwdProtocols = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Protocols", isDirectory: true)
    let bundledDir = FileManager.default.fileExists(atPath: cwdProtocols.path) ? cwdProtocols : nil
    return BatteryEngine(bundledProtocolsDirectory: bundledDir)
}

func hex16(_ v: UInt16) -> String {
    String(format: "0x%04x", v)
}

func hex8(_ v: UInt8) -> String {
    String(format: "0x%02x", v)
}

func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(value)
    if let text = String(data: data, encoding: .utf8) {
        print(text)
    }
}

func printStderr(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

func isoTimestamp(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: date)
}

func formatIOReturn(_ code: IOReturn) -> String {
    String(format: "IOReturn 0x%08x (%d)", UInt32(bitPattern: code), code)
}

func matchesSelector(_ info: HIDDeviceInfo, selector: String) -> Bool {
    let lower = selector.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if info.deviceId.lowercased() == lower { return true }
    if info.vidPidHex.lowercased() == lower { return true }
    if let parsed = StableDeviceID.parseVidPid(lower) {
        return info.vendorID == parsed.vid && info.productID == parsed.pid
    }
    return false
}

func usageText() -> String {
    """
    battbar-probe — read-only inspection & safe protocol probing CLI for BattBar

    USAGE:
      battbar-probe list [--json]
      battbar-probe inspect [--device <id|vid:pid>] [--read-feature] [--watch <seconds>] [--json]
      battbar-probe send --device <id|vid:pid> --report-id <hex> --hex <bytes> [--type output|feature] --confirm-write [--timeout <ms>]
      battbar-probe test <path/to/protocol.json>

    NOTES:
      - `list`, `inspect`, and `test` are strictly read-only.
      - `send` requires `--confirm-write` and refuses to run if BattBarApp is running
        and does not acknowledge the ProbeIPC pause request.
    """
}

// MARK: - Command: list

func runList(args: [String]) throws {
    var asJSON = false
    for arg in args {
        switch arg {
        case "--json":
            asJSON = true
        case "--help", "-h":
            print(usageText())
            return
        default:
            throw CLIError.usage("Unknown option for `list`: \(arg)")
        }
    }

    let engine = makeEngine()
    let inputAccess = HIDEnumerator.hasInputMonitoringAccess()
    let appRunning = ProbeIPC.isAppRunning()

    let hidEntries: [HIDDeviceListEntry] = HIDEnumerator.enumerateDevices().map { info in
        let decision = engine.matchDevice(info)
        return HIDDeviceListEntry(
            deviceId: info.deviceId,
            vidPid: info.vidPidHex,
            vendorID: hex16(info.vendorID),
            productID: hex16(info.productID),
            product: info.product,
            manufacturer: info.manufacturer,
            transport: info.transport,
            usagePage: hex16(info.usagePage),
            usage: hex16(info.usage),
            interfaceNumber: info.interfaceNumber,
            descriptorLength: info.reportDescriptor.count,
            batteryElementCount: info.batteryElements.count,
            matched: decision.isMatched,
            matchedProtocolId: decision.matchedProtocolId,
            matchedTier: decision.tier?.rawValue,
            matchedDisplayName: decision.displayName,
            firstUnmetRequirement: decision.firstUnmetRequirement
        )
    }

    var appleBT: [AppleBTListEntry] = []
    if let mac = ApplePowerSourceReader.readMacBookBattery() {
        appleBT.append(AppleBTListEntry(
            deviceId: mac.deviceId,
            name: mac.name,
            category: mac.category.rawValue,
            transport: mac.transport.rawValue,
            vidPid: mac.vidPidHex,
            percent: mac.reading.percent,
            charging: mac.reading.charging,
            full: mac.reading.full,
            protocolId: mac.protocolId
        ))
    }
    for acc in SystemAccessoryPowerSourceReader.readDevices() {
        appleBT.append(AppleBTListEntry(
            deviceId: acc.deviceId,
            name: acc.name,
            category: acc.category.rawValue,
            transport: acc.transport.rawValue,
            vidPid: acc.vidPidHex,
            percent: acc.reading.percent,
            charging: acc.reading.charging,
            full: acc.reading.full,
            protocolId: acc.protocolId
        ))
    }
    for bt in ClassicBluetoothIORegistryReader.readDevices() {
        appleBT.append(AppleBTListEntry(
            deviceId: bt.deviceId,
            name: bt.name,
            category: bt.category.rawValue,
            transport: bt.transport.rawValue,
            vidPid: bt.vidPidHex,
            percent: bt.reading.percent,
            charging: bt.reading.charging,
            full: bt.reading.full,
            protocolId: bt.protocolId
        ))
    }

    if asJSON {
        try printJSON(ListOutput(
            inputMonitoringAccess: inputAccess,
            appRunning: appRunning,
            hidDevices: hidEntries,
            appleAndBluetoothDevices: appleBT
        ))
        return
    }

    print("BattBarApp running: \(appRunning ? "yes" : "no") | Input Monitoring: \(inputAccess ? "granted" : "not granted")")
    print("\nApple / Classic Bluetooth (\(appleBT.count)):")
    for dev in appleBT {
        let pct = dev.percent.map { "\($0)%" } ?? "n/a"
        let chg = dev.charging == true ? " [charging]" : (dev.full == true ? " [full]" : "")
        print("  - \(dev.deviceId)  \(dev.name)  \(pct)\(chg)  (\(dev.protocolId ?? "none"))")
    }

    print("\nHID Interfaces (\(hidEntries.count)):")
    for entry in hidEntries {
        let name = entry.product ?? "(unnamed)"
        let iface = entry.interfaceNumber.map { "if\($0)" } ?? "if-"
        let matchText: String
        if entry.matched {
            matchText = "MATCH \(entry.matchedProtocolId ?? "") [\(entry.matchedTier ?? "")]"
        } else {
            matchText = "UNMATCHED (\(entry.firstUnmetRequirement ?? "no matching protocol"))"
        }
        print("  - \(entry.vidPid)  \(entry.usagePage):\(entry.usage)  \(iface)  desc=\(entry.descriptorLength)B  \(name)  -> \(matchText)")
    }
}

// MARK: - Command: inspect

private final class WatchCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var frames: [CapturedFrameEntry] = []
    private var errors: [WatchErrorEntry] = []

    func append(frame: CapturedFrameEntry) {
        lock.withLock { frames.append(frame) }
    }

    func append(error: WatchErrorEntry) {
        lock.withLock { errors.append(error) }
    }

    func snapshot() -> (frames: [CapturedFrameEntry], errors: [WatchErrorEntry]) {
        lock.withLock {
            (frames.sorted { $0.timestamp < $1.timestamp }, errors)
        }
    }
}

private final class UncheckedDeviceBox: @unchecked Sendable {
    let device: IOHIDDevice
    init(_ device: IOHIDDevice) { self.device = device }
}

func watchHandles(
    handles: [(info: HIDDeviceInfo, device: IOHIDDevice)],
    duration: TimeInterval
) -> (frames: [CapturedFrameEntry], errors: [WatchErrorEntry]) {
    let collector = WatchCollector()
    let group = DispatchGroup()

    for (info, device) in handles {
        let box = UncheckedDeviceBox(device)
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            defer { group.leave() }
            let rc = HIDEnumerator.watchInputReports(device: box.device, duration: duration) { frame in
                collector.append(frame: CapturedFrameEntry(
                    timestamp: isoTimestamp(frame.timestamp),
                    interfaceNumber: info.interfaceNumber,
                    usagePage: hex16(info.usagePage),
                    usage: hex16(info.usage),
                    reportID: hex8(frame.reportID),
                    length: frame.data.count,
                    hex: HexCoding.encode([UInt8](frame.data))
                ))
            }
            if rc != kIOReturnSuccess {
                collector.append(error: WatchErrorEntry(
                    interfaceNumber: info.interfaceNumber,
                    usagePage: hex16(info.usagePage),
                    usage: hex16(info.usage),
                    error: formatIOReturn(rc)
                ))
            }
        }
    }

    group.wait()
    return collector.snapshot()
}

func runInspect(args: [String]) throws {
    var deviceSelector: String?
    var readFeature = false
    var watchSeconds: Double?
    var asJSON = false

    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--device":
            guard i + 1 < args.count else { throw CLIError.usage("Missing value for --device") }
            deviceSelector = args[i + 1]
            i += 2
        case "--read-feature":
            readFeature = true
            i += 1
        case "--watch":
            guard i + 1 < args.count, let secs = Double(args[i + 1]), secs > 0 else {
                throw CLIError.usage("--watch requires a positive number of seconds")
            }
            watchSeconds = min(secs, 120.0)
            i += 2
        case "--json":
            asJSON = true
            i += 1
        case "--help", "-h":
            print(usageText())
            return
        default:
            throw CLIError.usage("Unknown option for `inspect`: \(arg)")
        }
    }

    if (readFeature || watchSeconds != nil) && deviceSelector == nil {
        throw CLIError.usage("`--read-feature` and `--watch` require `--device <id|vid:pid>`")
    }

    let engine = makeEngine()
    let inputAccess = HIDEnumerator.hasInputMonitoringAccess()
    let appRunning = ProbeIPC.isAppRunning()
    let probeIPC = ProbeIPC()

    let matchedHandles: [(info: HIDDeviceInfo, device: IOHIDDevice)]
    if let selector = deviceSelector {
        if let parsed = StableDeviceID.parseVidPid(selector) {
            matchedHandles = HIDEnumerator.findMatchingHandles(vendorID: parsed.vid, productID: parsed.pid)
                .filter { matchesSelector($0.info, selector: selector) }
                .sorted {
                    if $0.info.usagePage != $1.info.usagePage { return $0.info.usagePage < $1.info.usagePage }
                    return $0.info.usage < $1.info.usage
                }
        } else {
            let all = HIDEnumerator.enumerateDevices().filter { matchesSelector($0, selector: selector) }
            guard let first = all.first else {
                throw CLIError.runtime("No HID device matched selector '\(selector)'", exitCode: 1)
            }
            matchedHandles = HIDEnumerator.findMatchingHandles(vendorID: first.vendorID, productID: first.productID)
                .filter { matchesSelector($0.info, selector: selector) }
                .sorted {
                    if $0.info.usagePage != $1.info.usagePage { return $0.info.usagePage < $1.info.usagePage }
                    return $0.info.usage < $1.info.usage
                }
        }
        guard !matchedHandles.isEmpty else {
            throw CLIError.runtime("No HID device matched selector '\(selector)'", exitCode: 1)
        }
    } else {
        matchedHandles = []
    }

    var ipcPauseAttempted = false
    var ipcPauseAcked: Bool?
    var pauseToken: String?
    var lockedTarget: (UInt16, UInt16)?

    if (watchSeconds != nil || readFeature), let first = matchedHandles.first {
        let vid = first.info.vendorID
        let pid = first.info.productID
        let ttl = max((watchSeconds ?? 0) + 10.0, 20.0)
        _ = try? probeIPC.acquireLockfile(vendorID: vid, productID: pid, command: "inspect", ttlSec: ttl)
        lockedTarget = (vid, pid)

        if appRunning && watchSeconds != nil {
            ipcPauseAttempted = true
            pauseToken = probeIPC.requestPause(vendorID: vid, productID: pid, ttlSec: ttl, timeout: 1.5)
            ipcPauseAcked = (pauseToken != nil)
        }
    }

    defer {
        if let token = pauseToken {
            probeIPC.sendResume(token: token)
        }
        if let (vid, pid) = lockedTarget {
            probeIPC.releaseLockfile(vendorID: vid, productID: pid)
        }
    }

    var interfaceEntries: [InspectInterfaceEntry] = []
    let sourceInfos: [(info: HIDDeviceInfo, device: IOHIDDevice?)] = deviceSelector != nil
        ? matchedHandles.map { ($0.info, $0.device) }
        : HIDEnumerator.enumerateDevices().map { ($0, nil) }

    for (info, device) in sourceInfos {
        let shapes = HIDReportMatcher.parseShapes(info.reportDescriptor)
        var featureResults: [FeatureReadEntry]?
        if readFeature, let device {
            var reportIDs = Set<UInt8>()
            for el in info.batteryElements where el.isFeature {
                reportIDs.insert(el.reportID)
            }
            for shape in shapes where shape.type == "feature" {
                reportIDs.insert(shape.reportID)
            }
            var reads: [FeatureReadEntry] = []
            for rid in reportIDs.sorted() {
                switch HIDEnumerator.getFeatureReport(device: device, reportID: rid) {
                case .success(let data):
                    reads.append(FeatureReadEntry(
                        reportID: hex8(rid),
                        ok: true,
                        hex: HexCoding.encode([UInt8](data)),
                        length: data.count,
                        error: nil
                    ))
                case .failure(let err):
                    reads.append(FeatureReadEntry(
                        reportID: hex8(rid),
                        ok: false,
                        hex: nil,
                        length: nil,
                        error: err.localizedDescription
                    ))
                }
            }
            featureResults = reads
        }

        interfaceEntries.append(InspectInterfaceEntry(
            deviceId: info.deviceId,
            vidPid: info.vidPidHex,
            product: info.product,
            manufacturer: info.manufacturer,
            transport: info.transport,
            usagePage: hex16(info.usagePage),
            usage: hex16(info.usage),
            interfaceNumber: info.interfaceNumber,
            locationID: info.locationID,
            descriptorLength: info.reportDescriptor.count,
            descriptorHex: HexCoding.encode([UInt8](info.reportDescriptor)),
            reportShapes: shapes,
            batteryElements: info.batteryElements,
            match: engine.matchDevice(info),
            featureReports: featureResults
        ))
    }

    var capturedFrames: [CapturedFrameEntry]?
    var watchErrors: [WatchErrorEntry]?
    var watchWarning: String?

    if let secs = watchSeconds {
        if !inputAccess {
            watchWarning = "Input Monitoring permission is not granted (TCC). Non-permitted HID interfaces may return kIOReturnNotPermitted (0xe00002e2)."
        }
        if appRunning && ipcPauseAcked == false {
            let note = "BattBarApp is running but did not acknowledge ProbeIPC pause; watching passively anyway."
            watchWarning = watchWarning.map { "\($0) \(note)" } ?? note
        }
        let result = watchHandles(handles: matchedHandles, duration: secs)
        capturedFrames = result.frames
        watchErrors = result.errors.isEmpty ? nil : result.errors
    }

    let output = InspectOutput(
        inputMonitoringAccess: inputAccess,
        appRunning: appRunning,
        ipcPauseAttempted: ipcPauseAttempted,
        ipcPauseAcked: ipcPauseAcked,
        watchSeconds: watchSeconds,
        watchWarning: watchWarning,
        interfaces: interfaceEntries,
        capturedFrames: capturedFrames,
        watchErrors: watchErrors
    )

    if asJSON {
        try printJSON(output)
        return
    }

    print("Input Monitoring: \(inputAccess ? "granted" : "not granted") | BattBarApp running: \(appRunning ? "yes" : "no")")
    if let warning = watchWarning {
        print("Warning: \(warning)")
    }
    for iface in interfaceEntries {
        print("\n=== \(iface.vidPid)  \(iface.usagePage):\(iface.usage)  if=\(iface.interfaceNumber.map(String.init) ?? "-")  \(iface.product ?? "(unnamed)") ===")
        print("  deviceId: \(iface.deviceId) | transport: \(iface.transport) | descriptor: \(iface.descriptorLength)B")
        if iface.match.isMatched {
            print("  match: \(iface.match.matchedProtocolId ?? "") [\(iface.match.tier?.rawValue ?? "")]")
        } else {
            print("  match: UNMATCHED (\(iface.match.firstUnmetRequirement ?? "no matching protocol"))")
        }
        if !iface.reportShapes.isEmpty {
            let summary = iface.reportShapes.map { "\($0.type):id=\(hex8($0.reportID)):\($0.bitLength)b(\($0.byteLength)B)" }.joined(separator: ", ")
            print("  shapes: \(summary)")
        } else {
            print("  shapes: (none parsed)")
        }
        print("  descriptorHex: \(iface.descriptorHex.isEmpty ? "(empty)" : iface.descriptorHex)")
        if let features = iface.featureReports {
            if features.isEmpty {
                print("  featureReports: (none declared in descriptor)")
            } else {
                for f in features {
                    if f.ok {
                        print("  feature[\(f.reportID)] (\(f.length ?? 0)B): \(f.hex ?? "")")
                    } else {
                        print("  feature[\(f.reportID)] ERROR: \(f.error ?? "unknown")")
                    }
                }
            }
        }
    }

    if let errs = watchErrors, !errs.isEmpty {
        print("\nWatch errors (\(errs.count)):")
        for e in errs {
            print("  - \(e.usagePage):\(e.usage) if=\(e.interfaceNumber.map(String.init) ?? "-"): \(e.error)")
        }
    }
    if let frames = capturedFrames {
        print("\nCaptured input frames (\(frames.count)):")
        for f in frames {
            print("  [\(f.timestamp)] \(f.usagePage):\(f.usage) id=\(f.reportID) (\(f.length)B): \(f.hex)")
        }
    }
}

// MARK: - Command: send

func runSend(args: [String]) throws {
    var deviceSelector: String?
    var reportIDText: String?
    var hexText: String?
    var reportType = "output"
    var confirmWrite = false
    var timeoutMs = 1500
    var asJSON = false

    var i = 0
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "--device":
            guard i + 1 < args.count else { throw CLIError.usage("Missing value for --device") }
            deviceSelector = args[i + 1]
            i += 2
        case "--report-id":
            guard i + 1 < args.count else { throw CLIError.usage("Missing value for --report-id") }
            reportIDText = args[i + 1]
            i += 2
        case "--hex":
            guard i + 1 < args.count else { throw CLIError.usage("Missing value for --hex") }
            hexText = args[i + 1]
            i += 2
        case "--type":
            guard i + 1 < args.count else { throw CLIError.usage("Missing value for --type") }
            reportType = args[i + 1].lowercased()
            i += 2
        case "--timeout":
            guard i + 1 < args.count, let ms = Int(args[i + 1]), ms >= 0 else {
                throw CLIError.usage("--timeout requires a non-negative integer (ms)")
            }
            timeoutMs = min(ms, 30_000)
            i += 2
        case "--confirm-write":
            confirmWrite = true
            i += 1
        case "--json":
            asJSON = true
            i += 1
        case "--help", "-h":
            print(usageText())
            return
        default:
            throw CLIError.usage("Unknown option for `send`: \(arg)")
        }
    }

    guard confirmWrite else {
        throw CLIError.runtime("Refusing to write to HID hardware without explicit --confirm-write flag.", exitCode: 2)
    }
    guard let selector = deviceSelector else {
        throw CLIError.usage("`send` requires --device <id|vid:pid>")
    }
    guard let ridText = reportIDText, let reportID = HexCoding.parseUInt8(ridText) else {
        throw CLIError.usage("`send` requires a valid hex byte for --report-id")
    }
    guard let payloadHex = hexText, let payloadBytes = HexCoding.decode(payloadHex), !payloadBytes.isEmpty else {
        throw CLIError.usage("`send` requires non-empty hex bytes for --hex")
    }
    let ioType: IOHIDReportType
    switch reportType {
    case "output": ioType = kIOHIDReportTypeOutput
    case "feature": ioType = kIOHIDReportTypeFeature
    default: throw CLIError.usage("--type must be 'output' or 'feature'")
    }

    guard let parsed = StableDeviceID.parseVidPid(selector) else {
        throw CLIError.usage("Invalid --device selector '\(selector)' (expected <id|vid:pid>)")
    }

    let handles = HIDEnumerator.findMatchingHandles(vendorID: parsed.vid, productID: parsed.pid)
        .filter { matchesSelector($0.info, selector: selector) }
    guard let target = handles.first else {
        throw CLIError.runtime("No HID device matched selector '\(selector)'", exitCode: 1)
    }

    // Prefer an interface whose descriptor declares this report ID + type, if present.
    let chosen: (info: HIDDeviceInfo, device: IOHIDDevice) = handles.first { candidate in
        HIDReportMatcher.parseShapes(candidate.info.reportDescriptor).contains {
            $0.reportID == reportID && $0.type == reportType
        }
    } ?? target

    let probeIPC = ProbeIPC()
    let appRunning = ProbeIPC.isAppRunning()
    let ttlSec = max(Double(timeoutMs) / 1000.0 + 10.0, 15.0)
    _ = try? probeIPC.acquireLockfile(vendorID: parsed.vid, productID: parsed.pid, command: "send", ttlSec: ttlSec)

    var pauseToken: String?
    defer {
        if let token = pauseToken {
            probeIPC.sendResume(token: token)
        }
        probeIPC.releaseLockfile(vendorID: parsed.vid, productID: parsed.pid)
    }

    if appRunning {
        guard let token = probeIPC.requestPause(vendorID: parsed.vid, productID: parsed.pid, ttlSec: ttlSec, timeout: 1.5) else {
            throw CLIError.runtime(
                "BattBarApp is running and failed to acknowledge ProbeIPC pause; refusing to send frame.",
                exitCode: 3
            )
        }
        pauseToken = token
    }

    let exchange = HIDEnumerator.exchangeReport(
        device: chosen.device,
        reportID: reportID,
        payload: Data(payloadBytes),
        type: ioType,
        timeout: Double(timeoutMs) / 1000.0
    )
    let sendRC = exchange.sendResult
    let replies: [CapturedFrameEntry] = exchange.replies.map { frame in
        CapturedFrameEntry(
            timestamp: isoTimestamp(frame.timestamp),
            interfaceNumber: chosen.info.interfaceNumber,
            usagePage: hex16(chosen.info.usagePage),
            usage: hex16(chosen.info.usage),
            reportID: hex8(frame.reportID),
            length: frame.data.count,
            hex: HexCoding.encode([UInt8](frame.data))
        )
    }

    let out = SendOutput(
        deviceId: chosen.info.deviceId,
        vidPid: chosen.info.vidPidHex,
        type: reportType,
        reportID: hex8(reportID),
        sentHex: HexCoding.encode(payloadBytes),
        sendResult: formatIOReturn(sendRC),
        ok: sendRC == kIOReturnSuccess,
        ipcPaused: pauseToken != nil,
        replies: replies,
        error: sendRC == kIOReturnSuccess ? nil : formatIOReturn(sendRC)
    )

    if asJSON {
        try printJSON(out)
    } else {
        print("send \(out.vidPid) [\(out.type)] id=\(out.reportID) (\(payloadBytes.count)B): \(out.sendResult)")
        if !replies.isEmpty {
            print("Replies (\(replies.count)):")
            for r in replies {
                print("  [\(r.timestamp)] id=\(r.reportID) (\(r.length)B): \(r.hex)")
            }
        } else {
            print("Replies: (none within \(timeoutMs) ms)")
        }
    }

    if sendRC != kIOReturnSuccess {
        throw CLIError.runtime("HID write failed: \(formatIOReturn(sendRC))", exitCode: 1)
    }
}

// MARK: - Command: test

func runTest(args: [String]) throws {
    var asJSON = false
    var path: String?
    for arg in args {
        switch arg {
        case "--json":
            asJSON = true
        case "--help", "-h":
            print(usageText())
            return
        default:
            if path == nil {
                path = arg
            } else {
                throw CLIError.usage("Unexpected argument for `test`: \(arg)")
            }
        }
    }

    guard let filePath = path else {
        throw CLIError.usage("`test` requires <path/to/protocol.json>")
    }

    let url = URL(fileURLWithPath: filePath)
    let result = ProtocolPackTester.testFile(at: url)

    if asJSON {
        try printJSON(result)
    } else {
        let label = result.packId ?? url.lastPathComponent
        print("Protocol pack: \(label) (\(url.path))")
        if !result.schemaErrors.isEmpty {
            print("Schema errors (\(result.schemaErrors.count)):")
            for err in result.schemaErrors {
                print("  [FAIL] \(err)")
            }
        } else {
            print("Schema: [PASS]")
        }
        if result.fixtureResults.isEmpty {
            print("Fixtures: (none)")
        } else {
            let passedCount = result.fixtureResults.filter(\.passed).count
            print("Fixtures (\(passedCount)/\(result.fixtureResults.count) passed):")
            for fix in result.fixtureResults {
                let tag = fix.passed ? "PASS" : "FAIL"
                let readingSummary: String
                if let r = fix.reading {
                    let p = r.percent.map { "\($0)%" } ?? "nil"
                    let c = r.charging.map { "charging=\($0)" } ?? "charging=nil"
                    readingSummary = " [\(p), \(c)]"
                } else {
                    readingSummary = ""
                }
                print("  [\(tag)] \(fix.name): \(fix.detail)\(readingSummary)")
            }
        }
        print("Result: \(result.isPassing ? "PASS" : "FAIL")")
    }

    if !result.isPassing {
        exit(1)
    }
}

// MARK: - Entry Point

@main
struct BattBarProbeCLIMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else {
            print(usageText())
            exit(2)
        }
        let rest = Array(args.dropFirst())

        do {
            switch command {
            case "list":
                try runList(args: rest)
            case "inspect":
                try runInspect(args: rest)
            case "send":
                try runSend(args: rest)
            case "test":
                try runTest(args: rest)
            case "--help", "-h", "help":
                print(usageText())
            default:
                throw CLIError.usage("Unknown command: \(command)\n\n\(usageText())")
            }
        } catch let err as CLIError {
            printStderr("Error: \(err.localizedDescription)")
            exit(err.exitCode)
        } catch {
            printStderr("Error: \(error.localizedDescription)")
            exit(1)
        }
    }
}
