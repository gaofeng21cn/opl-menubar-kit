import CoreFoundation
import Foundation

public enum OPLLegacyHygiene {
    public static let defaultStagingMinimumAge: TimeInterval = 24 * 3600

    /// Known hidden updater/installer staging prefixes left behind by interrupted swaps in `/Applications`.
    public static let knownFamilyStagingPrefixes: [String] = [
        ".OPL Fleet Bridge.app.prev.",
        ".OPL Fleet Bridge.app.iconstage.",
        ".One Person Lab.app.prev.",
        ".One Person Lab.app.iconstage.",
        ".Photo Steward.app.prev.",
        ".Photo Steward.app.iconstage.",
        ".OPL NetFleet.app.prev.",
        ".OPL NetFleet.app.iconstage.",
        ".opl-bridge-install.",
        ".opl-fleet-bridge.",
    ]

    /// Sweeps stale hidden `.prev.*`, `.iconstage.*`, and family installer staging directories older than `minimumAge`
    /// in the same directory as `bundleURL` (typically `/Applications`). Never touches the running bundle or recent staging.
    @discardableResult
    public static func sweepStaleApplicationStaging(
        bundleURL: URL = Bundle.main.bundleURL,
        minimumAge: TimeInterval = defaultStagingMinimumAge,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> [URL] {
        let standardizedBundle = bundleURL.standardizedFileURL
        guard standardizedBundle.pathExtension == "app" else {
            return []
        }
        let parentDir = standardizedBundle.deletingLastPathComponent()
        let bundleName = standardizedBundle.lastPathComponent
        let dynamicPrefixes = [
            ".\(bundleName).prev.",
            ".\(bundleName).iconstage.",
        ]
        let allPrefixes = Array(Set(knownFamilyStagingPrefixes + dynamicPrefixes))

        guard let entries = try? fileManager.contentsOfDirectory(
            at: parentDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey],
            options: []
        ) else {
            return []
        }

        let cutoff = now.addingTimeInterval(-max(0, minimumAge))
        var removed: [URL] = []

        for entry in entries {
            let name = entry.lastPathComponent
            guard name.hasPrefix("."),
                  allPrefixes.contains(where: { name.hasPrefix($0) })
            else {
                continue
            }
            let standardizedEntry = entry.standardizedFileURL
            // Never delete the active bundle or an ancestor directory of the active bundle.
            if standardizedBundle.path == standardizedEntry.path
                || standardizedBundle.path.hasPrefix(standardizedEntry.path + "/")
            {
                continue
            }
            let values = try? entry.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
            let modified = values?.contentModificationDate
                ?? values?.creationDate
                ?? (try? fileManager.attributesOfItem(atPath: entry.path)[.modificationDate] as? Date)
            guard let timestamp = modified, timestamp <= cutoff else {
                continue
            }
            if (try? fileManager.removeItem(at: entry)) != nil {
                removed.append(entry)
            }
        }
        return removed
    }

    /// Removes the backing `~/Library/Preferences/<suiteName>.plist` file left on disk by `cfprefsd` after unit tests.
    @discardableResult
    public static func removePreferencesPlistIfPresent(
        suiteName: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> Bool {
        let trimmed = suiteName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            return false
        }
        let plistURL = homeDirectory
            .appendingPathComponent("Library/Preferences/\(trimmed).plist", isDirectory: false)
        guard fileManager.fileExists(atPath: plistURL.path) else {
            return false
        }
        return (try? fileManager.removeItem(at: plistURL)) != nil
    }
}

/// Zero-leakage isolated `UserDefaults` wrapper for XCTest suites.
/// Calls `removePersistentDomain`, synchronizes `CFPreferences`, and unlinks any materialized `.plist` in `~/Library/Preferences`.
public final class OPLIsolatedTestDefaults {
    public let suiteName: String
    public let defaults: UserDefaults
    private let homeDirectory: URL
    private let fileManager: FileManager
    private var cleanedUp = false

    public init(
        prefix: String = "opl-menubar-tests",
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) throws {
        let safePrefix = OPLPaths.sanitizeSlug(prefix)
        let suite = "\(safePrefix)-\(UUID().uuidString.lowercased())"
        guard let instance = UserDefaults(suiteName: suite) else {
            throw NSError(
                domain: "OPLIsolatedTestDefaults",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Unable to create isolated UserDefaults suite \(suite)"]
            )
        }
        instance.removePersistentDomain(forName: suite)
        self.suiteName = suite
        self.defaults = instance
        self.homeDirectory = homeDirectory
        self.fileManager = fileManager
    }

    public func cleanup() {
        guard !cleanedUp else { return }
        cleanedUp = true
        defaults.removePersistentDomain(forName: suiteName)
        _ = CFPreferencesAppSynchronize(suiteName as CFString)
        _ = OPLLegacyHygiene.removePreferencesPlistIfPresent(
            suiteName: suiteName,
            homeDirectory: homeDirectory,
            fileManager: fileManager
        )
    }

    deinit {
        cleanup()
    }
}
