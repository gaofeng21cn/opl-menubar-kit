#if os(macOS)
import Foundation
import XCTest

@testable import OPLMacMenuBarKit

final class OPLPathsAndHygieneTests: XCTestCase {
    func testOPLPathsFourWayContractBackupExclusionAndLogRotation() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("opl-paths-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let env: [String: String] = [:]
        XCTAssertEqual(
            OPLPaths.configDir(slug: "Photo Steward", homeDirectory: home, environment: env).path,
            home.appendingPathComponent("Library/Application Support/OPL/config/photo-steward").path
        )
        XCTAssertEqual(
            OPLPaths.dataDir(slug: "Photo Steward", homeDirectory: home, environment: env).path,
            home.appendingPathComponent("Library/Application Support/OPL/data/photo-steward").path
        )
        XCTAssertEqual(
            OPLPaths.stateDir(slug: "Photo Steward", homeDirectory: home, environment: env).path,
            home.appendingPathComponent("Library/Application Support/OPL/state/photo-steward").path
        )
        XCTAssertEqual(
            OPLPaths.cacheDir(slug: "photo-steward", homeDirectory: home, environment: env).path,
            home.appendingPathComponent("Library/Caches/com.onepersonlab.photo-steward").path
        )
        XCTAssertEqual(
            OPLPaths.logsDir(slug: "photo-steward", homeDirectory: home, environment: env).path,
            home.appendingPathComponent("Library/Logs/OPL/photo-steward").path
        )

        let cacheURL = try OPLPaths.ensureDirectory(
            .cache,
            slug: "photo-steward",
            homeDirectory: home,
            environment: env
        )
        let values = try cacheURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)

        let logsURL = try OPLPaths.ensureDirectory(
            .logs,
            slug: "photo-steward",
            homeDirectory: home,
            environment: env
        )
        let now = Date()
        let expiredLog = logsURL.appendingPathComponent("old.log")
        let oversizedLog = logsURL.appendingPathComponent("oversized.log")
        let freshLog = logsURL.appendingPathComponent("fresh.log")
        try Data(repeating: 0x41, count: 64).write(to: expiredLog)
        try Data(repeating: 0x42, count: 512).write(to: oversizedLog)
        try Data(repeating: 0x43, count: 128).write(to: freshLog)
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-9 * 86_400)],
            ofItemAtPath: expiredLog.path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-3_600)],
            ofItemAtPath: oversizedLog.path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: now],
            ofItemAtPath: freshLog.path
        )

        let pruned = OPLPaths.pruneLogs(
            slug: "photo-steward",
            maxAgeDays: 7,
            maxTotalBytes: 256,
            homeDirectory: home,
            environment: env,
            now: now
        )
        XCTAssertEqual(pruned, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: expiredLog.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oversizedLog.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshLog.path))
    }

    func testOPLPathsLosslesslyAdoptsLegacyDirectoriesAndCompatibilitySymlink() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("opl-adopt-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let legacySteward = home.appendingPathComponent("Library/Application Support/iPhone App Steward/snapshots", isDirectory: true)
        try FileManager.default.createDirectory(at: legacySteward, withIntermediateDirectories: true)
        let snapshotFile = legacySteward.appendingPathComponent("snap-01.json")
        try Data(#"{"ok":true}"#.utf8).write(to: snapshotFile)

        let receipt = try XCTUnwrap(
            OPLPaths.adoptKnownLegacyDirectories(slug: "iphone-steward", homeDirectory: home, environment: [:])
        )
        let canonicalFile = OPLPaths.dataDir(slug: "iphone-steward", homeDirectory: home, environment: [:])
            .appendingPathComponent("snapshots/snap-01.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonicalFile.path))
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: home.appendingPathComponent("Library/Application Support/iPhone App Steward").path
        ))
        XCTAssertGreaterThan(receipt.migratedBytes, 0)
        XCTAssertFalse(receipt.compatibilitySymlinkCreated)

        let second = try XCTUnwrap(
            OPLPaths.adoptKnownLegacyDirectories(slug: "iphone-steward", homeDirectory: home, environment: [:])
        )
        XCTAssertEqual(second, receipt)

        let legacyVault = home.appendingPathComponent(".config/agent-session-vault", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyVault, withIntermediateDirectories: true)
        try Data("machine-123".utf8).write(to: legacyVault.appendingPathComponent("machine-id"))

        let vaultReceipt = try XCTUnwrap(
            OPLPaths.adoptKnownLegacyDirectories(slug: "opl-session-vault", homeDirectory: home, environment: [:])
        )
        XCTAssertTrue(vaultReceipt.compatibilitySymlinkCreated)
        let resolvedViaLegacy = try String(
            contentsOf: legacyVault.appendingPathComponent("machine-id"),
            encoding: .utf8
        )
        XCTAssertEqual(resolvedViaLegacy, "machine-123")

        let legacyBridge = home.appendingPathComponent("Library/Application Support/CodexModelManager", isDirectory: true)
        try FileManager.default.createDirectory(at: legacyBridge, withIntermediateDirectories: true)
        try Data(#"{"running":true}"#.utf8).write(to: legacyBridge.appendingPathComponent("gateway-state.json"))

        let bridgeReceipt = try XCTUnwrap(
            OPLPaths.adoptKnownLegacyDirectories(slug: "opl-fleet-bridge", homeDirectory: home, environment: [:])
        )
        XCTAssertTrue(bridgeReceipt.compatibilitySymlinkCreated)
        let canonicalBridgeState = OPLPaths.configDir(slug: "opl-fleet-bridge", homeDirectory: home, environment: [:])
            .appendingPathComponent("gateway-state.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonicalBridgeState.path))
        XCTAssertEqual(
            try String(contentsOf: legacyBridge.appendingPathComponent("gateway-state.json"), encoding: .utf8),
            #"{"running":true}"#
        )
    }

    func testLegacyHygieneSweepsStaleStagingAndUnlinksTestPreferencesPlist() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("opl-hygiene-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let appsDir = root.appendingPathComponent("Applications", isDirectory: true)
        let activeApp = appsDir.appendingPathComponent("OPL Fleet Bridge.app", isDirectory: true)
        let stalePrev = appsDir.appendingPathComponent(".OPL Fleet Bridge.app.prev.55193", isDirectory: true)
        let staleIcon = appsDir.appendingPathComponent(".One Person Lab.app.iconstage.14421", isDirectory: true)
        let freshPrev = appsDir.appendingPathComponent(".OPL Fleet Bridge.app.prev.99999", isDirectory: true)
        let unrelatedHidden = appsDir.appendingPathComponent(".localized", isDirectory: false)

        for dir in [activeApp, stalePrev, staleIcon, freshPrev] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        try Data().write(to: unrelatedHidden)

        let now = Date()
        let twoDaysAgo = now.addingTimeInterval(-48 * 3600)
        try FileManager.default.setAttributes([.modificationDate: twoDaysAgo], ofItemAtPath: stalePrev.path)
        try FileManager.default.setAttributes([.modificationDate: twoDaysAgo], ofItemAtPath: staleIcon.path)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: freshPrev.path)

        let removed = OPLLegacyHygiene.sweepStaleApplicationStaging(
            bundleURL: activeApp,
            minimumAge: 24 * 3600,
            now: now
        )
        XCTAssertEqual(removed.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stalePrev.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleIcon.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshPrev.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: activeApp.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelatedHidden.path))

        let isolated = try OPLIsolatedTestDefaults(prefix: "opl-hygiene-suite")
        isolated.defaults.set(true, forKey: "verified")
        XCTAssertTrue(isolated.defaults.bool(forKey: "verified"))
        let suiteName = isolated.suiteName
        isolated.cleanup()
        let realPrefsPlist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/\(suiteName).plist")
        XCTAssertFalse(FileManager.default.fileExists(atPath: realPrefsPlist.path))
    }

    func testOPLPathsLegacyAdoptionDeduplicatesIdenticalCollisionsAndWithholdsReceiptOnConflict() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("opl-conflict-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: home) }

        let legacyDir = home.appendingPathComponent("Library/Application Support/iPhone App Steward", isDirectory: true)
        let canonicalDir = OPLPaths.dataDir(slug: "iphone-steward", homeDirectory: home, environment: [:])
        try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: canonicalDir, withIntermediateDirectories: true)

        // Identical colliding file + divergent colliding file + unique legacy file
        try Data("same-payload".utf8).write(to: legacyDir.appendingPathComponent("shared.json"))
        try Data("same-payload".utf8).write(to: canonicalDir.appendingPathComponent("shared.json"))
        try Data("legacy-divergent".utf8).write(to: legacyDir.appendingPathComponent("policy.json"))
        try Data("canonical-divergent".utf8).write(to: canonicalDir.appendingPathComponent("policy.json"))
        try Data("unique-legacy".utf8).write(to: legacyDir.appendingPathComponent("extra.json"))

        let firstAttempt = try OPLPaths.adoptKnownLegacyDirectories(
            slug: "iphone-steward",
            homeDirectory: home,
            environment: [:]
        )
        // Must NOT seal terminal receipt while divergent legacy file remains!
        XCTAssertNil(firstAttempt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: canonicalDir.appendingPathComponent(OPLPaths.receiptFileName).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonicalDir.appendingPathComponent("migration-conflict.json").path))
        // Identical duplicate was cleaned, unique file moved, divergent files both preserved
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyDir.appendingPathComponent("shared.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonicalDir.appendingPathComponent("extra.json").path))
        XCTAssertEqual(try String(contentsOf: legacyDir.appendingPathComponent("policy.json"), encoding: .utf8), "legacy-divergent")
        XCTAssertEqual(try String(contentsOf: canonicalDir.appendingPathComponent("policy.json"), encoding: .utf8), "canonical-divergent")

        // Once conflict is resolved (aligned content), re-running drains legacy completely and seals terminal receipt.
        try Data("canonical-divergent".utf8).write(to: legacyDir.appendingPathComponent("policy.json"))
        let resolvedReceipt = try XCTUnwrap(
            OPLPaths.adoptKnownLegacyDirectories(slug: "iphone-steward", homeDirectory: home, environment: [:])
        )
        XCTAssertEqual(resolvedReceipt.slug, "iphone-steward")
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacyDir.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: canonicalDir.appendingPathComponent("migration-conflict.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: canonicalDir.appendingPathComponent(OPLPaths.receiptFileName).path))
    }
}
#endif
