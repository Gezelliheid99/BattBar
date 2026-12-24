import Foundation

enum TestFailure: Error, CustomStringConvertible {
    case failed(String)
    var description: String {
        switch self {
        case .failed(let msg): return msg
        }
    }
}

func expect(
    _ condition: @autoclosure () -> Bool,
    _ message: @autoclosure () -> String = "Expectation failed",
    file: String = #fileID,
    line: Int = #line
) throws {
    if !condition() {
        throw TestFailure.failed("\(file):\(line): \(message())")
    }
}

func expectEqual<T: Equatable>(
    _ lhs: T,
    _ rhs: T,
    _ message: @autoclosure () -> String = "",
    file: String = #fileID,
    line: Int = #line
) throws {
    if lhs != rhs {
        let extra = message()
        let suffix = extra.isEmpty ? "" : " (\(extra))"
        throw TestFailure.failed("\(file):\(line): expected \(rhs), got \(lhs)\(suffix)")
    }
}

@main
struct BattBarCoreTestsRunner {
    static func main() {
        let tests: [(String, () throws -> Void)] = [
            // ConfigTests
            ("ConfigTests.defaultConfigMatchesSchema", ConfigTests.defaultConfigMatchesSchema),
            ("ConfigTests.unknownFieldsPreservedOnRoundTrip", ConfigTests.unknownFieldsPreservedOnRoundTrip),
            ("ConfigTests.atomicSaveAndCorruptJSONRollback", ConfigTests.atomicSaveAndCorruptJSONRollback),
            ("ConfigTests.validationRejectsDuplicateLaneIDsAndBadThreshold", ConfigTests.validationRejectsDuplicateLaneIDsAndBadThreshold),
            ("ConfigTests.selfWriteSuppression", ConfigTests.selfWriteSuppression),
            // ProtocolPackTests
            ("ProtocolPackTests.bundledAulaF75JsonPackPassesAllFixtures", ProtocolPackTests.bundledAulaF75JsonPackPassesAllFixtures),
            ("ProtocolPackTests.bundledCompxJsonPackPassesAllFixtures", ProtocolPackTests.bundledCompxJsonPackPassesAllFixtures),
            ("ProtocolPackTests.bundledRapoo07JsonPackPassesAllFixtures", ProtocolPackTests.bundledRapoo07JsonPackPassesAllFixtures),
            ("ProtocolPackTests.allBundledJsonPacksPassSchemaAndFixtures", ProtocolPackTests.allBundledJsonPacksPassSchemaAndFixtures),
            ("ProtocolPackTests.protocolPackInterfaceAndUsagePagesAndScaling", ProtocolPackTests.protocolPackInterfaceAndUsagePagesAndScaling),
            ("ProtocolPackTests.builtInCompxMatchesMultipleVerifiedVIDs", ProtocolPackTests.builtInCompxMatchesMultipleVerifiedVIDs),
            ("ProtocolPackTests.protocolPackLoaderSkipsDraftFiles", ProtocolPackTests.protocolPackLoaderSkipsDraftFiles),
            ("ProtocolPackTests.builtInAulaF75WirelessAndCableModes", ProtocolPackTests.builtInAulaF75WirelessAndCableModes),
            ("ProtocolPackTests.builtInCompxDecodeAndQuery", ProtocolPackTests.builtInCompxDecodeAndQuery),
            ("ProtocolPackTests.builtInRapooPassive07DecodeAndMatch", ProtocolPackTests.builtInRapooPassive07DecodeAndMatch),
            ("ProtocolPackTests.protocolPackMatchesAnyPIDWithoutUsagePage", ProtocolPackTests.protocolPackMatchesAnyPIDWithoutUsagePage),
            ("ProtocolPackTests.hidReportMatcherParsesDescriptorShapes", ProtocolPackTests.hidReportMatcherParsesDescriptorShapes),
            ("ProtocolPackTests.airPodsOpenAndCloseAdvertisements", ProtocolPackTests.airPodsOpenAndCloseAdvertisements),
            ("ProtocolPackTests.systemAccessoryGroupsAirPodsCaseAndCombined", ProtocolPackTests.systemAccessoryGroupsAirPodsCaseAndCombined),
            ("ProtocolPackTests.airPodsCaseOnlyChargingSetsReadingCharging", ProtocolPackTests.airPodsCaseOnlyChargingSetsReadingCharging),
            ("ProtocolPackTests.pairedBluetoothAllowlistNormalizedName", ProtocolPackTests.pairedBluetoothAllowlistNormalizedName),
            // EngineAndIPCTests
            ("EngineAndIPCTests.engineDeduplicatesTimestampOnlyUpdates", EngineAndIPCTests.engineDeduplicatesTimestampOnlyUpdates),
            ("EngineAndIPCTests.lowBatteryAlertRules", EngineAndIPCTests.lowBatteryAlertRules),
            ("EngineAndIPCTests.probeIPCLockfileLifecycle", EngineAndIPCTests.probeIPCLockfileLifecycle),
            ("EngineAndIPCTests.stableDeviceIDParsing", EngineAndIPCTests.stableDeviceIDParsing),
            ("EngineAndIPCTests.engineMergesAirPodsSourcesAndMarksOfflineOnDisconnectAndExpiry", EngineAndIPCTests.engineMergesAirPodsSourcesAndMarksOfflineOnDisconnectAndExpiry)
        ]

        var passed = 0
        var failed = 0
        for (name, fn) in tests {
            do {
                try fn()
                passed += 1
                print("PASS  \(name)")
            } catch {
                failed += 1
                print("FAIL  \(name) -> \(error)")
            }
        }
        print("\nExecuted \(tests.count) tests: \(passed) passed, \(failed) failed.")
        if failed > 0 {
            exit(1)
        }
    }
}
