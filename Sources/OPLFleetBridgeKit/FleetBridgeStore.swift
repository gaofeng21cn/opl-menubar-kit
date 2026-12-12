#if os(macOS)
import AppKit
import Darwin
import Foundation
import UserNotifications

// MARK: - Local File Bus & Fallback Gateway State Reader

public struct FleetBridgeBus: Sendable {
    public let baseDirectoryURL: URL
    public let gatewayFallbackStateURL: URL
    public let activeSlotTTLSeconds: TimeInterval

    public var slotsDirectoryURL: URL {
        baseDirectoryURL.appendingPathComponent("slots", isDirectory: true)
    }

    public var actionsDirectoryURL: URL {
        baseDirectoryURL.appendingPathComponent("actions", isDirectory: true)
    }

    public var preferencesFileURL: URL {
        baseDirectoryURL.appendingPathComponent("preferences.json", isDirectory: false)
    }

    public static func defaultBaseDirectoryURL(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let override = environment["OPL_FLEET_BRIDGE_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        let home = environment["HOME"] ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent(".local/state/opl-fleet/bridge", isDirectory: true)
    }

    public static func defaultGatewayFallbackURL(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        if let override = environment["OPL_GATEWAY_STATE_PATH"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        let home = environment["HOME"] ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Application Support/CodexModelManager/gateway-state.json")
    }

    public init(
        baseDirectoryURL: URL = FleetBridgeBus.defaultBaseDirectoryURL(),
        gatewayFallbackStateURL: URL = FleetBridgeBus.defaultGatewayFallbackURL(),
        activeSlotTTLSeconds: TimeInterval = 15.0
    ) {
        self.baseDirectoryURL = baseDirectoryURL
        self.gatewayFallbackStateURL = gatewayFallbackStateURL
        self.activeSlotTTLSeconds = activeSlotTTLSeconds
    }

    public static func isProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    public static func maskEmail(_ email: String?) -> String? {
        guard let raw = email?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let parts = raw.split(separator: "@", maxSplits: 1)
        guard parts.count == 2 else { return raw }
        let name = String(parts[0])
        let domain = String(parts[1])
        if name.count <= 2 {
            return "\(name.prefix(1))***@\(domain)"
        }
        return "\(name.prefix(2))***@\(domain)"
    }

    fileprivate func ensurePrivateDirectory(_ dir: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
    }

    fileprivate func writeDataAtomically(_ data: Data, to targetURL: URL, permissions: mode_t = 0o600) throws {
        let parent = targetURL.deletingLastPathComponent()
        try ensurePrivateDirectory(parent)
        let pid = ProcessInfo.processInfo.processIdentifier
        let tempURL = parent.appendingPathComponent(".\(targetURL.lastPathComponent).tmp.\(pid).\(UUID().uuidString)")
        let fd = Darwin.open(tempURL.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, permissions)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        var closed = false
        defer {
            if !closed { _ = Darwin.close(fd) }
            try? FileManager.default.removeItem(at: tempURL)
        }
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var offset = 0
            while offset < rawBuffer.count {
                let written = Darwin.write(fd, base.advanced(by: offset), rawBuffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                offset += written
            }
        }
        _ = Darwin.fchmod(fd, permissions)
        if Darwin.fcntl(fd, F_FULLFSYNC) == -1 {
            _ = Darwin.fsync(fd)
        }
        closed = true
        if Darwin.close(fd) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        if Darwin.rename(tempURL.path, targetURL.path) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let dirFD = Darwin.open(parent.path, O_RDONLY | O_CLOEXEC)
        if dirFD >= 0 {
            _ = Darwin.fsync(dirFD)
            _ = Darwin.close(dirFD)
        }
    }

    fileprivate func withPreferencesLock<T>(_ body: () throws -> T) throws -> T {
        try ensurePrivateDirectory(baseDirectoryURL)
        let lockURL = baseDirectoryURL.appendingPathComponent(".preferences.lock")
        let fd = Darwin.open(lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer {
            _ = flock(fd, LOCK_UN)
            _ = Darwin.close(fd)
        }
        while flock(fd, LOCK_EX) != 0 {
            if errno == EINTR { continue }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return try body()
    }

    public func publishSlot(_ envelope: FleetBridgeSlotEnvelope) throws {
        try ensurePrivateDirectory(baseDirectoryURL)
        try ensurePrivateDirectory(slotsDirectoryURL)
        let targetURL = slotsDirectoryURL.appendingPathComponent("\(envelope.slotId.rawValue).json")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(envelope)
        try writeDataAtomically(data, to: targetURL)
    }

    public func removeSlot(_ slotId: FleetBridgeSlotID) {
        let targetURL = slotsDirectoryURL.appendingPathComponent("\(slotId.rawValue).json")
        try? FileManager.default.removeItem(at: targetURL)
    }

    private func readPreferencesUnlocked() -> FleetBridgePreferences {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: preferencesFileURL),
              let prefs = try? decoder.decode(FleetBridgePreferences.self, from: data) else {
            return FleetBridgePreferences()
        }
        return prefs
    }

    private func writePreferencesUnlocked(_ prefs: FleetBridgePreferences) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        var updated = prefs
        updated.updatedAt = Date()
        let data = try encoder.encode(updated)
        try writeDataAtomically(data, to: preferencesFileURL)
    }

    public func readPreferences() -> FleetBridgePreferences {
        if let locked = try? withPreferencesLock({ readPreferencesUnlocked() }) {
            return locked
        }
        return readPreferencesUnlocked()
    }

    public func writePreferences(_ prefs: FleetBridgePreferences) throws {
        try withPreferencesLock {
            try writePreferencesUnlocked(prefs)
        }
    }

    @discardableResult
    public func updatePreferences(_ mutate: (inout FleetBridgePreferences) -> Void) throws -> FleetBridgePreferences {
        try withPreferencesLock {
            var current = readPreferencesUnlocked()
            mutate(&current)
            try writePreferencesUnlocked(current)
            return readPreferencesUnlocked()
        }
    }

    public func readActiveSlots(
        now: Date = Date(),
        pidChecker: (Int32) -> Bool = FleetBridgeBus.isProcessAlive
    ) -> [FleetBridgeSlotID: FleetBridgeSlotEnvelope] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var result: [FleetBridgeSlotID: FleetBridgeSlotEnvelope] = [:]

        for slotId in FleetBridgeSlotID.allCases {
            let url = slotsDirectoryURL.appendingPathComponent("\(slotId.rawValue).json")
            guard let data = try? Data(contentsOf: url),
                  let env = try? decoder.decode(FleetBridgeSlotEnvelope.self, from: data),
                  env.schema == FleetBridgeSchema.slotEnvelope else {
                continue
            }
            if slotId == .gateway {
                // Gateway is a passive configuration & balance cache slot (`canLead == false`);
                // keep it readable even after the configurator window closes.
                result[slotId] = env
                continue
            }
            let age = now.timeIntervalSince(env.updatedAt)
            if age <= activeSlotTTLSeconds && pidChecker(env.pid) {
                var resolved = env
                if slotId == .host,
                   baseDirectoryURL.standardizedFileURL.path == Self.defaultBaseDirectoryURL().standardizedFileURL.path,
                   let host = resolved.host {
                    resolved.host = Self.enrichHostPayloadFromLocalCache(host)
                }
                result[slotId] = resolved
            }
        }

        if result[.gateway] == nil, let fallbackGateway = readFallbackGatewayPayload() {
            result[.gateway] = FleetBridgeSlotEnvelope(
                slotId: .gateway,
                pid: 0,
                priority: FleetBridgeSlotID.gateway.defaultPriority,
                canLead: false,
                appName: "OPL Gateway Companion",
                bundlePath: nil,
                updatedAt: fallbackGateway.snapshotUpdatedAt ?? now,
                gateway: fallbackGateway
            )
        }

        return result
    }

    private struct LocalCachedHardwareBrief: Decodable {
        let cpu_cores: Int?
        let memory_gb: Int?
        let gpu_summary: String?
        let cpu_model: String?
    }

    private struct LocalCachedHardwareFile: Decodable {
        let nodes: [String: LocalCachedHardwareBrief]?
    }

    private struct LocalFleetNodeRegistryEntry: Decodable {
        let labels: [String]?
    }

    private struct LocalFleetNodesRegistryFile: Decodable {
        let nodes: [String: LocalFleetNodeRegistryEntry]?
    }

    private static func enrichHostPayloadFromLocalCache(_ host: FleetHostSlotPayload) -> FleetHostSlotPayload {
        guard host.nodes.contains(where: { $0.cpuCores == nil || $0.memoryGb == nil || $0.labels.isEmpty }) else {
            return host
        }
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let hwURL = URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent(".local/state/opl-flow/fleet/assets_hardware_cache.json")
        let regURL = URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("workspace/opl-instance-gaofeng/fleet/nodes.json")

        let hwMap: [String: LocalCachedHardwareBrief] = (try? Data(contentsOf: hwURL))
            .flatMap { try? JSONDecoder().decode(LocalCachedHardwareFile.self, from: $0).nodes } ?? [:]
        let regMap: [String: LocalFleetNodeRegistryEntry] = (try? Data(contentsOf: regURL))
            .flatMap { try? JSONDecoder().decode(LocalFleetNodesRegistryFile.self, from: $0).nodes } ?? [:]

        guard !hwMap.isEmpty || !regMap.isEmpty else { return host }
        var copy = host
        copy.nodes = host.nodes.map { node in
            var item = node
            if let hw = hwMap[node.nodeId] {
                if item.cpuCores == nil { item.cpuCores = hw.cpu_cores }
                if item.memoryGb == nil { item.memoryGb = hw.memory_gb }
                if item.gpuSummary == nil { item.gpuSummary = hw.gpu_summary }
                if item.cpuModel == nil { item.cpuModel = hw.cpu_model }
            }
            if item.labels.isEmpty, let labels = regMap[node.nodeId]?.labels, !labels.isEmpty {
                item.labels = labels
            }
            return item
        }
        return copy
    }

    /// Reads sanitized `gateway-state.json` directly from disk when `OPL Gateway Companion` is not running,
    /// ensuring API-key balance & group quota linkage works with zero background process overhead.
    public func readFallbackGatewayPayload() -> FleetGatewaySlotPayload? {
        guard FileManager.default.fileExists(atPath: gatewayFallbackStateURL.path),
              let data = try? Data(contentsOf: gatewayFallbackStateURL),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }

        let account = root["account"] as? [String: Any]
        let profile = account?["profile"] as? [String: Any]
        let usage = account?["usage"] as? [String: Any]
        let email = profile?["email"] as? String
        let balance = profile?["balanceAmount"] as? Double
        let currency = (profile?["balanceCurrency"] as? String) ?? (usage?["currency"] as? String) ?? "USD"
        let todayCost = usage?["todayCost"] as? Double
        let todayTokens = (usage?["todayTokens"] as? NSNumber)?.int64Value
        let updatedAtStr = account?["updatedAt"] as? String
        let updatedAt = updatedAtStr.flatMap { ISO8601DateFormatter().date(from: $0) }

        var groupQuotas: [GatewayGroupQuotaItem] = []
        if let managedKeys = root["managedGroupKeys"] as? [String: Any] {
            for (slug, rawMeta) in managedKeys.sorted(by: { $0.key < $1.key }) {
                guard let meta = rawMeta as? [String: Any] else { continue }
                let status = (meta["status"] as? String) ?? "active"
                let maskedKey = (meta["maskedKey"] as? String) ?? "sk-***"
                let name = (meta["name"] as? String) ?? slug
                let preserved = meta["preservedAttributes"] as? [String: Any]
                let unlimited = (preserved?["unlimited_quota"] as? Bool)
                    ?? (preserved?["unlimitedQuota"] as? Bool)
                    ?? (preserved?["remain_quota"] == nil && preserved?["quota"] == nil)
                let remainRaw = (preserved?["remain_quota"] as? NSNumber)?.doubleValue
                    ?? (preserved?["remainQuota"] as? NSNumber)?.doubleValue
                let usedRaw = (preserved?["used_quota"] as? NSNumber)?.doubleValue
                    ?? (preserved?["usedQuota"] as? NSNumber)?.doubleValue
                // NewAPI/OneAPI stores quota in 1/500000 USD units when > 10000, or direct USD when decimal.
                let normalizeQuota: (Double?) -> Double? = { val in
                    guard let val, val >= 0 else { return nil }
                    return val > 10_000 ? (val / 500_000.0) : val
                }
                groupQuotas.append(
                    GatewayGroupQuotaItem(
                        groupSlug: slug,
                        displayName: name,
                        status: status,
                        maskedKey: maskedKey,
                        remainingQuotaUSD: unlimited ? nil : normalizeQuota(remainRaw),
                        usedQuotaUSD: normalizeQuota(usedRaw),
                        unlimited: unlimited
                    )
                )
            }
        }

        let pendingDiffs = (root["pendingModelChanges"] as? [Any])?.count ?? 0
        var routingModes: [String: String] = [:]
        if let prefs = root["agentPreferences"] as? [String: Any] {
            for (target, rawPref) in prefs {
                guard let pref = rawPref as? [String: Any] else { continue }
                let enabled = (pref["enabled"] as? Bool) ?? true
                if enabled && pref["lastAppliedAt"] != nil {
                    routingModes[target] = "gateway_active"
                }
            }
        }

        let signedIn = account != nil || !groupQuotas.isEmpty
        guard signedIn || !routingModes.isEmpty else { return nil }

        return FleetGatewaySlotPayload(
            signedIn: signedIn,
            accountEmailMasked: Self.maskEmail(email),
            balanceAmount: balance,
            balanceCurrency: currency,
            todayCost: todayCost,
            todayTokens: todayTokens,
            groupQuotas: groupQuotas,
            agentRoutingModes: routingModes,
            pendingModelDiffCount: pendingDiffs,
            snapshotUpdatedAt: updatedAt
        )
    }

    // MARK: - Cross-Slot Action Queue

    public func enqueueAction(_ command: FleetBridgeActionCommand) throws {
        try ensurePrivateDirectory(baseDirectoryURL)
        try ensurePrivateDirectory(actionsDirectoryURL)
        let filename = "\(command.targetSlot.rawValue)-\(Int(command.createdAt.timeIntervalSince1970 * 1000))-\(command.id).json"
        let targetURL = actionsDirectoryURL.appendingPathComponent(filename)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(command)
        try writeDataAtomically(data, to: targetURL)
    }

    private func parseInflightEntryName(
        _ name: String,
        slotPrefix: String
    ) -> (originalName: String, claimPID: Int32, claimedAtMs: Int64)? {
        guard name.hasPrefix(".\(slotPrefix)"),
              let markerRange = name.range(of: ".json.inflight.") else {
            return nil
        }
        let originalName = String(name.dropFirst().prefix(upTo: markerRange.lowerBound)) + ".json"
        let suffix = String(name[markerRange.upperBound...])
        let parts = suffix.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let pid = Int32(parts[0]),
              let ts = Int64(parts[1]) else {
            return nil
        }
        return (originalName, pid, ts)
    }

    private func recoverStaleInflightActions(
        for slotId: FleetBridgeSlotID,
        now: Date = Date(),
        maxClaimAgeSeconds: TimeInterval = 30,
        pidChecker: (Int32) -> Bool = FleetBridgeBus.isProcessAlive
    ) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: actionsDirectoryURL, includingPropertiesForKeys: nil) else {
            return
        }
        let prefix = "\(slotId.rawValue)-"
        let nowMs = Int64(now.timeIntervalSince1970 * 1000)
        for url in entries {
            let name = url.lastPathComponent
            guard let parsed = parseInflightEntryName(name, slotPrefix: prefix) else { continue }
            let claimAgeSec = Double(max(0, nowMs - parsed.claimedAtMs)) / 1000.0
            if !pidChecker(parsed.claimPID) || claimAgeSec > maxClaimAgeSeconds {
                let restoredURL = actionsDirectoryURL.appendingPathComponent(parsed.originalName)
                _ = Darwin.rename(url.path, restoredURL.path)
            }
        }
    }

    public func hasPendingActions(
        for slotId: FleetBridgeSlotID,
        pidChecker: (Int32) -> Bool = FleetBridgeBus.isProcessAlive
    ) -> Bool {
        recoverStaleInflightActions(for: slotId, pidChecker: pidChecker)
        let names = try? FileManager.default.contentsOfDirectory(atPath: actionsDirectoryURL.path)
        return names?.contains { $0.hasPrefix("\(slotId.rawValue)-") && $0.hasSuffix(".json") } == true
    }

    /// Atomically claims pending action files into `.inflight.<pid>.<ms>` state, executes `handler` if supplied,
    /// and deletes the `.inflight` file ONLY after successful decode and handler completion.
    /// If `handler` throws, the `.inflight` entry is atomically restored to `.json` so no command is lost.
    @discardableResult
    public func consumeActions(
        for slotId: FleetBridgeSlotID,
        maxAgeSeconds: TimeInterval = 60,
        now: Date = Date(),
        pidChecker: (Int32) -> Bool = FleetBridgeBus.isProcessAlive,
        handler: ((FleetBridgeActionCommand) throws -> Void)? = nil
    ) rethrows -> [FleetBridgeActionCommand] {
        recoverStaleInflightActions(
            for: slotId,
            now: now,
            maxClaimAgeSeconds: min(maxAgeSeconds, 30),
            pidChecker: pidChecker
        )
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: actionsDirectoryURL, includingPropertiesForKeys: nil) else {
            return []
        }
        let prefix = "\(slotId.rawValue)-"
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let myPID = ProcessInfo.processInfo.processIdentifier
        let claimMs = Int64(now.timeIntervalSince1970 * 1000)
        var commands: [FleetBridgeActionCommand] = []

        for url in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            guard name.hasPrefix(prefix), name.hasSuffix(".json") else { continue }
            let inflightURL = actionsDirectoryURL.appendingPathComponent(".\(name).inflight.\(myPID).\(claimMs).\(UUID().uuidString.prefix(8))")
            // Atomic POSIX rename ensures exactly one consumer claims the queue file before reading.
            guard Darwin.rename(url.path, inflightURL.path) == 0 else {
                continue
            }
            guard let data = try? Data(contentsOf: inflightURL) else {
                // Transient read failure: restore queue entry rather than silently dropping it.
                _ = Darwin.rename(inflightURL.path, url.path)
                continue
            }
            guard let cmd = try? decoder.decode(FleetBridgeActionCommand.self, from: data) else {
                // Unparseable payload cannot be recovered; remove dead poison file.
                try? fm.removeItem(at: inflightURL)
                continue
            }
            guard now.timeIntervalSince(cmd.createdAt) <= maxAgeSeconds else {
                try? fm.removeItem(at: inflightURL)
                continue
            }
            var completed = false
            defer {
                if !completed {
                    _ = Darwin.rename(inflightURL.path, url.path)
                }
            }
            try handler?(cmd)
            completed = true
            try? fm.removeItem(at: inflightURL)
            commands.append(cmd)
        }
        return commands
    }

    public func drainActions(for slotId: FleetBridgeSlotID, maxAgeSeconds: TimeInterval = 60) -> [FleetBridgeActionCommand] {
        consumeActions(for: slotId, maxAgeSeconds: maxAgeSeconds)
    }
}

// MARK: - Deterministic Single-Icon Election & Strip Summary

/// Observes the directories because bus writers replace JSON files atomically.
@MainActor
public final class FleetBridgeDirectoryWatcher {
    private var sources: [DispatchSourceFileSystemObject] = []
    private var pending: DispatchWorkItem?
    private let onChange: @MainActor () -> Void

    public init(bus: FleetBridgeBus = FleetBridgeBus(), onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        for directory in [bus.baseDirectoryURL, bus.slotsDirectoryURL, bus.actionsDirectoryURL] {
            try? bus.ensurePrivateDirectory(directory)
            let descriptor = open(directory.path, O_EVTONLY | O_CLOEXEC)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor,
                eventMask: [.write, .rename, .delete],
                queue: .main
            )
            source.setCancelHandler { close(descriptor) }
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.scheduleChange() }
            }
            sources.append(source)
            source.resume()
        }
    }

    private func scheduleChange() {
        guard !sources.isEmpty else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pending = nil
                self?.onChange()
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(45), execute: work)
    }

    public func stop() {
        pending?.cancel()
        pending = nil
        sources.forEach { $0.cancel() }
        sources.removeAll()
    }

    deinit {
        pending?.cancel()
        sources.forEach { $0.cancel() }
    }
}

public struct FleetBridgeState: Equatable, Sendable {
    public let selfSlot: FleetBridgeSlotID
    public let cooperationEnabled: Bool
    public let enabledPlugins: Set<FleetBridgePluginID>
    public let stripMode: FleetBridgeStripMode
    public let leaderSlot: FleetBridgeSlotID
    public let shouldShowStatusItem: Bool
    public let isUnifiedBridgeMode: Bool
    public let availableTabs: [FleetBridgeTab]
    public let hostPayload: FleetHostSlotPayload?
    public let agentPayload: FleetAgentSlotPayload?
    public let linkPayload: FleetLinkSlotPayload?
    public let gatewayPayload: FleetGatewaySlotPayload?
    public let stripText: String
    public let statusSymbolName: String
    public let hasAttentionWarning: Bool
}

public enum FleetBridgeElection {
    public static let cooperationDefaultsKey = "OPLFleetBridgeSingleIconCooperation"
    public static let stripModeDefaultsKey = "OPLFleetBridgeStripMode"

    public static func compactThroughputText(_ tps: Double?) -> String {
        guard let tps else { return "-- t/s" }
        if tps >= 1_000 {
            return String(format: "%.1fk t/s", tps / 1_000.0)
        }
        if tps >= 10 {
            return String(format: "%.0f t/s", tps)
        }
        if tps > 0.05 {
            return String(format: "%.1f t/s", tps)
        }
        return "0 t/s"
    }

    public static func evaluate(
        selfSlot: FleetBridgeSlotID,
        preferences: FleetBridgePreferences,
        slots: [FleetBridgeSlotID: FleetBridgeSlotEnvelope]
    ) -> FleetBridgeState {
        evaluate(selfSlot: selfSlot, cooperationEnabled: preferences.cooperationEnabled,
                 stripMode: preferences.stripMode, slots: slots, enabledPlugins: preferences.enabledPlugins)
    }

    public static func evaluate(
        selfSlot: FleetBridgeSlotID,
        cooperationEnabled: Bool = true,
        stripMode: FleetBridgeStripMode = .throughput,
        slots: [FleetBridgeSlotID: FleetBridgeSlotEnvelope],
        enabledPlugins: Set<FleetBridgePluginID> = Set(FleetBridgePluginID.allCases)
    ) -> FleetBridgeState {
        let leadCandidates = slots.values
            .filter { $0.canLead }
            .sorted { a, b in
                if a.priority != b.priority { return a.priority > b.priority }
                return a.slotId.rawValue < b.slotId.rawValue
            }

        let isBridge = selfSlot == .bridge
        let leaderSlot = isBridge ? .bridge : (leadCandidates.first?.slotId ?? selfSlot)
        let shouldShowStatusItem: Bool
        if leaderSlot == .bridge {
            shouldShowStatusItem = isBridge
        } else if selfSlot == .gateway {
            shouldShowStatusItem = !cooperationEnabled
        } else if !cooperationEnabled {
            shouldShowStatusItem = true
        } else {
            shouldShowStatusItem = (leaderSlot == selfSlot)
        }

        let host = !isBridge || enabledPlugins.contains(.fleetHost) ? slots[.host]?.host : nil
        let agent = !isBridge || enabledPlugins.contains(.pulseFuel) ? slots[.agent]?.agent : nil
        let link = !isBridge || enabledPlugins.contains(.fleetLink) ? slots[.link]?.link : nil
        let gateway = !isBridge || enabledPlugins.contains(.gateway) ? slots[.gateway]?.gateway : nil

        var detectedTabs: [FleetBridgeTab] = []
        if isBridge {
            if enabledPlugins.contains(.pulseFuel) || enabledPlugins.contains(.gateway) { detectedTabs.append(.fuel) }
            if enabledPlugins.contains(.fleetLink) { detectedTabs.append(.link) }
            if enabledPlugins.contains(.fleetHost) { detectedTabs.append(.fleet) }
        } else {
            if agent != nil || gateway != nil { detectedTabs.append(.fuel) }
            if link != nil { detectedTabs.append(.link) }
            if host != nil { detectedTabs.append(.fleet) }
        }
        if detectedTabs.isEmpty {
            switch selfSlot {
            case .bridge: break
            case .agent, .gateway: detectedTabs = [.fuel]
            case .link: detectedTabs = [.link]
            case .host: detectedTabs = [.fleet]
            }
        }

        let isUnified = isBridge || (cooperationEnabled && (detectedTabs.count >= 2 || selfSlot == .host))
        let tabs: [FleetBridgeTab] = isUnified && !isBridge ? FleetBridgeTab.allCases : detectedTabs
        let strip = buildStripSummary(
            selfSlot: selfSlot,
            isUnified: isUnified,
            stripMode: stripMode,
            host: host,
            agent: agent,
            link: link,
            gateway: gateway
        )

        let hasWarning = (host?.daemonAlive == false)
            || ((host?.flowNeedsActionCount ?? 0) > 0)
            || ((host?.flowBlockedCount ?? 0) > 0)

        let symbol: String
        if let host, !host.daemonAlive {
            symbol = "bolt.trianglebadge.exclamationmark"
        } else if isUnified {
            symbol = "waveform.path.ecg"
        } else {
            switch selfSlot {
            case .host: symbol = "point.3.connected.trianglepath.dotted"
            case .bridge, .agent, .gateway: symbol = "waveform.path.ecg"
            case .link: symbol = "link"
            }
        }

        return FleetBridgeState(
            selfSlot: selfSlot,
            cooperationEnabled: cooperationEnabled,
            enabledPlugins: enabledPlugins,
            stripMode: stripMode,
            leaderSlot: leaderSlot,
            shouldShowStatusItem: shouldShowStatusItem,
            isUnifiedBridgeMode: isUnified,
            availableTabs: tabs,
            hostPayload: host,
            agentPayload: agent,
            linkPayload: link,
            gatewayPayload: gateway,
            stripText: strip,
            statusSymbolName: symbol,
            hasAttentionWarning: hasWarning
        )
    }

    public static func buildStripSummary(
        selfSlot: FleetBridgeSlotID,
        isUnified: Bool,
        stripMode: FleetBridgeStripMode = .throughput,
        host: FleetHostSlotPayload?,
        agent: FleetAgentSlotPayload?,
        link: FleetLinkSlotPayload?,
        gateway: FleetGatewaySlotPayload?
    ) -> String {
        if stripMode == .iconOnly {
            return ""
        }

        let tpsText = compactThroughputText(agent?.tokensPerSecond)
        let activeTasks = host?.totalActiveTasks ?? 0

        let fuelBadge: String? = {
            if let primaryProvider = agent?.providers.first {
                switch primaryProvider.billingMode {
                case .oplGatewayAPIKey:
                    return gateway?.formattedBalance
                case .officialSubscription:
                    if let win = primaryProvider.primaryWindow {
                        return "\(Int(round(win.remainingPercent)))%"
                    }
                case .customAPIKey, .unconfigured:
                    break
                }
            }
            return gateway?.formattedBalance
        }()

        if !isUnified {
            switch selfSlot {
            case .bridge, .agent:
                return tpsText
            case .host:
                if let host, !host.nodes.isEmpty {
                    return activeTasks > 0 ? "\(host.onlineNodeCount)/\(host.nodes.count) · ↻\(activeTasks)" : "\(host.onlineNodeCount)/\(host.nodes.count)"
                }
                return activeTasks > 0 ? "↻\(activeTasks)" : ""
            case .link:
                if let link, link.oplAppRunningCount > 0 {
                    return "↻\(link.oplAppRunningCount)"
                }
                return ""
            case .gateway:
                return gateway?.formattedBalance ?? ""
            }
        }

        switch stripMode {
        case .throughput:
            if activeTasks > 0 {
                return "\(tpsText) · ↻\(activeTasks)"
            }
            return tpsText
        case .throughputAndFleet:
            var parts = [tpsText]
            if let host, !host.nodes.isEmpty {
                parts.append("\(host.onlineNodeCount)/\(host.nodes.count)")
            }
            if activeTasks > 0 {
                parts.append("↻\(activeTasks)")
            }
            return parts.joined(separator: " · ")
        case .fuelAndThroughput:
            var parts: [String] = []
            if let fuelBadge { parts.append(fuelBadge) }
            parts.append(tpsText)
            return parts.joined(separator: " · ")
        case .fleetSummary:
            var parts: [String] = []
            if let host, !host.nodes.isEmpty {
                parts.append("\(host.onlineNodeCount)/\(host.nodes.count)")
            }
            if activeTasks > 0 {
                parts.append("↻\(activeTasks)")
            }
            return parts.joined(separator: " · ")
        case .iconOnly:
            return ""
        }
    }
}

// MARK: - Three-Tier Gentle Notification Router

public enum FleetNotificationCategory: String, Codable, CaseIterable, Sendable {
    case dispatchStarted = "opl.fleet.dispatch.started"
    case dispatchFinished = "opl.fleet.dispatch.finished"
    case powerAndFallback = "opl.fleet.power.fallback"
    case flowAttention = "opl.fleet.flow.attention"
}

@MainActor
public final class FleetBridgeNotificationRouter {
    public static let shared = FleetBridgeNotificationRouter()

    public var notificationsEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "OPLFleetNotificationsEnabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "OPLFleetNotificationsEnabled") }
    }

    private var deliveredKeys: Set<String> = []
    private var authorizationRequested = false

    public init() {}

    private var canUseSystemNotificationCenter: Bool {
        guard let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty else {
            return false
        }
        return Bundle.main.bundleURL.pathExtension == "app"
    }

    public func requestAuthorizationIfNeeded() {
        guard notificationsEnabled, canUseSystemNotificationCenter, !authorizationRequested else {
            return
        }
        authorizationRequested = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Posts a deduplicated L1/L2 macOS notification. Short synchronous `<10s` commands MUST NOT call this.
    public func post(
        dedupKey: String,
        category: FleetNotificationCategory,
        title: String,
        subtitle: String? = nil,
        body: String,
        playSound: Bool = false
    ) {
        guard notificationsEnabled else { return }
        if deliveredKeys.contains(dedupKey) { return }
        deliveredKeys.insert(dedupKey)
        if deliveredKeys.count > 500 {
            deliveredKeys.removeAll(keepingCapacity: true)
            deliveredKeys.insert(dedupKey)
        }

        guard canUseSystemNotificationCenter else { return }
        requestAuthorizationIfNeeded()

        let content = UNMutableNotificationContent()
        content.title = title
        if let subtitle, !subtitle.isEmpty {
            content.subtitle = subtitle
        }
        content.body = body
        content.categoryIdentifier = category.rawValue
        if playSound {
            content.sound = .default
        }

        let request = UNNotificationRequest(
            identifier: dedupKey,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }
}
#endif
