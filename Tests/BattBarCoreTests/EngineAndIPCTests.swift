import BattBarCore
import Foundation

enum EngineAndIPCTests {
    private static func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BattBarEngineTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func engineDeduplicatesTimestampOnlyUpdates() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(configURL: dir.appendingPathComponent("config.json"))
        let ipc = ProbeIPC(lockDirectoryURL: dir.appendingPathComponent("locks"))
        let engine = BatteryEngine(configStore: store, probeIPC: ipc, bundledProtocolsDirectory: dir, userProtocolsDirectory: dir)

        let dev1 = BatteryDeviceState(
            deviceId: "usb:3554:fa09",
            name: "AULA F75",
            category: .keyboard,
            transport: .usb24g,
            vendorID: 0x3554,
            productID: 0xFA09,
            reading: BatteryReading(percent: 80, charging: false),
            updatedAt: Date(timeIntervalSince1970: 100)
        )
        var dev1Later = dev1
        dev1Later.updatedAt = Date(timeIntervalSince1970: 200)

        var dev1Changed = dev1
        dev1Changed.reading.percent = 79

        try expect(engine.upsertDevice(dev1))
        try expect(!engine.upsertDevice(dev1Later), "Timestamp-only update must be deduplicated")
        try expect(engine.upsertDevice(dev1Changed))
    }

    static func lowBatteryAlertRules() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(configURL: dir.appendingPathComponent("config.json"))
        var cfg = BattBarConfig.default
        cfg.alerts.lowBatteryEnabled = true
        cfg.alerts.lowBatteryThreshold = 20
        cfg.alerts.notifyOncePerDischarge = true
        cfg.alerts.muteWhileCharging = true
        try store.save(cfg)

        let engine = BatteryEngine(
            configStore: store,
            probeIPC: ProbeIPC(lockDirectoryURL: dir.appendingPathComponent("locks")),
            bundledProtocolsDirectory: dir,
            userProtocolsDirectory: dir
        )

        let lowDischarging = BatteryDeviceState(
            deviceId: "usb:24ae:1417",
            name: "Rapoo Mouse",
            category: .mouse,
            transport: .usb24g,
            reading: BatteryReading(percent: 15, charging: false)
        )
        let first = engine.evaluateAlert(for: lowDischarging)
        try expectEqual(first?.percent, 15)
        try expect(engine.evaluateAlert(for: lowDischarging) == nil, "notifyOncePerDischarge must suppress duplicate alert")

        let charging = BatteryDeviceState(
            deviceId: "usb:24ae:1417",
            name: "Rapoo Mouse",
            category: .mouse,
            transport: .usb24g,
            reading: BatteryReading(percent: 15, charging: true)
        )
        try expect(engine.evaluateAlert(for: charging) == nil)
        try expect(engine.evaluateAlert(for: lowDischarging) != nil)
    }

    static func probeIPCLockfileLifecycle() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ipc = ProbeIPC(lockDirectoryURL: dir)

        let url = try ipc.acquireLockfile(vendorID: 0x24AE, productID: 0x1417, command: "inspect", ttlSec: 30)
        try expect(FileManager.default.fileExists(atPath: url.path))
        let record = ipc.readLockfile(vendorID: 0x24AE, productID: 0x1417)
        try expectEqual(record?.command, "inspect")
        try expectEqual(record?.pid, ProcessInfo.processInfo.processIdentifier)

        ipc.releaseLockfile(vendorID: 0x24AE, productID: 0x1417)
        try expect(ipc.readLockfile(vendorID: 0x24AE, productID: 0x1417) == nil)
    }

    static func stableDeviceIDParsing() throws {
        let parsed1 = StableDeviceID.parseVidPid("24ae:1417")
        try expectEqual(parsed1?.vid, 0x24AE)
        try expectEqual(parsed1?.pid, 0x1417)

        let parsed2 = StableDeviceID.parseVidPid("usb:3554:fa09")
        try expectEqual(parsed2?.vid, 0x3554)
        try expectEqual(parsed2?.pid, 0xFA09)

        try expect(StableDeviceID.parseVidPid("invalid") == nil)
    }
}
