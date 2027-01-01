#if os(macOS)
import AppKit
import SwiftUI
import Testing

@testable import OPLMacMenuBarKit

@Suite("OPLMacMenuBarKit")
@MainActor
struct OPLMacMenuBarKitTests {
    @Test func updateConfigurationValidatesAppBundleAndInfoPlist() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("opl-menubar-kit-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let proto = ["https:", ""].joined(separator: "/")
        let key = Data(repeating: 0x3A, count: 32).base64EncodedString()
        let feed = "\(proto)/github.com/gaofeng21cn/opl-link/releases/latest/download/appcast.xml"

        let valid = try makeBundle(at: tempRoot.appendingPathComponent("Valid.app"), feedURL: feed, publicKey: key)
        #expect(OPLUpdateConfiguration.canStartSparkle(bundle: valid, processArguments: ["App"], environment: [:]))
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: valid, processArguments: ["App", "--preview-window"], environment: [:]))
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: valid, processArguments: ["App"], environment: ["XCTestConfigurationFilePath": "/tmp/x"]))

        let bare = try makeBundle(at: tempRoot.appendingPathComponent("BareDir"), feedURL: feed, publicKey: key)
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: bare, processArguments: ["App"], environment: [:]))

        let http = try makeBundle(at: tempRoot.appendingPathComponent("Http.app"), feedURL: "http://example.com/appcast.xml", publicKey: key)
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: http, processArguments: ["App"], environment: [:]))

        let noKey = try makeBundle(at: tempRoot.appendingPathComponent("NoKey.app"), feedURL: feed, publicKey: nil)
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: noKey, processArguments: ["App"], environment: [:]))

        let badKey = try makeBundle(at: tempRoot.appendingPathComponent("BadKey.app"), feedURL: feed, publicKey: "not-a-valid-ed25519-key")
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: badKey, processArguments: ["App"], environment: [:]))

        let shortKey = try makeBundle(at: tempRoot.appendingPathComponent("ShortKey.app"), feedURL: feed, publicKey: Data(repeating: 1, count: 16).base64EncodedString())
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: shortKey, processArguments: ["App"], environment: [:]))

        let userInfoFeed = try makeBundle(at: tempRoot.appendingPathComponent("UserInfo.app"), feedURL: "\(proto)/user:pass@example.com/appcast.xml", publicKey: key)
        #expect(!OPLUpdateConfiguration.canStartSparkle(bundle: userInfoFeed, processArguments: ["App"], environment: [:]))

        #expect(OPLUpdateConfiguration.currentVersionLabel(bundle: valid, includeBuild: false) == "v1.2.3")
        #expect(OPLUpdateConfiguration.currentVersionLabel(bundle: valid, includeBuild: true) == "v1.2.3 (9)")
    }

    @Test func launchBackgroundCheckPolicy() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(!OPLUpdateConfiguration.shouldPerformLaunchBackgroundCheck(automaticallyChecks: false, lastCheckDate: nil, now: now))
        #expect(OPLUpdateConfiguration.shouldPerformLaunchBackgroundCheck(automaticallyChecks: true, lastCheckDate: nil, now: now))
        #expect(!OPLUpdateConfiguration.shouldPerformLaunchBackgroundCheck(
            automaticallyChecks: true,
            lastCheckDate: now.addingTimeInterval(-300),
            now: now
        ))
        #expect(OPLUpdateConfiguration.shouldPerformLaunchBackgroundCheck(
            automaticallyChecks: true,
            lastCheckDate: now.addingTimeInterval(-1000),
            now: now
        ))
    }

    @Test func updaterStateTooltipAndCallbacks() {
        var invoked = 0
        var stateChanges = 0
        let updater = OPLAppUpdater(
            isConfigured: true,
            canCheckForUpdates: true,
            availableUpdateVersion: "0.2.2"
        ) {
            invoked += 1
        }
        updater.onStateChange = { stateChanges += 1 }

        #expect(updater.hasAvailableUpdate)
        #expect(updater.availableUpdateDisplayLabel == "v0.2.2")
        #expect(updater.tooltip(base: "OPL Link") == "OPL Link · 发现新版本 v0.2.2")
        #expect(updater.supportsGentleScheduledUpdateReminders)

        updater.checkForUpdates()
        #expect(invoked == 1)

        updater.clearAvailableUpdate()
        #expect(!updater.hasAvailableUpdate)
        #expect(updater.tooltip(base: "OPL Link") == "OPL Link")
        #expect(stateChanges >= 1)

        updater.handleAvailableScheduledUpdate(version: "v0.3.0")
        #expect(updater.availableUpdateDisplayLabel == "v0.3.0")
        updater.automaticallyChecksForUpdates = false
        #expect(stateChanges >= 3)

        updater.handleScheduledUpdateNotice(version: "0.9.70", userInitiated: false, handleShowingUpdate: false)
        #expect(updater.availableUpdateDisplayLabel == "v0.9.70")
        #expect(invoked == 1)

        var presentedCount = 0
        let autoPresentUpdater = OPLAppUpdater(
            isConfigured: true,
            canCheckForUpdates: true,
            automaticallyPresentScheduledUpdates: true
        ) {
            presentedCount += 1
        }
        #expect(autoPresentUpdater.automaticallyPresentScheduledUpdates)
        autoPresentUpdater.handleScheduledUpdateNotice(version: "0.9.70", userInitiated: false, handleShowingUpdate: false)
        #expect(autoPresentUpdater.availableUpdateDisplayLabel == "v0.9.70")
        #expect(presentedCount == 1)

        autoPresentUpdater.handleScheduledUpdateNotice(version: "0.9.71", userInitiated: true, handleShowingUpdate: false)
        #expect(autoPresentUpdater.availableUpdateDisplayLabel == "v0.9.70")
        #expect(presentedCount == 1)

        autoPresentUpdater.handleScheduledUpdateNotice(version: "0.9.72", userInitiated: false, handleShowingUpdate: true)
        #expect(autoPresentUpdater.availableUpdateDisplayLabel == "v0.9.72")
        #expect(presentedCount == 1)
    }

    @Test func menuBarBadgeAndChromeViewsRenderNonCollapsedLayout() {
        let dot = OPLMenuBarUpdateBadge.dotImage()
        #expect(!dot.isTemplate)
        #expect(dot.size.width > 0)

        let symbol = NSImage(systemSymbolName: "network", accessibilityDescription: nil) ?? NSImage(size: NSSize(width: 16, height: 16))
        symbol.isTemplate = true
        let unchanged = OPLMenuBarUpdateBadge.badgedImage(base: symbol, hasUpdate: false)
        #expect(unchanged === symbol)

        let badged = OPLMenuBarUpdateBadge.badgedImage(base: symbol, hasUpdate: true)
        #expect(badged !== symbol)
        #expect(!badged.isTemplate)
        #expect(badged.size.width > symbol.size.width)

        let updater = OPLAppUpdater(isConfigured: true, canCheckForUpdates: true, availableUpdateVersion: "0.2.2")
        let view = VStack(spacing: 0) {
            OPLMenuBarHeader(title: "Test App", subtitle: "运行中", statusColor: .green)
            Divider()
            OPLMenuBarCollapsibleSection(
                title: "数据源",
                systemImage: "square.stack.3d.up",
                summary: "2 个可用",
                isExpanded: .constant(false)
            ) {
                Text("Row")
            }
            Divider()
            OPLMenuBarFooter(updater: updater, appName: "Test App", onQuit: {}) {
                Toggle("登录时启动", isOn: .constant(true))
                    .toggleStyle(.switch)
                    .controlSize(.small)
            } moreMenu: {
                Button("日志") {}
            }
        }
        .oplMenuBarSurface()

        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        #expect(size.width > 300)
        #expect(size.height > 140)

        let menu = NSMenu()
        let target = NSObject()
        OPLStatusMenuUpdateHelper.addUpdateItems(
            to: menu,
            updater: updater,
            target: target,
            action: #selector(NSObject.description)
        )
        #expect(menu.items.count == 2)
        #expect(menu.items[0].title.contains("v0.2.2"))

        let windowChromeSample = VStack(spacing: 0) {
            OPLWindowNoticeBanner(message: "上游模型白名单已更新", dotColor: .accentColor, onDismiss: {}) {
                Button("立即同步") {}.controlSize(.small)
            }
            OPLStatusIndicator(title: "运行正常", color: .green)
        }
        let windowHost = NSHostingView(rootView: windowChromeSample)
        #expect(windowHost.fittingSize.width > 120)
        #expect(windowHost.fittingSize.height > 36)
        #expect(OPLWindowStyle.statusDotSize == OPLMenuBarStyle.statusDotSize)
    }

    @Test func mirrorFeedURLRoutingAndAutomaticFallback() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("opl-menubar-mirror-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let proto = ["https:", ""].joined(separator: "/")
        let key = Data(repeating: 0x3A, count: 32).base64EncodedString()
        let netfleetFeed = "\(proto)/github.com/gaofeng21cn/opl-netfleet/releases/latest/download/appcast.xml"
        let netfleetStableFeed = "\(proto)/github.com/gaofeng21cn/opl-netfleet/releases/download/macos-stable/appcast.xml"
        let fleetBridgeFeed = "\(proto)/github.com/gaofeng21cn/opl-fleet-bridge/releases/latest/download/appcast.xml"
        let photoFeed = "\(proto)/github.com/gaofeng21cn/photo-steward/releases/latest/download/appcast.xml"

        #expect(
            OPLUpdateConfiguration.mirrorFeedURLString(for: netfleetFeed, environment: [:]) ==
            "\(proto)/dl.medopl.com/netfleet-releases/latest/download/appcast.xml"
        )
        #expect(
            OPLUpdateConfiguration.mirrorFeedURLString(for: netfleetStableFeed, environment: [:]) ==
            "\(proto)/dl.medopl.com/netfleet-releases/download/macos-stable/appcast.xml"
        )
        #expect(
            OPLUpdateConfiguration.mirrorFeedURLString(for: fleetBridgeFeed, environment: [:]) ==
            "\(proto)/dl.medopl.com/fleet-bridge-releases/latest/download/appcast.xml"
        )
        #expect(
            OPLUpdateConfiguration.mirrorFeedURLString(for: photoFeed, environment: [:]) ==
            "\(proto)/dl.medopl.com/photo-steward-releases/latest/download/appcast.xml"
        )
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: netfleetFeed, environment: ["OPL_DISABLE_MIRROR": "1"]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: netfleetFeed, environment: ["OPL_MIRROR_BASE_URL": "\(proto)/user@dl.medopl.com"]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: netfleetFeed, environment: ["OPL_MIRROR_BASE_URL": "\(proto)/dl.medopl.com?x=1"]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: netfleetFeed, environment: ["OPL_MIRROR_BASE_URL": "\(proto)/dl.medopl.com#frag"]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: netfleetFeed, environment: ["OPL_MIRROR_BASE_URL": "\(proto)/dl.medopl.com/a/../b"]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: "\(proto)/github.com/gaofeng21cn/opl-netfleet/releases/latest/download/../appcast.xml", environment: [:]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: "\(proto)/github.com/gaofeng21cn/opl-netfleet/releases/latest/download/%2e%2e/appcast.xml", environment: [:]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: "\(proto)/github.com/gaofeng21cn/opl-netfleet/releases/latest/download/appcast.xml?token=1", environment: [:]) == nil)
        #expect(OPLUpdateConfiguration.mirrorFeedURLString(for: "\(proto)/u@github.com/gaofeng21cn/opl-netfleet/releases/latest/download/appcast.xml", environment: [:]) == nil)

        let bundle = try makeBundle(at: tempRoot.appendingPathComponent("NetFleet.app"), feedURL: netfleetFeed, publicKey: key)
        let updater = OPLAppUpdater(isConfigured: true, canCheckForUpdates: true, bundle: bundle)
        #expect(updater.nextEffectiveFeedURLString() == "\(proto)/dl.medopl.com/netfleet-releases/latest/download/appcast.xml")

        updater.recordFeedLoadError(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut))
        #expect(updater.nextEffectiveFeedURLString() == netfleetFeed)
        #expect(updater.nextEffectiveFeedURLString() == "\(proto)/dl.medopl.com/netfleet-releases/latest/download/appcast.xml")
    }

    private func makeBundle(at url: URL, feedURL: String?, publicKey: String?) throws -> Bundle {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var info: [String: Any] = [
            "CFBundleIdentifier": "com.onepersonlab.menubar.tests",
            "CFBundleName": "TestApp",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.2.3",
            "CFBundleVersion": "9",
        ]
        if let feedURL { info[OPLUpdateConfiguration.feedURLKey] = feedURL }
        if let publicKey { info[OPLUpdateConfiguration.publicEDKey] = publicKey }
        let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return try #require(Bundle(url: url))
    }
}
#endif
