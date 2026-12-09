#if os(macOS)
import AppKit
import Foundation
import Sparkle

private final class UpdaterLifecycleResources: @unchecked Sendable {
    private let lock = NSLock()
    private var canCheckObservation: NSKeyValueObservation?
    private var launchCheckTask: Task<Void, Never>?
    private var preferCanonicalFeedOnce = false

    func setObservation(_ observation: NSKeyValueObservation?) {
        lock.lock()
        let previous = canCheckObservation
        canCheckObservation = observation
        lock.unlock()
        previous?.invalidate()
    }

    func setLaunchCheckTask(_ task: Task<Void, Never>?) {
        lock.lock()
        let previous = launchCheckTask
        launchCheckTask = task
        lock.unlock()
        previous?.cancel()
    }

    func armCanonicalFeedFallback() {
        lock.lock()
        preferCanonicalFeedOnce = true
        lock.unlock()
    }

    func consumeCanonicalFeedFallback() -> Bool {
        lock.lock()
        let armed = preferCanonicalFeedOnce
        preferCanonicalFeedOnce = false
        lock.unlock()
        return armed
    }

    func cancelAll() {
        lock.lock()
        let observation = canCheckObservation
        let task = launchCheckTask
        canCheckObservation = nil
        launchCheckTask = nil
        lock.unlock()
        observation?.invalidate()
        task?.cancel()
    }
}

@MainActor
public final class OPLAppUpdater: NSObject, ObservableObject {
    @Published public private(set) var canCheckForUpdates = false
    @Published public private(set) var availableUpdateVersion: String?
    @Published public private(set) var isConfigured = false
    @Published public var automaticallyChecksForUpdates: Bool {
        didSet {
            guard !isSyncingAutomaticallyChecks else { return }
            updaterController?.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            onStateChange?()
        }
    }

    public var onStateChange: (@MainActor () -> Void)?

    public let automaticallyPresentScheduledUpdates: Bool
    nonisolated public let canonicalFeedURLString: String?
    nonisolated public let mirroredFeedURLString: String?
    private let bundle: Bundle
    private var updaterController: SPUStandardUpdaterController?
    nonisolated private let resources = UpdaterLifecycleResources()
    private var checkAction: (@MainActor () -> Void)?
    private var isSyncingAutomaticallyChecks = false

    public init(
        bundle: Bundle = .main,
        processArguments: [String] = ProcessInfo.processInfo.arguments,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        startImmediately: Bool = true,
        launchBackgroundCheckDelay: TimeInterval? = OPLUpdateConfiguration.defaultLaunchCheckDelaySeconds,
        automaticallyPresentScheduledUpdates: Bool = false
    ) {
        self.automaticallyPresentScheduledUpdates = automaticallyPresentScheduledUpdates
        self.bundle = bundle
        self.canonicalFeedURLString = OPLUpdateConfiguration.resolvedFeedURLString(
            bundle: bundle,
            environment: environment,
            preferCanonicalFallback: true
        )
        if let canonical = self.canonicalFeedURLString {
            self.mirroredFeedURLString = OPLUpdateConfiguration.mirrorFeedURLString(
                for: canonical,
                environment: environment
            )
        } else {
            self.mirroredFeedURLString = nil
        }
        self.automaticallyChecksForUpdates = true
        super.init()

        let configured = OPLUpdateConfiguration.canStartSparkle(
            bundle: bundle,
            processArguments: processArguments,
            environment: environment
        )
        self.isConfigured = configured
        guard configured else { return }

        let controller = SPUStandardUpdaterController(
            startingUpdater: startImmediately,
            updaterDelegate: self,
            userDriverDelegate: self
        )
        self.updaterController = controller
        self.isSyncingAutomaticallyChecks = true
        self.automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
        self.isSyncingAutomaticallyChecks = false
        self.canCheckForUpdates = controller.updater.canCheckForUpdates

        let observation = controller.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] _, change in
            guard let canCheck = change.newValue else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.canCheckForUpdates = canCheck
                self.onStateChange?()
            }
        }
        resources.setObservation(observation)

        if startImmediately {
            let activeBundleURL = bundle.bundleURL
            Task.detached(priority: .utility) {
                _ = OPLLegacyHygiene.sweepStaleApplicationStaging(bundleURL: activeBundleURL)
            }
        }

        if startImmediately, let launchBackgroundCheckDelay, launchBackgroundCheckDelay >= 0 {
            let task = Task { @MainActor [weak self] in
                let delayNs = UInt64((launchBackgroundCheckDelay * 1_000_000_000).rounded())
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, let self, let updater = self.updaterController?.updater else {
                    return
                }
                guard updater.canCheckForUpdates,
                      OPLUpdateConfiguration.shouldPerformLaunchBackgroundCheck(
                        automaticallyChecks: updater.automaticallyChecksForUpdates,
                        lastCheckDate: updater.lastUpdateCheckDate
                      )
                else {
                    return
                }
                updater.checkForUpdatesInBackground()
            }
            resources.setLaunchCheckTask(task)
        }
    }

    /// Test-only initializer supporting unit/preview verification without launching Sparkle UI loops.
    public init(
        isConfigured: Bool,
        canCheckForUpdates: Bool,
        availableUpdateVersion: String? = nil,
        automaticallyChecksForUpdates: Bool = true,
        automaticallyPresentScheduledUpdates: Bool = false,
        bundle: Bundle = .main,
        environment: [String: String] = [:],
        checkAction: (@MainActor () -> Void)? = nil
    ) {
        self.automaticallyPresentScheduledUpdates = automaticallyPresentScheduledUpdates
        self.bundle = bundle
        self.canonicalFeedURLString = OPLUpdateConfiguration.resolvedFeedURLString(
            bundle: bundle,
            environment: environment,
            preferCanonicalFallback: true
        )
        if let canonical = self.canonicalFeedURLString {
            self.mirroredFeedURLString = OPLUpdateConfiguration.mirrorFeedURLString(
                for: canonical,
                environment: environment
            )
        } else {
            self.mirroredFeedURLString = nil
        }
        self.isConfigured = isConfigured
        self.canCheckForUpdates = canCheckForUpdates
        self.availableUpdateVersion = availableUpdateVersion
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        self.checkAction = checkAction
        super.init()
    }

    deinit {
        resources.cancelAll()
    }

    nonisolated public func nextEffectiveFeedURLString() -> String? {
        if let mirrored = mirroredFeedURLString, !resources.consumeCanonicalFeedFallback() {
            return mirrored
        }
        return canonicalFeedURLString
    }

    nonisolated public func recordFeedLoadError(_ error: any Error) {
        guard mirroredFeedURLString != nil else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain
            || (nsError.domain == SUSparkleErrorDomain && (2000...2099).contains(nsError.code)) {
            resources.armCanonicalFeedFallback()
        }
    }

    public var hasAvailableUpdate: Bool {
        availableUpdateDisplayLabel != nil
    }

    public var availableUpdateDisplayLabel: String? {
        OPLUpdateConfiguration.formatVersionLabel(availableUpdateVersion)
    }

    public var currentVersionLabel: String {
        OPLUpdateConfiguration.currentVersionLabel(bundle: bundle, includeBuild: false)
    }

    public var currentVersionAndBuildLabel: String {
        OPLUpdateConfiguration.currentVersionLabel(bundle: bundle, includeBuild: true)
    }

    public func tooltip(base: String) -> String {
        guard let label = availableUpdateDisplayLabel else {
            return base
        }
        return "\(base) · 发现新版本 \(label)"
    }

    public func checkForUpdates() {
        if let checkAction {
            checkAction()
            return
        }
        guard let updaterController else { return }
        NSApplication.shared.activate(ignoringOtherApps: true)
        updaterController.checkForUpdates(nil)
    }

    public func handleAvailableScheduledUpdate(version: String) {
        availableUpdateVersion = version
        onStateChange?()
    }

    public func clearAvailableUpdate() {
        availableUpdateVersion = nil
        onStateChange?()
    }

    func handleScheduledUpdateNotice(version: String, userInitiated: Bool, handleShowingUpdate: Bool) {
        if handleShowingUpdate || userInitiated {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
        if !userInitiated {
            handleAvailableScheduledUpdate(version: version)
            if !handleShowingUpdate && automaticallyPresentScheduledUpdates {
                checkForUpdates()
            }
        }
    }

    nonisolated private func runOnMainActor(_ work: @escaping @Sendable @MainActor (OPLAppUpdater) -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                work(self)
            }
        } else {
            Task { @MainActor [weak self] in
                guard let self else { return }
                work(self)
            }
        }
    }
}

extension OPLAppUpdater: SPUUpdaterDelegate {
    nonisolated public func feedURLString(for updater: SPUUpdater) -> String? {
        nextEffectiveFeedURLString()
    }

    nonisolated public func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        recordFeedLoadError(error)
    }
}

extension OPLAppUpdater: SPUStandardUserDriverDelegate {
    nonisolated public var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    nonisolated public func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        false
    }

    nonisolated public func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        let version = update.displayVersionString
        let userInitiated = state.userInitiated
        runOnMainActor { updater in
            updater.handleScheduledUpdateNotice(
                version: version,
                userInitiated: userInitiated,
                handleShowingUpdate: handleShowingUpdate
            )
        }
    }

    nonisolated public func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        runOnMainActor { updater in
            updater.clearAvailableUpdate()
        }
    }

    nonisolated public func standardUserDriverWillFinishUpdateSession() {
        runOnMainActor { updater in
            updater.clearAvailableUpdate()
        }
    }
}
#endif
