#if os(macOS)
import Foundation

public enum OPLUpdateConfiguration {
    public static let feedURLKey = "SUFeedURL"
    public static let publicEDKey = "SUPublicEDKey"
    public static let automaticChecksKey = "SUEnableAutomaticChecks"
    public static let scheduledCheckIntervalKey = "SUScheduledCheckInterval"
    public static let scheduledCheckIntervalSeconds = 6 * 60 * 60
    public static let defaultLaunchCheckDelaySeconds: TimeInterval = 20
    public static let defaultLaunchCheckMinimumInterval: TimeInterval = 15 * 60
    public static let defaultMirrorOrigin = ["https:", "", "dl.medopl.com"].joined(separator: "/")

    private static let githubReleaseRoutePrefixes: [(repoPrefix: String, mirrorPrefix: String)] = [
        ("/gaofeng21cn/opl-netfleet/releases/", "/netfleet-releases/"),
        ("/gaofeng21cn/photo-steward/releases/", "/photo-steward-releases/"),
        ("/gaofeng21cn/opl-fleet-bridge/releases/", "/fleet-bridge-releases/"),
        ("/gaofeng21cn/opl-link/releases/", "/link-releases/"),
        ("/gaofeng21cn/one-person-lab-app/releases/", "/app-releases/"),
    ]

    public static func mirrorFeedURLString(
        for canonicalFeedURLString: String,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> String? {
        if environment["OPL_DISABLE_MIRROR"] == "1" {
            return nil
        }
        let rawOrigin = (environment["OPL_MIRROR_BASE_URL"]
            ?? environment["OPL_DL_MIRROR_BASE_URL"]
            ?? defaultMirrorOrigin)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var mirrorOrigin = rawOrigin
        while mirrorOrigin.hasSuffix("/") {
            mirrorOrigin.removeLast()
        }
        guard !mirrorOrigin.isEmpty,
              let originURL = URL(string: mirrorOrigin),
              originURL.scheme?.lowercased() == "https",
              let originHost = originURL.host,
              !originHost.isEmpty,
              originURL.user == nil,
              originURL.password == nil,
              originURL.query == nil,
              originURL.fragment == nil,
              !hasDotDotPathSegment(originURL)
        else {
            return nil
        }

        let trimmedFeed = canonicalFeedURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let feedURL = URL(string: trimmedFeed),
              feedURL.scheme?.lowercased() == "https",
              feedURL.host?.lowercased() == "github.com",
              feedURL.user == nil,
              feedURL.password == nil,
              feedURL.query == nil,
              feedURL.fragment == nil,
              !hasDotDotPathSegment(feedURL)
        else {
            return nil
        }

        let path = feedURL.path
        for mapping in githubReleaseRoutePrefixes where path.hasPrefix(mapping.repoPrefix) {
            let suffix = String(path.dropFirst(mapping.repoPrefix.count))
            guard !suffix.isEmpty,
                  !suffix.split(separator: "/").contains("..")
            else { return nil }
            return "\(mirrorOrigin)\(mapping.mirrorPrefix)\(suffix)"
        }
        return nil
    }

    private static func hasDotDotPathSegment(_ url: URL) -> Bool {
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let rawSegments = components.percentEncodedPath.split(separator: "/")
            for raw in rawSegments {
                let decoded = raw.removingPercentEncoding ?? String(raw)
                if decoded == ".." || decoded.contains("/") || decoded.contains("\\") {
                    return true
                }
            }
        }
        return url.path.split(separator: "/").contains("..")
    }

    public static func resolvedFeedURLString(
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        preferCanonicalFallback: Bool = false
    ) -> String? {
        guard let rawFeed = (bundle.object(forInfoDictionaryKey: feedURLKey) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !rawFeed.isEmpty
        else {
            return nil
        }
        if !preferCanonicalFallback,
           let mirrored = mirrorFeedURLString(for: rawFeed, environment: environment) {
            return mirrored
        }
        return rawFeed
    }

    public static func canStartSparkle(
        bundle: Bundle = .main,
        processArguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        guard environment["XCTestConfigurationFilePath"] == nil,
              !processArguments.contains("--preview-window")
        else {
            return false
        }

        guard bundle.bundleURL.pathExtension == "app" else {
            return false
        }

        guard let feedURLString = bundle.object(forInfoDictionaryKey: feedURLKey) as? String,
              let feedURL = URL(string: feedURLString),
              feedURL.scheme?.lowercased() == "https",
              let host = feedURL.host,
              !host.isEmpty,
              feedURL.user == nil,
              feedURL.password == nil
        else {
            return false
        }

        guard let publicKey = bundle.object(forInfoDictionaryKey: publicEDKey) as? String,
              let decodedKey = Data(base64Encoded: publicKey.trimmingCharacters(in: .whitespacesAndNewlines)),
              decodedKey.count == 32
        else {
            return false
        }

        return true
    }

    public static func formatVersionLabel(_ rawVersion: String?) -> String? {
        guard let trimmed = rawVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed.hasPrefix("v") ? trimmed : "v\(trimmed)"
    }

    public static func currentVersionLabel(bundle: Bundle = .main, includeBuild: Bool = false) -> String {
        let shortVersion = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let shortVersion, !shortVersion.isEmpty else {
            return "dev"
        }
        let versionText = shortVersion.hasPrefix("v") ? shortVersion : "v\(shortVersion)"
        guard includeBuild,
              let build = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !build.isEmpty
        else {
            return versionText
        }
        return "\(versionText) (\(build))"
    }

    public static func shouldPerformLaunchBackgroundCheck(
        automaticallyChecks: Bool,
        lastCheckDate: Date?,
        now: Date = Date(),
        minimumInterval: TimeInterval = defaultLaunchCheckMinimumInterval
    ) -> Bool {
        guard automaticallyChecks else {
            return false
        }
        guard let lastCheckDate else {
            return true
        }
        return now.timeIntervalSince(lastCheckDate) >= minimumInterval
    }
}
#endif
