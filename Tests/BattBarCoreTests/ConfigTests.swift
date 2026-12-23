import BattBarCore
import Foundation

enum ConfigTests {
    private static func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BattBarConfigTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func defaultConfigMatchesSchema() throws {
        let cfg = BattBarConfig.default
        try expectEqual(cfg.schemaVersion, 1)
        try expectEqual(cfg.menuBar.style, .nativeMinimal)
        try expect(cfg.menuBar.lowBatteryHighlight)
        try expect(!cfg.general.launchAtLogin)
        try expect(cfg.general.wakeAutoRefresh)
        try expectEqual(cfg.general.pollIntervalSeconds, 60)
        try expect(cfg.alerts.lowBatteryEnabled)
        try expectEqual(cfg.alerts.lowBatteryThreshold, 20)
        try expect(cfg.alerts.notifyOncePerDischarge)
        try expect(cfg.alerts.muteWhileCharging)
        try expect(cfg.protocols.externalJsonEnabled)
        try expect(cfg.protocols.disabledIds.isEmpty)
        try expect(cfg.validate().isEmpty)
    }

    static func unknownFieldsPreservedOnRoundTrip() throws {
        let json = """
        {
          "schemaVersion": 1,
          "futureTopLevel": "keep-me",
          "menuBar": {
            "style": "pill",
            "lowBatteryHighlight": false,
            "futureMenuBarKey": 42,
            "lanes": {
              "shown": ["usb:3554:fa09"],
              "popover": [],
              "hidden": [],
              "laneExtra": true
            }
          },
          "devices": {
            "usb:3554:fa09": {
              "alias": "狼蛛键盘",
              "icon": "keyboard",
              "aiNote": "verified"
            }
          },
          "general": { "launchAtLogin": false, "wakeAutoRefresh": true, "pollIntervalSeconds": 90, "genExtra": "ok" },
          "alerts": { "lowBatteryEnabled": true, "lowBatteryThreshold": 15, "notifyOncePerDischarge": true, "muteWhileCharging": true, "alertExtra": 7 },
          "protocols": { "externalJsonEnabled": true, "disabledIds": ["json.demo"], "protoExtra": ["a"] }
        }
        """
        let decoded = try BattBarConfig.decodeJSON(from: Data(json.utf8))
        try expectEqual(decoded.unknownFields["futureTopLevel"], .string("keep-me"))
        try expectEqual(decoded.menuBar.unknownFields["futureMenuBarKey"], .number(42))
        try expectEqual(decoded.menuBar.lanes.unknownFields["laneExtra"], .bool(true))
        try expectEqual(decoded.devices["usb:3554:fa09"]?.unknownFields["aiNote"], .string("verified"))

        let reencoded = try decoded.formattedJSON()
        let roundTripped = try BattBarConfig.decodeJSON(from: Data(reencoded.utf8))
        try expectEqual(roundTripped, decoded)
    }

    static func atomicSaveAndCorruptJSONRollback() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        let store = ConfigStore(configURL: url)

        var cfg = BattBarConfig.default
        cfg.menuBar.style = .stacked
        cfg.alerts.lowBatteryThreshold = 25
        try store.save(cfg)
        try expect(store.lastValidationError == nil)
        try expectEqual(store.current.menuBar.style, .stacked)

        try Data("{ invalid json".utf8).write(to: url)
        let ok = store.reloadFromDisk()
        try expect(!ok)
        try expect(store.lastValidationError != nil)
        try expectEqual(store.current.menuBar.style, .stacked)
        try expectEqual(store.current.alerts.lowBatteryThreshold, 25)
    }

    static func validationRejectsDuplicateLaneIDsAndBadThreshold() throws {
        var cfg = BattBarConfig.default
        cfg.menuBar.lanes.shown = ["usb:3554:fa09"]
        cfg.menuBar.lanes.popover = ["usb:3554:fa09"]
        cfg.alerts.lowBatteryThreshold = 2
        let errs = cfg.validate()
        try expectEqual(errs.count, 2)
    }

    static func selfWriteSuppression() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("config.json")
        let store = ConfigStore(configURL: url)

        final class Counter: @unchecked Sendable {
            var count = 0
        }
        let counter = Counter()
        store.setChangeHandler { _, _ in counter.count += 1 }

        var cfg = BattBarConfig.default
        cfg.menuBar.style = .bar
        try store.save(cfg)
        try expectEqual(counter.count, 1)

        let ok = store.reloadFromDisk(suppressSelfWrite: true)
        try expect(ok)
        try expectEqual(counter.count, 1)
    }
}
