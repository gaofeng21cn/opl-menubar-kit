import Foundation

public enum OPLDirectoryKind: String, Codable, Sendable, CaseIterable {
    case config
    case data
    case state
    case cache
    case logs
}

public struct OPLMigrationReceipt: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let slug: String
    public let kind: OPLDirectoryKind
    public let sourcePaths: [String]
    public let destinationPath: String
    public let migratedEntries: Int
    public let migratedBytes: Int64
    public let compatibilitySymlinkCreated: Bool
    public let adoptedAt: String

    public init(
        schemaVersion: Int = 1,
        slug: String,
        kind: OPLDirectoryKind,
        sourcePaths: [String],
        destinationPath: String,
        migratedEntries: Int,
        migratedBytes: Int64,
        compatibilitySymlinkCreated: Bool,
        adoptedAt: String
    ) {
        self.schemaVersion = schemaVersion
        self.slug = slug
        self.kind = kind
        self.sourcePaths = sourcePaths
        self.destinationPath = destinationPath
        self.migratedEntries = migratedEntries
        self.migratedBytes = migratedBytes
        self.compatibilitySymlinkCreated = compatibilitySymlinkCreated
        self.adoptedAt = adoptedAt
    }
}

public enum OPLPaths {
    public static let receiptFileName = "migration-receipt.json"
    public static let defaultCacheBundlePrefix = "com.onepersonlab."
    public static let defaultLogRetentionDays = 7
    public static let defaultMaxLogBytes: Int64 = 50 * 1024 * 1024

    /// Known legacy home-relative directories across OPL family tools prior to the 2026-12 unification.
    public static let familyLegacyAliases: [String: (kind: OPLDirectoryKind, relativePaths: [String], symlink: Bool)] = [
        "iphone-steward": (.data, ["Library/Application Support/iPhone App Steward"], false),
        "opl-fleet-bridge": (.config, ["Library/Application Support/CodexModelManager"], true),
        "opl-netfleet": (.data, ["Library/Application Support/OPL NetFleet"], true),
        "opl-photo-restore": (.data, ["Library/Application Support/agent-old-photo-workflow"], false),
        "opl-session-vault": (.config, [".config/agent-session-vault"], true),
        "u60-pro-companion": (.data, ["Library/Application Support/u60-pro-enhanced"], false),
    ]

    public static func sanitizeSlug(_ slug: String) -> String {
        let trimmed = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let scalars = trimmed.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(scalars)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return collapsed.isEmpty ? "opl-app" : collapsed
    }

    public static func familySupportRoot(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let override = nonEmptyPath(environment["OPL_HOME"]) {
            return override
        }
        #if os(macOS)
        return homeDirectory
            .appendingPathComponent("Library/Application Support/OPL", isDirectory: true)
        #else
        if let xdgData = nonEmptyPath(environment["XDG_DATA_HOME"]) {
            return xdgData.appendingPathComponent("opl", isDirectory: true)
        }
        return homeDirectory.appendingPathComponent(".local/share/opl", isDirectory: true)
        #endif
    }

    public static func directory(
        _ kind: OPLDirectoryKind,
        slug: String,
        bundleID: String? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        let normalized = sanitizeSlug(slug)
        switch kind {
        case .config:
            if let override = nonEmptyPath(environment["OPL_CONFIG_HOME"]) {
                return override.appendingPathComponent(normalized, isDirectory: true)
            }
            #if os(macOS)
            return familySupportRoot(homeDirectory: homeDirectory, environment: environment)
                .appendingPathComponent("config/\(normalized)", isDirectory: true)
            #else
            let base = nonEmptyPath(environment["XDG_CONFIG_HOME"])
                ?? homeDirectory.appendingPathComponent(".config", isDirectory: true)
            return base.appendingPathComponent("opl/\(normalized)", isDirectory: true)
            #endif
        case .data:
            if let override = nonEmptyPath(environment["OPL_DATA_HOME"]) {
                return override.appendingPathComponent(normalized, isDirectory: true)
            }
            #if os(macOS)
            return familySupportRoot(homeDirectory: homeDirectory, environment: environment)
                .appendingPathComponent("data/\(normalized)", isDirectory: true)
            #else
            let base = nonEmptyPath(environment["XDG_DATA_HOME"])
                ?? homeDirectory.appendingPathComponent(".local/share", isDirectory: true)
            return base.appendingPathComponent("opl/\(normalized)", isDirectory: true)
            #endif
        case .state:
            if let override = nonEmptyPath(environment["OPL_STATE_HOME"]) {
                return override.appendingPathComponent(normalized, isDirectory: true)
            }
            #if os(macOS)
            return familySupportRoot(homeDirectory: homeDirectory, environment: environment)
                .appendingPathComponent("state/\(normalized)", isDirectory: true)
            #else
            let base = nonEmptyPath(environment["XDG_STATE_HOME"])
                ?? homeDirectory.appendingPathComponent(".local/state", isDirectory: true)
            return base.appendingPathComponent("opl/\(normalized)", isDirectory: true)
            #endif
        case .cache:
            if let override = nonEmptyPath(environment["OPL_CACHE_HOME"]) {
                return override.appendingPathComponent(normalized, isDirectory: true)
            }
            #if os(macOS)
            let resolvedBundleID = (bundleID?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
                $0.isEmpty ? nil : $0
            } ?? "\(defaultCacheBundlePrefix)\(normalized)"
            return homeDirectory
                .appendingPathComponent("Library/Caches/\(resolvedBundleID)", isDirectory: true)
            #else
            let base = nonEmptyPath(environment["XDG_CACHE_HOME"])
                ?? homeDirectory.appendingPathComponent(".cache", isDirectory: true)
            return base.appendingPathComponent("opl/\(normalized)", isDirectory: true)
            #endif
        case .logs:
            if let override = nonEmptyPath(environment["OPL_LOG_HOME"]) {
                return override.appendingPathComponent(normalized, isDirectory: true)
            }
            #if os(macOS)
            return homeDirectory
                .appendingPathComponent("Library/Logs/OPL/\(normalized)", isDirectory: true)
            #else
            let base = nonEmptyPath(environment["XDG_STATE_HOME"])
                ?? homeDirectory.appendingPathComponent(".local/state", isDirectory: true)
            return base.appendingPathComponent("opl/\(normalized)/logs", isDirectory: true)
            #endif
        }
    }

    public static func configDir(
        slug: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        directory(.config, slug: slug, homeDirectory: homeDirectory, environment: environment)
    }

    public static func dataDir(
        slug: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        directory(.data, slug: slug, homeDirectory: homeDirectory, environment: environment)
    }

    public static func stateDir(
        slug: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        directory(.state, slug: slug, homeDirectory: homeDirectory, environment: environment)
    }

    public static func cacheDir(
        slug: String,
        bundleID: String? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        directory(.cache, slug: slug, bundleID: bundleID, homeDirectory: homeDirectory, environment: environment)
    }

    public static func logsDir(
        slug: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        directory(.logs, slug: slug, homeDirectory: homeDirectory, environment: environment)
    }

    /// Creates the requested directory if needed and applies backup-exclusion metadata to cache directories.
    @discardableResult
    public static func ensureDirectory(
        _ kind: OPLDirectoryKind,
        slug: String,
        bundleID: String? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> URL {
        var target = directory(
            kind,
            slug: slug,
            bundleID: bundleID,
            homeDirectory: homeDirectory,
            environment: environment
        )
        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        if kind == .cache {
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try? target.setResourceValues(resourceValues)
        }
        return target
    }

    /// Losslessly adopts legacy family directories into the canonical OPL 4-way layout and records `migration-receipt.json`.
    @discardableResult
    public static func adoptKnownLegacyDirectories(
        slug: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fileManager: FileManager = .default
    ) throws -> OPLMigrationReceipt? {
        let normalized = sanitizeSlug(slug)
        guard let spec = familyLegacyAliases[normalized] else {
            return nil
        }
        return try adoptLegacyDirectory(
            slug: normalized,
            kind: spec.kind,
            legacyRelativePaths: spec.relativePaths,
            createCompatibilitySymlink: spec.symlink,
            homeDirectory: homeDirectory,
            environment: environment,
            fileManager: fileManager
        )
    }

    @discardableResult
    public static func adoptLegacyDirectory(
        slug: String,
        kind: OPLDirectoryKind = .data,
        legacyRelativePaths: [String],
        createCompatibilitySymlink: Bool = false,
        bundleID: String? = nil,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) throws -> OPLMigrationReceipt? {
        let normalized = sanitizeSlug(slug)
        let destination = directory(
            kind,
            slug: normalized,
            bundleID: bundleID,
            homeDirectory: homeDirectory,
            environment: environment
        )
        let receiptURL = destination.appendingPathComponent(receiptFileName)
        if fileManager.fileExists(atPath: receiptURL.path),
           let data = try? Data(contentsOf: receiptURL),
           let existing = try? JSONDecoder().decode(OPLMigrationReceipt.self, from: data)
        {
            return existing
        }

        var migratedSources: [String] = []
        var totalEntries = 0
        var totalBytes: Int64 = 0
        var symlinkCreated = false

        for relative in legacyRelativePaths {
            let trimmed = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            guard !trimmed.isEmpty else { continue }
            let legacyURL = homeDirectory.appendingPathComponent(trimmed, isDirectory: true)
            guard legacyPathExistsWithoutFollowingLeafSymlink(legacyURL, fileManager: fileManager) else {
                continue
            }
            if isSymbolicLink(at: legacyURL, fileManager: fileManager) {
                continue
            }
            guard legacyURL.standardizedFileURL.path != destination.standardizedFileURL.path else {
                continue
            }

            let stats = measureDirectory(legacyURL, fileManager: fileManager)
            try fileManager.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )

            if !fileManager.fileExists(atPath: destination.path) {
                try fileManager.moveItem(at: legacyURL, to: destination)
            } else {
                try mergeDirectoryContents(from: legacyURL, into: destination, fileManager: fileManager)
                if ((try? fileManager.contentsOfDirectory(atPath: legacyURL.path)) ?? []).isEmpty {
                    try? fileManager.removeItem(at: legacyURL)
                }
            }

            if createCompatibilitySymlink, !legacyPathExistsWithoutFollowingLeafSymlink(legacyURL, fileManager: fileManager) {
                try? fileManager.createSymbolicLink(at: legacyURL, withDestinationURL: destination)
                symlinkCreated = symlinkCreated || isSymbolicLink(at: legacyURL, fileManager: fileManager)
            }

            migratedSources.append(legacyURL.path)
            totalEntries += stats.entries
            totalBytes += stats.bytes
        }

        guard !migratedSources.isEmpty else {
            return nil
        }

        if kind == .cache {
            var target = destination
            var resourceValues = URLResourceValues()
            resourceValues.isExcludedFromBackup = true
            try? target.setResourceValues(resourceValues)
        }

        let receipt = OPLMigrationReceipt(
            slug: normalized,
            kind: kind,
            sourcePaths: migratedSources,
            destinationPath: destination.path,
            migratedEntries: totalEntries,
            migratedBytes: totalBytes,
            compatibilitySymlinkCreated: symlinkCreated,
            adoptedAt: ISO8601DateFormatter().string(from: now)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let payload = try encoder.encode(receipt)
        try payload.write(to: receiptURL, options: .atomic)
        return receipt
    }

    /// Rotates and prunes old log files in `logsDir(slug:)` beyond `maxAgeDays` or `maxTotalBytes`.
    @discardableResult
    public static func pruneLogs(
        slug: String,
        maxAgeDays: Int = defaultLogRetentionDays,
        maxTotalBytes: Int64 = defaultMaxLogBytes,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> Int {
        let logRoot = logsDir(slug: slug, homeDirectory: homeDirectory, environment: environment)
        guard let enumerator = fileManager.enumerator(
            at: logRoot,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        struct LogEntry {
            let url: URL
            let modifiedAt: Date
            let size: Int64
        }

        let cutoff = now.addingTimeInterval(-Double(max(1, maxAgeDays)) * 86_400)
        var retained: [LogEntry] = []
        var removedCount = 0

        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(
                forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
            ), values.isRegularFile == true else {
                continue
            }
            let modified = values.contentModificationDate ?? .distantPast
            let size = Int64(values.fileSize ?? 0)
            if modified < cutoff {
                if (try? fileManager.removeItem(at: fileURL)) != nil {
                    removedCount += 1
                    continue
                }
            }
            retained.append(LogEntry(url: fileURL, modifiedAt: modified, size: size))
        }

        var runningBytes = retained.reduce(Int64(0)) { $0 + $1.size }
        if runningBytes > maxTotalBytes {
            let oldestFirst = retained.sorted { $0.modifiedAt < $1.modifiedAt }
            for item in oldestFirst where runningBytes > maxTotalBytes {
                if (try? fileManager.removeItem(at: item.url)) != nil {
                    runningBytes -= item.size
                    removedCount += 1
                }
            }
        }
        return removedCount
    }

    private static func nonEmptyPath(_ value: String?) -> URL? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        let expanded = (trimmed as NSString).expandingTildeInPath
        return URL(fileURLWithPath: expanded, isDirectory: true)
    }

    private static func isSymbolicLink(at url: URL, fileManager: FileManager) -> Bool {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path),
              let type = attrs[.type] as? FileAttributeType
        else {
            return false
        }
        return type == .typeSymbolicLink
    }

    private static func legacyPathExistsWithoutFollowingLeafSymlink(
        _ url: URL,
        fileManager: FileManager
    ) -> Bool {
        (try? fileManager.attributesOfItem(atPath: url.path)) != nil
    }

    private static func measureDirectory(
        _ url: URL,
        fileManager: FileManager
    ) -> (entries: Int, bytes: Int64) {
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
        ) else {
            return (0, 0)
        }
        var entries = 0
        var bytes: Int64 = 0
        for case let itemURL as URL in enumerator {
            entries += 1
            if let values = try? itemURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true
            {
                bytes += Int64(values.fileSize ?? 0)
            }
        }
        return (entries, bytes)
    }

    private static func mergeDirectoryContents(
        from source: URL,
        into destination: URL,
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let children = try fileManager.contentsOfDirectory(
            at: source,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        )
        for child in children {
            let target = destination.appendingPathComponent(child.lastPathComponent)
            if !legacyPathExistsWithoutFollowingLeafSymlink(target, fileManager: fileManager) {
                try fileManager.moveItem(at: child, to: target)
                continue
            }
            let srcIsDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && !isSymbolicLink(at: child, fileManager: fileManager)
            let dstIsDir = (try? target.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && !isSymbolicLink(at: target, fileManager: fileManager)
            if srcIsDir && dstIsDir {
                try mergeDirectoryContents(from: child, into: target, fileManager: fileManager)
                if ((try? fileManager.contentsOfDirectory(atPath: child.path)) ?? []).isEmpty {
                    try? fileManager.removeItem(at: child)
                }
            }
        }
    }
}
