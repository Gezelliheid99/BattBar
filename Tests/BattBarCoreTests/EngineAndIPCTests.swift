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

    static func engineMergesAirPodsSourcesAndMarksOfflineOnDisconnectAndExpiry() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = ConfigStore(configURL: dir.appendingPathComponent("config.json"))
        let engine = BatteryEngine(
            configStore: store,
            probeIPC: ProbeIPC(lockDirectoryURL: dir.appendingPathComponent("locks")),
            bundledProtocolsDirectory: dir,
            userProtocolsDirectory: dir,
            bleFreshnessSeconds: 60
        )

        let t0 = Date(timeIntervalSince1970: 1_000)
        let airPodsId = AirPodsIdentity.deviceId(forName: "ฅ˙Ⱉ˙ฅ")
        let iopsDescriptions: [[String: Any]] = [
            [
                "Type": "Accessory Battery",
                "Name": "ฅ˙Ⱉ˙ฅ充电盒",
                "Current Capacity": 70,
                "Max Capacity": 100,
                "Is Charging": false,
                "Power Source State": "Battery Power",
                "Vendor ID": 0x004C,
                "Product ID": 0x201B,
                "Part Identifier": "Case"
            ],
            [
                "Type": "Accessory Battery",
                "Name": "ฅ˙Ⱉ˙ฅ",
                "Current Capacity": 99,
                "Max Capacity": 100,
                "Is Charging": true,
                "Power Source State": "Battery Power",
                "Vendor ID": 0x004C,
                "Product ID": 0x201B,
                "Part Identifier": "Combined"
            ],
            [
                "Type": "Accessory Battery",
                "Name": "Magic Keyboard",
                "Current Capacity": 88,
                "Max Capacity": 100,
                "Is Charging": false,
                "Power Source State": "Battery Power",
                "Vendor ID": 0x05AC,
                "Product ID": 0x029C
            ]
        ]
        let iopsDevices = SystemAccessoryPowerSourceReader.parsePowerSourceDescriptions(iopsDescriptions, now: t0)
        engine.ingestSystemAccessorySnapshot(iopsDevices, now: t0)

        let classicBT = BatteryDeviceState(
            deviceId: "bt:046d:b034",
            name: "MX Master 3S",
            category: .mouse,
            transport: .bluetooth,
            vendorID: 0x046D,
            productID: 0xB034,
            reading: BatteryReading(percent: 62, online: true),
            protocolId: "builtin.bt.ioregistry",
            protocolTier: .builtIn,
            updatedAt: t0
        )
        engine.ingestClassicBluetoothSnapshot([classicBT], now: t0)

        // Newer BLE advertisement reports case charging = true
        let bleReading = AirPodsParsedReading(
            modelID: 0x1B20,
            earbuds: EarbudBattery(
                leftPercent: 100,
                leftCharging: false,
                rightPercent: 99,
                rightCharging: false,
                casePercent: 70,
                caseCharging: true,
                lidOpen: false
            )
        ).makeDeviceState(displayName: "ฅ˙Ⱉ˙ฅ", updatedAt: t0.addingTimeInterval(10))
        engine.handleBLEAirPodsUpdate(bleReading)

        let merged = engine.currentDevices.first { $0.deviceId == airPodsId }
        try expectEqual(engine.currentDevices.filter { $0.category == .earbuds }.count, 1)
        try expectEqual(merged?.reading.online, true)
        try expectEqual(merged?.reading.charging, true)
        try expectEqual(merged?.earbuds?.casePercent, 70)
        try expectEqual(merged?.earbuds?.caseCharging, true)
        try expectEqual(merged?.protocolId, "builtin.apple.airpods-merged")

        // Deduped identical BLE update at t0 + 50 must still refresh lastSeen
        var bleRepeat = bleReading
        bleRepeat.updatedAt = t0.addingTimeInterval(50)
        engine.handleBLEAirPodsUpdate(bleRepeat)

        // Disconnect IOPS + Classic BT snapshots at t0 + 55
        engine.ingestSystemAccessorySnapshot([], now: t0.addingTimeInterval(55))
        engine.ingestClassicBluetoothSnapshot([], now: t0.addingTimeInterval(55))

        let magicAfterDisconnect = engine.currentDevices.first { $0.name == "Magic Keyboard" }
        try expectEqual(magicAfterDisconnect?.reading.online, false)
        let classicAfterDisconnect = engine.currentDevices.first { $0.deviceId == "bt:046d:b034" }
        try expectEqual(classicAfterDisconnect?.reading.online, false)

        // At t0 + 90 (40s after deduped BLE repeat), AirPods stay online
        engine.expireStaleBLEReadings(now: t0.addingTimeInterval(90))
        let stillFresh = engine.currentDevices.first { $0.deviceId == airPodsId }
        try expectEqual(stillFresh?.reading.online, true)

        // At t0 + 120 (70s after deduped BLE repeat > 60s window), AirPods mark offline & clear charging
        engine.expireStaleBLEReadings(now: t0.addingTimeInterval(120))
        let expired = engine.currentDevices.first { $0.deviceId == airPodsId }
        try expectEqual(expired?.reading.online, false)
        try expectEqual(expired?.reading.charging, nil)
        try expectEqual(expired?.earbuds?.caseCharging, nil)
    }
}
