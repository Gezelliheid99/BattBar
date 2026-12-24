import BattBarCore
import Foundation

enum ProtocolPackTests {
    private static func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static func bundledAulaF75JsonPackPassesAllFixtures() throws {
        let url = repoRoot().appendingPathComponent("Protocols/aula-f75.json")
        let result = ProtocolPackTester.testFile(at: url)
        try expect(result.schemaErrors.isEmpty, "Schema errors: \(result.schemaErrors)")
        try expectEqual(result.fixtureResults.count, 4)
        try expect(result.isPassing, "Fixture failures: \(result.fixtureResults.filter { !$0.passed })")
    }

    static func bundledCompxJsonPackPassesAllFixtures() throws {
        let url = repoRoot().appendingPathComponent("Protocols/compx-24g.json")
        let result = ProtocolPackTester.testFile(at: url)
        try expect(result.schemaErrors.isEmpty, "Schema errors: \(result.schemaErrors)")
        try expectEqual(result.fixtureResults.count, 3)
        try expect(result.isPassing, "Fixture failures: \(result.fixtureResults.filter { !$0.passed })")
    }

    static func bundledRapoo07JsonPackPassesAllFixtures() throws {
        let url = repoRoot().appendingPathComponent("Protocols/rapoo-24ae-07.json")
        let result = ProtocolPackTester.testFile(at: url)
        try expect(result.schemaErrors.isEmpty, "Schema errors: \(result.schemaErrors)")
        try expectEqual(result.fixtureResults.count, 6)
        try expect(result.isPassing, "Fixture failures: \(result.fixtureResults.filter { !$0.passed })")
    }

    static func allBundledJsonPacksPassSchemaAndFixtures() throws {
        let protocolsDir = repoRoot().appendingPathComponent("Protocols")
        let files = try FileManager.default.contentsOfDirectory(at: protocolsDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "json" && !$0.lastPathComponent.hasSuffix(".draft.json") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        try expect(files.count >= 19, "Expected >= 19 protocol packs, got \(files.count)")
        for file in files {
            let result = ProtocolPackTester.testFile(at: file)
            try expect(result.schemaErrors.isEmpty, "\(file.lastPathComponent) schema errors: \(result.schemaErrors)")
            try expect(result.fixtureResults.count >= 2, "\(file.lastPathComponent) must include >= 2 fixtures")
            try expect(result.isPassing, "\(file.lastPathComponent) fixture failures: \(result.fixtureResults.filter { !$0.passed })")
        }
    }

    static func protocolPackInterfaceAndUsagePagesAndScaling() throws {
        let pack = ProtocolPack(
            id: "test.extended",
            displayName: "Extended Spec Test",
            category: .mouse,
            mode: .featureQuery,
            match: MatchSpec(
                vids: ["0x1532"],
                usagePages: ["0xFFA0", "0xFFFF"],
                interfaceNumber: 2
            ),
            transport: TransportSpec(reportID: "0x00", queryHex: "01", queryLength: 4, featureDelayMs: 60),
            decode: DecodeSpec(
                reportIDIncludedInBuffer: "never",
                expectedPayloadLengths: [4],
                percent: FieldByteSpec(offset: 1, validRange: [0, 255], multiply: 100, divide: 255)
            )
        )
        try expect(ProtocolPackTester.validateSchema(pack).isEmpty)

        let matching = HIDDeviceInfo(vendorID: 0x1532, productID: 0x00BF, usagePage: 0xFFFF, usage: 0x0001, interfaceNumber: 2)
        try expect(pack.matches(matching).isMatched)

        let wrongIface = HIDDeviceInfo(vendorID: 0x1532, productID: 0x00BF, usagePage: 0xFFFF, usage: 0x0001, interfaceNumber: 0)
        try expect(!pack.matches(wrongIface).isMatched)

        let wrongPage = HIDDeviceInfo(vendorID: 0x1532, productID: 0x00BF, usagePage: 0xFF02, usage: 0x0001, interfaceNumber: 2)
        try expect(!pack.matches(wrongPage).isMatched)

        let reading = pack.decodeReport(Data([0x02, 0xAB, 0x00, 0x00]), reportID: 0x00)
        try expectEqual(reading?.percent, 67)
    }

    static func builtInCompxMatchesMultipleVerifiedVIDs() throws {
        let compxDesc = Data([0x85, 0x08, 0x75, 0x08, 0x95, 0x10, 0x81, 0x02, 0x91, 0x02])
        for vid: UInt16 in [0x3554, 0x373B, 0x3710, 0x1B1C, 0x3770] {
            let info = HIDDeviceInfo(vendorID: vid, productID: 0x11D9, usagePage: 0xFF05, usage: 0x0001, reportDescriptor: compxDesc)
            try expect(CompxProtocol.matches(info).isMatched, "Expected Compx match for VID \(String(format: "0x%04X", vid))")
        }
        let nonCompx = HIDDeviceInfo(vendorID: 0x1234, productID: 0x11D9, usagePage: 0xFF02, usage: 0x0002, reportDescriptor: compxDesc)
        try expect(!CompxProtocol.matches(nonCompx).isMatched)
    }

    static func protocolPackLoaderSkipsDraftFiles() throws {
        let protocolsDir = repoRoot().appendingPathComponent("Protocols")
        let loaded = ProtocolPackLoader.loadAll(bundledDirectory: protocolsDir, includeExternal: false)
        try expect(loaded.errors.isEmpty, "Load errors: \(loaded.errors)")
        let ids = Set(loaded.packs.map(\.pack.id))
        try expect(ids.contains("json.aula.f75"))
        try expect(ids.contains("json.compx.24g"))
        try expect(ids.contains("json.rapoo.passive07"))
        try expect(!ids.contains("rapoo.vt.passive-draft"))
    }

    static func builtInRapooPassive07DecodeAndMatch() throws {
        // Poke query is 32B starting with 0xA5, 0xA3
        let poke = RapooPassive07Protocol.pokeQuery()
        try expectEqual(poke.count, 32)
        try expectEqual(poke[0], 0xA5)
        try expectEqual(poke[1], 0xA3)
        try expectEqual(RapooPassive07Protocol.pokeReportID, 0x06)

        // Real captured 19B frame (1B reportID 0x07 + 18B payload; payload[6] = 0x01) -> 48%, charging: false
        let raw19: [UInt8] = [0x07, 0x20, 0x03, 0x40, 0x06, 0x40, 0x06, 0x01, 0x30, 0x00, 0x02, 0x02, 0x00, 0x00, 0x00, 0x00, 0xd9, 0x01, 0x00]
        let r1 = RapooPassive07Protocol.decode(Data(raw19), reportID: 0x07)
        try expectEqual(r1, BatteryReading(percent: 48, charging: false, online: true))

        // 18B stripped payload -> 48%, charging: false
        let payload18 = Array(raw19.dropFirst())
        let r2 = RapooPassive07Protocol.decode(Data(payload18), reportID: 0x07)
        try expectEqual(r2, BatteryReading(percent: 48, charging: false, online: true))

        // Charging bit (payload[6] & 0x02) != 0 -> charging: true
        var chargingPayload = payload18
        chargingPayload[6] = 0x02
        let rChg = RapooPassive07Protocol.decode(Data(chargingPayload), reportID: 0x07)
        try expectEqual(rChg, BatteryReading(percent: 48, charging: true, online: true))

        // Cable link mode 0x10 accepted with charging bit 0x02
        var cablePayload = payload18
        cablePayload[0] = 0x10
        cablePayload[6] = 0x02
        let rCable = RapooPassive07Protocol.decode(Data(cablePayload), reportID: 0x07)
        try expectEqual(rCable, BatteryReading(percent: 48, charging: true, online: true))

        // Invalid percent 0, 1, and 101 rejected
        var zeroPayload = payload18; zeroPayload[7] = 0
        try expect(RapooPassive07Protocol.decode(Data(zeroPayload), reportID: 0x07) == nil)
        var onePayload = payload18; onePayload[7] = 1
        try expect(RapooPassive07Protocol.decode(Data(onePayload), reportID: 0x07) == nil)
        var overPayload = payload18; overPayload[7] = 101
        try expect(RapooPassive07Protocol.decode(Data(overPayload), reportID: 0x07) == nil)

        // Matches VID 0x24AE (anyPID) even when PrimaryUsagePage is 0x0001:0x0006
        let rapooDescriptor = Data([
            0x06, 0x00, 0xFF, // Usage Page (Vendor Defined 0xFF00)
            0x85, 0x07,       // Report ID (0x07)
            0x75, 0x08,       // Report Size (8)
            0x95, 0x12,       // Report Count (18)
            0x81, 0x02,       // Input (18B)
            0x91, 0x02        // Output (18B)
        ])
        let info = HIDDeviceInfo(
            vendorID: 0x24AE,
            productID: 0x9999,
            product: "Rapoo Mouse",
            usagePage: 0x0001,
            usage: 0x0006,
            interfaceNumber: 1,
            reportDescriptor: rapooDescriptor
        )
        let decision = RapooPassive07Protocol.matches(info)
        try expect(decision.isMatched, "Should match anyPID without requiring primaryUsagePage == 0xFF00")
        try expectEqual(decision.matchedProtocolId, RapooPassive07Protocol.id)
        try expect(HIDEnumerator.reportDescriptorDeclaresVendorUsagePage(rapooDescriptor))
    }

    static func protocolPackMatchesAnyPIDWithoutUsagePage() throws {
        let pack = ProtocolPack(
            id: "test.anypid",
            displayName: "AnyPID Test",
            category: .mouse,
            mode: .passiveInput,
            match: MatchSpec(
                vids: ["0x24AE"],
                anyPID: true,
                shapes: [
                    ReportShape(reportID: "0x07", type: "input", payloadLength: 18),
                    ReportShape(reportID: "0x07", type: "output", payloadLength: 18)
                ]
            ),
            transport: TransportSpec(reportID: "0x07"),
            decode: DecodeSpec(
                expectedPayloadLengths: [18],
                percent: FieldByteSpec(offset: 7, validRange: [1, 100])
            )
        )
        try expect(ProtocolPackTester.validateSchema(pack).isEmpty)
        let descriptor = Data([0x85, 0x07, 0x75, 0x08, 0x95, 0x12, 0x81, 0x02, 0x91, 0x02])
        let info = HIDDeviceInfo(vendorID: 0x24AE, productID: 0x1417, usagePage: 0x0001, usage: 0x0006, reportDescriptor: descriptor)
        try expect(pack.matches(info).isMatched)
        let wrongVid = HIDDeviceInfo(vendorID: 0x1234, productID: 0x1417, usagePage: 0x0001, usage: 0x0006, reportDescriptor: descriptor)
        try expect(!pack.matches(wrongVid).isMatched)
    }

    static func builtInAulaF75WirelessAndCableModes() throws {
        try expectEqual(AulaF75Protocol.displayName, "狼蛛键盘")

        var wireless: [UInt8] = [0x4a, 0x01, 0x00, 0x02, 85, 0x01] + Array(repeating: 0, count: 13)
        var sum = Int(0x13)
        for b in wireless[0..<18] { sum += Int(b) }
        wireless[18] = UInt8(truncatingIfNeeded: sum)
        let r1 = AulaF75Protocol.decode(Data(wireless), reportID: 0x13)
        try expectEqual(r1, BatteryReading(percent: 85, charging: false))

        // Live captured frame: 13 4a 01 00 02 64 01 ... c5 -> 100%, not charging
        let live: [UInt8] = [0x13, 0x4a, 0x01, 0x00, 0x02, 0x64, 0x01] + Array(repeating: 0, count: 12) + [0xc5]
        let rLive = AulaF75Protocol.decode(Data(live), reportID: 0x13)
        try expectEqual(rLive, BatteryReading(percent: 100, charging: false))

        var cable: [UInt8] = [0x4a, 0x01, 0x00, 0x02, 100, 0x10] + Array(repeating: 0, count: 13)
        var csum = Int(0x13)
        for b in cable[0..<18] { csum += Int(b) }
        cable[18] = UInt8(truncatingIfNeeded: csum)
        let r2 = AulaF75Protocol.decode(Data(cable), reportID: 0x13)
        try expectEqual(r2, BatteryReading(percent: nil, charging: true))

        // Push frame: 13 0A 01 00 04 05 <percent> <flags>
        let pushWireless: [UInt8] = [0x13, 0x0A, 0x01, 0x00, 0x04, 0x05, 72, 0x01] + Array(repeating: 0, count: 12)
        try expectEqual(AulaF75Protocol.decode(Data(pushWireless), reportID: 0x13), BatteryReading(percent: 72, charging: false, online: true))

        let pushCharging: [UInt8] = [0x13, 0x0A, 0x01, 0x00, 0x04, 0x05, 100, 0x10] + Array(repeating: 0, count: 12)
        try expectEqual(AulaF75Protocol.decode(Data(pushCharging), reportID: 0x13), BatteryReading(percent: nil, charging: true, online: true))

        let pushBothNibbles: [UInt8] = [0x13, 0x0A, 0x01, 0x00, 0x04, 0x05, 65, 0x11] + Array(repeating: 0, count: 12)
        try expectEqual(AulaF75Protocol.decode(Data(pushBothNibbles), reportID: 0x13), BatteryReading(percent: 65, charging: false, online: true))

        // Offline push frame: 13 0A 01 00 04 02 00
        let pushOffline: [UInt8] = [0x13, 0x0A, 0x01, 0x00, 0x04, 0x02, 0x00] + Array(repeating: 0, count: 13)
        try expectEqual(AulaF75Protocol.decode(Data(pushOffline), reportID: 0x13), BatteryReading(percent: nil, charging: nil, online: false))
    }

    static func pairedBluetoothAllowlistNormalizedName() throws {
        try expectEqual(PairedBluetoothAllowlist.normalizedName("  My   AirPods\tPro  "), "my airpods pro")
        try expectEqual(PairedBluetoothAllowlist.normalizedName("Junjie's AirPods"), "junjie's airpods")
        try expectEqual(PairedBluetoothAllowlist.normalizedName("   "), "")
    }

    static func builtInCompxDecodeAndQuery() throws {
        let query = CompxProtocol.query(command: 4)
        try expectEqual(query?.count, 16)
        try expectEqual(query?[0], 4)

        var reply: [UInt8] = [0x04, 0x00, 0x00, 0x00, 0x02, 73, 0x00] + Array(repeating: 0, count: 9)
        var sum = 8
        for b in reply[0..<15] { sum += Int(b) }
        reply[15] = UInt8(truncatingIfNeeded: 0x55 - sum)
        let reading = CompxProtocol.decode(Data(reply), reportID: 0x08, command: 4)
        try expectEqual(reading, BatteryReading(percent: 73, charging: false))
    }

    static func hidReportMatcherParsesDescriptorShapes() throws {
        let descriptor = Data([
            0x85, 0x13,
            0x75, 0x08,
            0x95, 0x13,
            0x81, 0x02,
            0x91, 0x02
        ])
        try expect(HIDReportMatcher.matches(descriptor, reportID: 0x13, mainTag: 8, payloadLength: 19))
        try expect(HIDReportMatcher.matches(descriptor, reportID: 0x13, mainTag: 9, payloadLength: 19))
        try expect(!HIDReportMatcher.matches(descriptor, reportID: 0x13, mainTag: 11, payloadLength: 19))
        try expect(!HIDReportMatcher.matches(descriptor, reportID: 0x08, mainTag: 8, payloadLength: 19))
    }

    static func airPodsOpenAndCloseAdvertisements() throws {
        var open = [UInt8](repeating: 0, count: 29)
        open[0] = 0x4C; open[1] = 0x00; open[2] = 0x07
        open[5] = 0x20; open[6] = 0x14
        open[7] = 0x25
        open[14] = 80
        open[15] = 0x80 | 60
        open[16] = 95
        let parsedOpen = AirPodsAdvertisementParser.parse(Data(open))
        try expectEqual(parsedOpen?.modelID, 0x1420)
        try expectEqual(parsedOpen?.earbuds.leftPercent, 80)
        try expectEqual(parsedOpen?.earbuds.leftCharging, false)
        try expectEqual(parsedOpen?.earbuds.rightPercent, 60)
        try expectEqual(parsedOpen?.earbuds.rightCharging, true)
        try expectEqual(parsedOpen?.earbuds.casePercent, 95)
        try expectEqual(parsedOpen?.earbuds.lowestBudPercent, 60)

        var close = [UInt8](repeating: 0, count: 25)
        close[0] = 0x4C; close[1] = 0x00; close[2] = 0x12
        close[12] = 90; close[13] = 55; close[14] = 70
        let parsedClose = AirPodsAdvertisementParser.parse(Data(close))
        try expectEqual(parsedClose?.earbuds.casePercent, 90)
        try expectEqual(parsedClose?.earbuds.leftPercent, 55)
        try expectEqual(parsedClose?.earbuds.rightPercent, 70)
        try expectEqual(parsedClose?.earbuds.lidOpen, false)
    }

    static func systemAccessoryGroupsAirPodsCaseAndCombined() throws {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let descriptions: [[String: Any]] = [
            [
                "Type": "Accessory Battery",
                "Name": "ฅ˙Ⱉ˙ฅ充电盒",
                "Current Capacity": 70,
                "Max Capacity": 100,
                "Is Charging": true,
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
                "Is Charging": false,
                "Power Source State": "Battery Power",
                "Vendor ID": 0x004C,
                "Product ID": 0x201B,
                "Part Identifier": "Combined"
            ]
        ]

        let devices = SystemAccessoryPowerSourceReader.parsePowerSourceDescriptions(descriptions, now: now)
        try expectEqual(devices.count, 1, "AirPods case and combined entries must merge into one device")
        let airpods = devices[0]
        try expectEqual(airpods.name, "ฅ˙Ⱉ˙ฅ")
        try expectEqual(airpods.category, .earbuds)
        try expectEqual(airpods.deviceId, AirPodsIdentity.deviceId(forName: "ฅ˙Ⱉ˙ฅ"))
        try expectEqual(airpods.reading.percent, 99)
        try expectEqual(airpods.reading.charging, true)
        try expectEqual(airpods.earbuds?.casePercent, 70)
        try expectEqual(airpods.earbuds?.caseCharging, true)
    }

    static func airPodsCaseOnlyChargingSetsReadingCharging() throws {
        let reading = AirPodsParsedReading(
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
        )
        let state = reading.makeDeviceState(displayName: "ฅ˙Ⱉ˙ฅ")
        try expectEqual(state.reading.charging, true)
        try expectEqual(state.earbuds?.caseCharging, true)
        try expectEqual(state.deviceId, AirPodsIdentity.deviceId(forName: "ฅ˙Ⱉ˙ฅ"))
        try expectEqual(state.reading.percent, 99)
    }
}
