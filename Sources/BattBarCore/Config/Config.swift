import CryptoKit
import Foundation

public enum MenuBarStyle: String, Codable, CaseIterable, Sendable {
    case nativeMinimal = "native-minimal"
    case pill
    case bar
    case stacked
}

public struct MenuBarLanes: Codable, Equatable, Sendable {
    public var shown: [String]
    public var popover: [String]
    public var hidden: [String]
    public var unknownFields: [String: JSONValue]

    public init(
        shown: [String] = [],
        popover: [String] = [],
        hidden: [String] = [],
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.shown = shown
        self.popover = popover
        self.hidden = hidden
        self.unknownFields = unknownFields
    }

    private enum CodingKeys: String, CodingKey {
        case shown, popover, hidden
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        shown = try container.decodeIfPresent([String].self, forKey: .init("shown")) ?? []
        popover = try container.decodeIfPresent([String].self, forKey: .init("popover")) ?? []
        hidden = try container.decodeIfPresent([String].self, forKey: .init("hidden")) ?? []
        var extras: [String: JSONValue] = [:]
        let known: Set<String> = ["shown", "popover", "hidden"]
        for key in container.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        unknownFields = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(shown, forKey: .init("shown"))
        try container.encode(popover, forKey: .init("popover"))
        try container.encode(hidden, forKey: .init("hidden"))
        for (k, v) in unknownFields {
            try container.encode(v, forKey: .init(k))
        }
    }

    public var allIds: [String] { shown + popover + hidden }
}

public struct MenuBarConfig: Codable, Equatable, Sendable {
    public var style: MenuBarStyle
    public var lowBatteryHighlight: Bool
    public var lanes: MenuBarLanes
    public var unknownFields: [String: JSONValue]

    public init(
        style: MenuBarStyle = .nativeMinimal,
        lowBatteryHighlight: Bool = true,
        lanes: MenuBarLanes = MenuBarLanes(),
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.style = style
        self.lowBatteryHighlight = lowBatteryHighlight
        self.lanes = lanes
        self.unknownFields = unknownFields
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        style = try container.decodeIfPresent(MenuBarStyle.self, forKey: .init("style")) ?? .nativeMinimal
        lowBatteryHighlight = try container.decodeIfPresent(Bool.self, forKey: .init("lowBatteryHighlight")) ?? true
        lanes = try container.decodeIfPresent(MenuBarLanes.self, forKey: .init("lanes")) ?? MenuBarLanes()
        var extras: [String: JSONValue] = [:]
        let known: Set<String> = ["style", "lowBatteryHighlight", "lanes"]
        for key in container.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        unknownFields = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(style, forKey: .init("style"))
        try container.encode(lowBatteryHighlight, forKey: .init("lowBatteryHighlight"))
        try container.encode(lanes, forKey: .init("lanes"))
        for (k, v) in unknownFields {
            try container.encode(v, forKey: .init(k))
        }
    }
}

public struct DeviceOverride: Codable, Equatable, Sendable {
    public var alias: String?
    public var icon: String?
    public var unknownFields: [String: JSONValue]

    public init(
        alias: String? = nil,
        icon: String? = nil,
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.alias = alias
        self.icon = icon
        self.unknownFields = unknownFields
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        alias = try container.decodeIfPresent(String.self, forKey: .init("alias"))
        icon = try container.decodeIfPresent(String.self, forKey: .init("icon"))
        var extras: [String: JSONValue] = [:]
        let known: Set<String> = ["alias", "icon"]
        for key in container.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        unknownFields = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encodeIfPresent(alias, forKey: .init("alias"))
        try container.encodeIfPresent(icon, forKey: .init("icon"))
        for (k, v) in unknownFields {
            try container.encode(v, forKey: .init(k))
        }
    }
}

public struct GeneralConfig: Codable, Equatable, Sendable {
    public var launchAtLogin: Bool
    public var wakeAutoRefresh: Bool
    public var pollIntervalSeconds: Int
    public var unknownFields: [String: JSONValue]

    public init(
        launchAtLogin: Bool = false,
        wakeAutoRefresh: Bool = true,
        pollIntervalSeconds: Int = 60,
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.launchAtLogin = launchAtLogin
        self.wakeAutoRefresh = wakeAutoRefresh
        self.pollIntervalSeconds = pollIntervalSeconds
        self.unknownFields = unknownFields
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        launchAtLogin = try container.decodeIfPresent(Bool.self, forKey: .init("launchAtLogin")) ?? false
        wakeAutoRefresh = try container.decodeIfPresent(Bool.self, forKey: .init("wakeAutoRefresh")) ?? true
        pollIntervalSeconds = try container.decodeIfPresent(Int.self, forKey: .init("pollIntervalSeconds")) ?? 60
        var extras: [String: JSONValue] = [:]
        let known: Set<String> = ["launchAtLogin", "wakeAutoRefresh", "pollIntervalSeconds"]
        for key in container.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        unknownFields = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(launchAtLogin, forKey: .init("launchAtLogin"))
        try container.encode(wakeAutoRefresh, forKey: .init("wakeAutoRefresh"))
        try container.encode(pollIntervalSeconds, forKey: .init("pollIntervalSeconds"))
        for (k, v) in unknownFields {
            try container.encode(v, forKey: .init(k))
        }
    }
}

public struct AlertsConfig: Codable, Equatable, Sendable {
    public var lowBatteryEnabled: Bool
    public var lowBatteryThreshold: Int
    public var notifyOncePerDischarge: Bool
    public var muteWhileCharging: Bool
    public var unknownFields: [String: JSONValue]

    public init(
        lowBatteryEnabled: Bool = true,
        lowBatteryThreshold: Int = 20,
        notifyOncePerDischarge: Bool = true,
        muteWhileCharging: Bool = true,
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.lowBatteryEnabled = lowBatteryEnabled
        self.lowBatteryThreshold = lowBatteryThreshold
        self.notifyOncePerDischarge = notifyOncePerDischarge
        self.muteWhileCharging = muteWhileCharging
        self.unknownFields = unknownFields
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        lowBatteryEnabled = try container.decodeIfPresent(Bool.self, forKey: .init("lowBatteryEnabled")) ?? true
        lowBatteryThreshold = try container.decodeIfPresent(Int.self, forKey: .init("lowBatteryThreshold")) ?? 20
        notifyOncePerDischarge = try container.decodeIfPresent(Bool.self, forKey: .init("notifyOncePerDischarge")) ?? true
        muteWhileCharging = try container.decodeIfPresent(Bool.self, forKey: .init("muteWhileCharging")) ?? true
        var extras: [String: JSONValue] = [:]
        let known: Set<String> = ["lowBatteryEnabled", "lowBatteryThreshold", "notifyOncePerDischarge", "muteWhileCharging"]
        for key in container.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        unknownFields = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(lowBatteryEnabled, forKey: .init("lowBatteryEnabled"))
        try container.encode(lowBatteryThreshold, forKey: .init("lowBatteryThreshold"))
        try container.encode(notifyOncePerDischarge, forKey: .init("notifyOncePerDischarge"))
        try container.encode(muteWhileCharging, forKey: .init("muteWhileCharging"))
        for (k, v) in unknownFields {
            try container.encode(v, forKey: .init(k))
        }
    }
}

public struct ProtocolsConfig: Codable, Equatable, Sendable {
    public var externalJsonEnabled: Bool
    public var disabledIds: [String]
    public var unknownFields: [String: JSONValue]

    public init(
        externalJsonEnabled: Bool = true,
        disabledIds: [String] = [],
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.externalJsonEnabled = externalJsonEnabled
        self.disabledIds = disabledIds
        self.unknownFields = unknownFields
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        externalJsonEnabled = try container.decodeIfPresent(Bool.self, forKey: .init("externalJsonEnabled")) ?? true
        disabledIds = try container.decodeIfPresent([String].self, forKey: .init("disabledIds")) ?? []
        var extras: [String: JSONValue] = [:]
        let known: Set<String> = ["externalJsonEnabled", "disabledIds"]
        for key in container.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        unknownFields = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(externalJsonEnabled, forKey: .init("externalJsonEnabled"))
        try container.encode(disabledIds, forKey: .init("disabledIds"))
        for (k, v) in unknownFields {
            try container.encode(v, forKey: .init(k))
        }
    }
}

public struct BattBarConfig: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var menuBar: MenuBarConfig
    public var devices: [String: DeviceOverride]
    public var general: GeneralConfig
    public var alerts: AlertsConfig
    public var protocols: ProtocolsConfig
    public var unknownFields: [String: JSONValue]

    public init(
        schemaVersion: Int = 1,
        menuBar: MenuBarConfig = MenuBarConfig(),
        devices: [String: DeviceOverride] = [:],
        general: GeneralConfig = GeneralConfig(),
        alerts: AlertsConfig = AlertsConfig(),
        protocols: ProtocolsConfig = ProtocolsConfig(),
        unknownFields: [String: JSONValue] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.menuBar = menuBar
        self.devices = devices
        self.general = general
        self.alerts = alerts
        self.protocols = protocols
        self.unknownFields = unknownFields
    }

    public static let `default` = BattBarConfig()

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicCodingKey.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .init("schemaVersion")) ?? 1
        menuBar = try container.decodeIfPresent(MenuBarConfig.self, forKey: .init("menuBar")) ?? MenuBarConfig()
        devices = try container.decodeIfPresent([String: DeviceOverride].self, forKey: .init("devices")) ?? [:]
        general = try container.decodeIfPresent(GeneralConfig.self, forKey: .init("general")) ?? GeneralConfig()
        alerts = try container.decodeIfPresent(AlertsConfig.self, forKey: .init("alerts")) ?? AlertsConfig()
        protocols = try container.decodeIfPresent(ProtocolsConfig.self, forKey: .init("protocols")) ?? ProtocolsConfig()
        var extras: [String: JSONValue] = [:]
        let known: Set<String> = ["schemaVersion", "menuBar", "devices", "general", "alerts", "protocols"]
        for key in container.allKeys where !known.contains(key.stringValue) {
            extras[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        unknownFields = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicCodingKey.self)
        try container.encode(schemaVersion, forKey: .init("schemaVersion"))
        try container.encode(menuBar, forKey: .init("menuBar"))
        try container.encode(devices, forKey: .init("devices"))
        try container.encode(general, forKey: .init("general"))
        try container.encode(alerts, forKey: .init("alerts"))
        try container.encode(protocols, forKey: .init("protocols"))
        for (k, v) in unknownFields {
            try container.encode(v, forKey: .init(k))
        }
    }

    public func validate() -> [String] {
        var errors: [String] = []
        if schemaVersion != 1 {
            errors.append("Unsupported schemaVersion: \(schemaVersion) (expected 1)")
        }
        if !(5...40).contains(alerts.lowBatteryThreshold) {
            errors.append("alerts.lowBatteryThreshold must be between 5 and 40 (got \(alerts.lowBatteryThreshold))")
        }
        if general.pollIntervalSeconds < 10 || general.pollIntervalSeconds > 3600 {
            errors.append("general.pollIntervalSeconds must be between 10 and 3600 (got \(general.pollIntervalSeconds))")
        }
        var seen = Set<String>()
        for id in menuBar.lanes.allIds {
            if seen.contains(id) {
                errors.append("Duplicate device ID in menuBar.lanes: \(id)")
            }
            seen.insert(id)
        }
        return errors
    }

    public func formattedJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self) + "\n"
    }

    public static func decodeJSON(from data: Data) throws -> BattBarConfig {
        let decoder = JSONDecoder()
        let config = try decoder.decode(BattBarConfig.self, from: data)
        let errors = config.validate()
        if !errors.isEmpty {
            throw ConfigError.validationFailed(errors)
        }
        return config
    }
}

public enum ConfigError: Error, LocalizedError, Sendable {
    case validationFailed([String])
    case ioFailed(String)

    public var errorDescription: String? {
        switch self {
        case .validationFailed(let errs): return errs.joined(separator: "; ")
        case .ioFailed(let msg): return msg
        }
    }
}

public struct DynamicCodingKey: CodingKey, Hashable, Sendable {
    public var stringValue: String
    public var intValue: Int?

    public init(_ string: String) {
        self.stringValue = string
        self.intValue = nil
    }

    public init?(stringValue: String) {
        self.stringValue = stringValue
        self.intValue = nil
    }

    public init?(intValue: Int) {
        self.stringValue = String(intValue)
        self.intValue = intValue
    }
}

public enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let bool = try? container.decode(Bool.self) {
            self = .bool(bool)
        } else if let num = try? container.decode(Double.self) {
            self = .number(num)
        } else if let str = try? container.decode(String.self) {
            self = .string(str)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n):
            if n.rounded() == n, n >= Double(Int.min), n <= Double(Int.max) {
                try container.encode(Int(n))
            } else {
                try container.encode(n)
            }
        case .bool(let b): try container.encode(b)
        case .object(let o): try container.encode(o)
        case .array(let a): try container.encode(a)
        case .null: try container.encodeNil()
        }
    }
}

public final class ConfigStore: @unchecked Sendable {
    public let configURL: URL
    public let directoryURL: URL

    private let lock = NSLock()
    private var _current: BattBarConfig
    private var _lastValidationError: String?
    private var _lastWrittenHash: String?
    private var directoryFD: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private let watchQueue = DispatchQueue(label: "com.battbar.config.watcher", qos: .utility)
    private var onChange: (@Sendable (BattBarConfig, String?) -> Void)?

    public static var defaultDirectoryURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/battbar", isDirectory: true)
    }

    public static var defaultConfigURL: URL {
        defaultDirectoryURL.appendingPathComponent("config.json", isDirectory: false)
    }

    public init(configURL: URL = ConfigStore.defaultConfigURL) {
        self.configURL = configURL
        self.directoryURL = configURL.deletingLastPathComponent()
        self._current = .default
        reloadFromDisk()
    }

    deinit {
        stopWatching()
    }

    public var current: BattBarConfig {
        lock.withLock { _current }
    }

    public var lastValidationError: String? {
        lock.withLock { _lastValidationError }
    }

    public func setChangeHandler(_ handler: (@Sendable (BattBarConfig, String?) -> Void)?) {
        lock.withLock { onChange = handler }
    }

    @discardableResult
    public func reloadFromDisk(suppressSelfWrite: Bool = false) -> Bool {
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            return true
        }
        do {
            let data = try Data(contentsOf: configURL)
            let hash = Self.sha256Hex(data)
            if suppressSelfWrite {
                let isSelf = lock.withLock { _lastWrittenHash == hash }
                if isSelf { return true }
            }
            let decoded = try BattBarConfig.decodeJSON(from: data)
            let cb = lock.withLock { () -> (@Sendable (BattBarConfig, String?) -> Void)? in
                _current = decoded
                _lastValidationError = nil
                return onChange
            }
            cb?(decoded, nil)
            return true
        } catch {
            let message = error.localizedDescription
            let (retained, cb) = lock.withLock { () -> (BattBarConfig, (@Sendable (BattBarConfig, String?) -> Void)?) in
                _lastValidationError = message
                return (_current, onChange)
            }
            cb?(retained, message)
            return false
        }
    }

    public func save(_ config: BattBarConfig) throws {
        let errors = config.validate()
        if !errors.isEmpty {
            let err = ConfigError.validationFailed(errors)
            lock.withLock { _lastValidationError = err.localizedDescription }
            throw err
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(config)
        data.append(0x0A)
        try writeAtomic(data)
        let hash = Self.sha256Hex(data)
        let cb = lock.withLock { () -> (@Sendable (BattBarConfig, String?) -> Void)? in
            _current = config
            _lastValidationError = nil
            _lastWrittenHash = hash
            return onChange
        }
        cb?(config, nil)
    }

    public func applyRawJSON(_ jsonString: String) throws -> BattBarConfig {
        guard let data = jsonString.data(using: .utf8) else {
            let err = ConfigError.validationFailed(["Invalid UTF-8"])
            lock.withLock { _lastValidationError = err.localizedDescription }
            throw err
        }
        let decoded: BattBarConfig
        do {
            decoded = try BattBarConfig.decodeJSON(from: data)
        } catch {
            lock.withLock { _lastValidationError = error.localizedDescription }
            throw error
        }
        try writeAtomic(data)
        let hash = Self.sha256Hex(data)
        let cb = lock.withLock { () -> (@Sendable (BattBarConfig, String?) -> Void)? in
            _current = decoded
            _lastValidationError = nil
            _lastWrittenHash = hash
            return onChange
        }
        cb?(decoded, nil)
        return decoded
    }

    public func startWatching() {
        lock.withLock {
            guard source == nil else { return }
            try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            let fd = open(directoryURL.path, O_EVTONLY)
            guard fd >= 0 else { return }
            directoryFD = fd
            let src = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .extend, .attrib],
                queue: watchQueue
            )
            src.setEventHandler { [weak self] in
                self?.reloadFromDisk(suppressSelfWrite: true)
            }
            src.setCancelHandler { [fd] in
                close(fd)
            }
            source = src
            src.resume()
        }
    }

    public func stopWatching() {
        let src = lock.withLock { () -> DispatchSourceFileSystemObject? in
            let s = source
            source = nil
            directoryFD = -1
            return s
        }
        src?.cancel()
    }

    private func writeAtomic(_ data: Data) throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        let tempName = ".config.json.tmp.\(ProcessInfo.processInfo.processIdentifier).\(UUID().uuidString)"
        let tempURL = directoryURL.appendingPathComponent(tempName)
        let fd = open(tempURL.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else {
            throw ConfigError.ioFailed("Failed to open temp config file: \(errno)")
        }
        let written: Bool = data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return true }
            var total = 0
            while total < raw.count {
                let n = write(fd, base.advanced(by: total), raw.count - total)
                if n <= 0 { return false }
                total += n
            }
            return true
        }
        let syncOk = written && fsync(fd) == 0
        close(fd)
        guard syncOk else {
            try? FileManager.default.removeItem(at: tempURL)
            throw ConfigError.ioFailed("Failed to write/fsync temp config file")
        }
        if rename(tempURL.path, configURL.path) != 0 {
            try? FileManager.default.removeItem(at: tempURL)
            throw ConfigError.ioFailed("Failed to atomically rename temp config file: \(errno)")
        }
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
