import Foundation
import XCTest
@testable import OPLFleetBridgeKit

final class OPLFleetBridgeKitTests: XCTestCase {
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OPLFleetBridgeKitTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testBridgePluginPreferencesAndTabProjection() throws {
        let defaults = try JSONDecoder().decode(FleetBridgePreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(defaults.enabledPlugins, Set(FleetBridgePluginID.allCases))
        let bus = FleetBridgeBus(baseDirectoryURL: tempDir)
        for (plugins, tabs): (Set<FleetBridgePluginID>, [FleetBridgeTab]) in [
            (defaults.enabledPlugins, [.fuel, .link, .fleet]),
            ([.gateway], [.fuel]), ([.pulseFuel], [.fuel]), ([.fleetLink], [.link]),
            ([.fleetHost], [.fleet]), ([], []),
        ] {
            let preferences = FleetBridgePreferences(enabledPlugins: plugins)
            try bus.writePreferences(preferences)
            XCTAssertEqual(bus.readPreferences().enabledPlugins, plugins)
            XCTAssertEqual(FleetBridgeElection.evaluate(
                selfSlot: .bridge, preferences: preferences, slots: [:]
            ).availableTabs, tabs)
        }
        let future = Data(#"{"enabledPlugins":["fleet_link","future_plugin"]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(FleetBridgePreferences.self, from: future).enabledPlugins, [.fleetLink])
    }

    func testBridgeWinsAndLegacyHostYields() throws {
        let bus = FleetBridgeBus(baseDirectoryURL: tempDir)
        try bus.publishSlot(FleetBridgeSlotEnvelope(slotId: .host, appName: "OPL Fleet Host"))
        try bus.publishSlot(FleetBridgeSlotEnvelope(slotId: .bridge, appName: "OPL Fleet Bridge"))
        let slots = bus.readActiveSlots()
        XCTAssertEqual(slots[.bridge]?.priority, 200)
        XCTAssertEqual(slots[.bridge]?.canLead, true)
        XCTAssertTrue(FleetBridgeElection.evaluate(selfSlot: .bridge, slots: slots).shouldShowStatusItem)
        let host = FleetBridgeElection.evaluate(selfSlot: .host, slots: slots)
        XCTAssertEqual(host.leaderSlot, .bridge)
        XCTAssertFalse(host.shouldShowStatusItem)
    }

    func testLocalControllerKeepsHomeSiteAndValidatesNodeIdentity() {
        let node = FleetBridgeNodeItem(nodeId: "m5-pro-mac-mini", displayName: "M5 Pro Mac mini",
                                       site: "home", liveState: .readyLan,
                                       hardwareSummary: "macOS · controller", isLocal: true)
        XCTAssertTrue(node.isLocal)
        XCTAssertTrue(node.isController)
        XCTAssertEqual(node.humanSiteLabel, "家庭")
        for valid in [node.nodeId, "1.a_b", String(repeating: "a", count: 63)] {
            XCTAssertTrue(FleetBridgeNodeItem.isValidNodeId(valid), valid)
        }
        for invalid in ["192.168.1.1", "-node", "Node", " node", "node\n", "", String(repeating: "a", count: 64)] {
            XCTAssertFalse(FleetBridgeNodeItem.isValidNodeId(invalid), invalid)
        }
    }

    func testSingleSlotStandaloneSelfBootstraps() throws {
        let bus = FleetBridgeBus(
            baseDirectoryURL: tempDir.appendingPathComponent("bridge", isDirectory: true),
            gatewayFallbackStateURL: tempDir.appendingPathComponent("missing-gateway.json")
        )
        let agentPayload = FleetAgentSlotPayload(
            tokensPerSecond: 42.5,
            activeSessions: 2,
            providers: [
                ProviderFuelItem(
                    providerId: "codex",
                    displayName: "Codex CLI",
                    billingMode: .officialSubscription,
                    primaryWindow: FuelWindowGauge(label: "5h 窗口", usedPercent: 26, resetHint: "2h 10m 后重置")
                )
            ]
        )
        try bus.publishSlot(
            FleetBridgeSlotEnvelope(
                slotId: .agent,
                pid: ProcessInfo.processInfo.processIdentifier,
                appName: "OPL Fleet Agent",
                agent: agentPayload
            )
        )

        let slots = bus.readActiveSlots()
        let election = FleetBridgeElection.evaluate(selfSlot: .agent, cooperationEnabled: true, slots: slots)

        XCTAssertTrue(election.shouldShowStatusItem)
        XCTAssertFalse(election.isUnifiedBridgeMode)
        XCTAssertEqual(election.leaderSlot, .agent)
        XCTAssertEqual(election.stripText, "42 t/s")
    }

    func testMultiAppElectionSelectsHostWithLocalFirstTabPriority() throws {
        let bus = FleetBridgeBus(
            baseDirectoryURL: tempDir.appendingPathComponent("bridge", isDirectory: true),
            gatewayFallbackStateURL: tempDir.appendingPathComponent("gateway-state.json")
        )

        let gatewayJSON: [String: Any] = [
            "schema": "opl_gateway.state.v1",
            "account": [
                "profile": [
                    "email": "gaofeng@medopl.com",
                    "balanceAmount": 38.5,
                    "balanceCurrency": "USD"
                ],
                "usage": [
                    "todayCost": 1.25,
                    "currency": "USD"
                ]
            ],
            "managedGroupKeys": [
                "codex": [
                    "status": "active",
                    "maskedKey": "sk-opl***9a",
                    "name": "Codex Key"
                ]
            ],
            "agentPreferences": [
                "codex": [
                    "enabled": true,
                    "lastAppliedAt": "2026-12-05T00:00:00Z"
                ]
            ]
        ]
        let gwData = try JSONSerialization.data(withJSONObject: gatewayJSON)
        try gwData.write(to: tempDir.appendingPathComponent("gateway-state.json"))

        let myPid = ProcessInfo.processInfo.processIdentifier
        try bus.publishSlot(
            FleetBridgeSlotEnvelope(
                slotId: .host,
                pid: myPid,
                appName: "OPL Fleet Host",
                host: FleetHostSlotPayload(
                    daemonAlive: true,
                    localRunningJobs: 1,
                    remoteRunningJobs: 1,
                    nodes: [
                        FleetBridgeNodeItem(nodeId: "mac-mini", displayName: "Mac mini", liveState: .readyLan, isLocal: true, priority: 400),
                        FleetBridgeNodeItem(nodeId: "workstation", displayName: "Workstation", liveState: .leased, priority: 850),
                        FleetBridgeNodeItem(nodeId: "mbp-i9", displayName: "MBP i9", liveState: .sleepingWakeable, wakeCapable: true, priority: 700)
                    ]
                )
            )
        )
        try bus.publishSlot(
            FleetBridgeSlotEnvelope(
                slotId: .agent,
                pid: myPid,
                appName: "OPL Fleet Agent",
                agent: FleetAgentSlotPayload(
                    tokensPerSecond: 88.0,
                    providers: [
                        ProviderFuelItem(
                            providerId: "codex",
                            displayName: "Codex CLI",
                            billingMode: .oplGatewayAPIKey,
                            gatewayGroupSlug: "codex"
                        )
                    ]
                )
            )
        )
        try bus.publishSlot(
            FleetBridgeSlotEnvelope(
                slotId: .link,
                pid: myPid,
                appName: "OPL Fleet Link",
                link: FleetLinkSlotPayload(remoteEnabled: true, connectedDevices: 1, pairedDevices: 2, oplAppConnected: true)
            )
        )

        let slots = bus.readActiveSlots()
        let hostView = FleetBridgeElection.evaluate(selfSlot: .host, cooperationEnabled: true, slots: slots)
        let agentView = FleetBridgeElection.evaluate(selfSlot: .agent, cooperationEnabled: true, slots: slots)
        let linkView = FleetBridgeElection.evaluate(selfSlot: .link, cooperationEnabled: true, slots: slots)
        let gatewayView = FleetBridgeElection.evaluate(selfSlot: .gateway, cooperationEnabled: true, slots: slots)

        XCTAssertTrue(hostView.shouldShowStatusItem)
        XCTAssertTrue(hostView.isUnifiedBridgeMode)
        XCTAssertEqual(hostView.availableTabs, [.fuel, .link, .fleet])
        XCTAssertEqual(hostView.stripText, "88 t/s · ↻2")
        let fuelView = FleetBridgeElection.evaluate(selfSlot: .host, cooperationEnabled: true, stripMode: .fuelAndThroughput, slots: slots)
        XCTAssertEqual(fuelView.stripText, "$38.50 · 88 t/s")

        XCTAssertFalse(agentView.shouldShowStatusItem)
        XCTAssertFalse(linkView.shouldShowStatusItem)
        XCTAssertFalse(gatewayView.shouldShowStatusItem)
        XCTAssertEqual(hostView.gatewayPayload?.accountEmailMasked, "ga***@medopl.com")
    }

    func testNodeSortingAndUnifiedInactiveFoldingPreservesAllEightNodes() {
        let payload = FleetHostSlotPayload(
            daemonAlive: true,
            nodes: [
                FleetBridgeNodeItem(nodeId: "ws", displayName: "RTX 4090 工作站", liveState: .sleepingWakeable, hardwareSummary: "development · windows · wsl · gpu", wakeCapable: true, isLocal: false, priority: 850),
                FleetBridgeNodeItem(nodeId: "mbp-i9", displayName: "Intel i9 MacBook Pro", liveState: .readyLan, hardwareSummary: "development · macos · intel", isLocal: false, priority: 700),
                FleetBridgeNodeItem(nodeId: "nuc", displayName: "RTX 3090 NUC", liveState: .sleepingWakeable, hardwareSummary: "development · windows · wsl · gpu", wakeCapable: true, isLocal: false, priority: 550),
                FleetBridgeNodeItem(nodeId: "mini", displayName: "M5 Pro Mac mini", site: "home", liveState: .readyLan, hardwareSummary: "controller · development · macos · apple-silicon", isLocal: true, priority: 400),
                FleetBridgeNodeItem(nodeId: "m4max", displayName: "M4 Max MacBook Pro", site: "portable", liveState: .readyTailscale, isLocal: false, priority: 350),
                FleetBridgeNodeItem(nodeId: "imac", displayName: "Intel i9 iMac", site: "lab", liveState: .offline, isLocal: false, priority: 200),
                FleetBridgeNodeItem(nodeId: "m1max", displayName: "M1 Max MacBook Pro", site: "lab", liveState: .readyTailscale, isLocal: false, priority: 180),
                FleetBridgeNodeItem(nodeId: "mba-m2", displayName: "M2 MacBook Air", site: "portable", liveState: .offline, isLocal: false, priority: 100)
            ]
        )

        XCTAssertEqual(payload.sortedOnlineNodes.map(\.nodeId), ["mini", "mbp-i9", "m4max", "m1max"])
        XCTAssertEqual(payload.sortedInactiveNodes.map(\.nodeId), ["ws", "nuc", "imac", "mba-m2"])
        let mini = payload.sortedOnlineNodes.first
        XCTAssertEqual(mini?.isController, true)
        XCTAssertEqual(mini?.isLocal, true)
        XCTAssertEqual(mini?.humanSiteLabel, "家庭")
        XCTAssertEqual(mini?.humanHardwareSummary, "macOS · Apple Silicon")
        let mbpI9 = payload.sortedOnlineNodes.dropFirst().first
        XCTAssertEqual(mbpI9?.isController, false)
        XCTAssertEqual(mbpI9?.displayName, "Intel i9 MacBook Pro")
        let imac = payload.sortedInactiveNodes.first(where: { $0.nodeId == "imac" })
        XCTAssertEqual(imac?.displayName, "Intel i9 iMac")
        XCTAssertEqual(imac?.humanSiteLabel, "实验室")

        XCTAssertTrue(FleetBridgeNodeItem.isValidNodeId("gaofeng-imac"))
        XCTAssertTrue(FleetBridgeNodeItem.isValidNodeId("mac_mini.01"))
        XCTAssertFalse(FleetBridgeNodeItem.isValidNodeId(""))
        XCTAssertFalse(FleetBridgeNodeItem.isValidNodeId("-bad-prefix"))
        XCTAssertFalse(FleetBridgeNodeItem.isValidNodeId("UpperCaseNotCanonical"))
        XCTAssertFalse(FleetBridgeNodeItem.isValidNodeId("192.168.1.10"))
    }

    func testDispatchVisualAnchorsAndProbeClassification() {
        let nodes = [
            FleetBridgeNodeItem(nodeId: "gaofeng-mini-m5pro", displayName: "M5 Pro Mac mini", liveState: .readyLan, hardwareSummary: "controller · development · macos · apple-silicon", isLocal: true, priority: 400),
            FleetBridgeNodeItem(nodeId: "gaofeng-workstation", displayName: "RTX 4090 工作站", liveState: .readyLan, isLocal: false, priority: 850)
        ]

        let probe = FleetBridgeDispatchItem(
            runId: "rc-exec-1",
            originCarrier: "gemini",
            originContext: "opl-remote-oS7OV1",
            executedOn: "self-node",
            routeChannel: "local",
            commandSummary: "printf %s auto-host-ok",
            status: .completed,
            startedAt: "2026-12-05T03:56:18.717Z",
            durationMs: 51
        )
        XCTAssertTrue(probe.isRoutineConnectivityProbe)
        XCTAssertNil(probe.cleanProjectContext)
        XCTAssertEqual(probe.targetDisplayName(using: nodes), "本机 · M5 Pro Mac mini")

        let job = FleetBridgeDispatchItem(
            runId: "rc-job-2",
            originCarrier: "codex",
            originContext: "med-autocast",
            executedOn: "workstation",
            routeChannel: "tailscale_or_ssh",
            commandSummary: "/bin/zsh -lc 'pytest -q tests/'",
            status: .started,
            startedAt: "2026-12-05T07:00:00Z",
            woken: true
        )
        XCTAssertFalse(job.isRoutineConnectivityProbe)
        XCTAssertEqual(job.carrierBadgeTitle, "Codex")
        XCTAssertEqual(job.cleanProjectContext, "med-autocast")
        XCTAssertEqual(job.humanIntentTitle, "运行测试验证")
        XCTAssertEqual(job.targetDisplayName(using: nodes), "RTX 4090 工作站")
        XCTAssertEqual(job.humanRouteChannelLabel, "异地组网")
    }

    @MainActor
    func testActionHandlerHoldsClaimAcrossSuspensionAndSuppressesRedelivery() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let owner = FleetBridgeBus(baseDirectoryURL: directory)
        let competing = FleetBridgeBus(baseDirectoryURL: directory)
        let original = FleetBridgeActionCommand(targetSlot: .link, action: "create_pairing")
        try owner.enqueueAction(original)
        var attempts = 0
        let result = try await owner.processActions(for: .link) { action in
            attempts += 1
            XCTAssertEqual(action.id, original.id)
            try competing.enqueueAction(original)
            await Task.yield()
            let rival = competing.consumeActions(for: .link, pidChecker: { _ in false }) { _ in
                XCTFail("A second owner took an active command")
            }
            XCTAssertTrue(rival.isEmpty)
        }
        XCTAssertEqual(result, 1)
        XCTAssertEqual(attempts, 1)
        try owner.enqueueAction(original)
        let replay = await competing.processActions(for: .link) { _ in XCTFail("Late duplicate executed") }
        XCTAssertEqual(replay, 0)
        XCTAssertFalse(owner.hasPendingActions(for: .link))
    }

    @MainActor
    func testFailedActionPreservesUnprocessedCommandsAndDiscardsExpiredItems() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bus = FleetBridgeBus(baseDirectoryURL: directory)
        for seconds in [120.0, 4.0, 1.0] {
            try bus.enqueueAction(FleetBridgeActionCommand(
                targetSlot: .gateway, action: "refresh", createdAt: Date().addingTimeInterval(-seconds)
            ))
        }
        do {
            try await bus.processActions(for: .gateway) { _ in
                await Task.yield()
                throw CancellationError()
            }
            XCTFail("A failed receiver must not acknowledge the command")
        } catch is CancellationError {}
        var processed = Set<String>()
        let count = await bus.processActions(for: .gateway) { item in
            processed.insert(item.id)
        }
        XCTAssertEqual(count, 2)
        XCTAssertEqual(processed.count, 2)
        XCTAssertFalse(bus.hasPendingActions(for: .gateway))
    }

    @MainActor
    func testCancellationAfterCompletionAcknowledgesAndPermanentRefusalDoesNotReplay() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bus = FleetBridgeBus(baseDirectoryURL: directory)
        let baseDate = Date()
        let first = FleetBridgeActionCommand(targetSlot: .gateway, action: "sign_in", createdAt: baseDate.addingTimeInterval(-2))
        let second = FleetBridgeActionCommand(targetSlot: .gateway, action: "refresh", createdAt: baseDate.addingTimeInterval(-1))
        try bus.enqueueAction(first)
        try bus.enqueueAction(second)
        let cancelled = Task { @MainActor in
            await bus.processActions(for: .gateway) { cmd in
                XCTAssertEqual(cmd.id, first.id)
                withUnsafeCurrentTask { task in task?.cancel() }
                await Task.yield()
            }
        }
        let count = await cancelled.value
        // Completed handler must be acknowledged (no double execution), while remaining queued items stay pending.
        XCTAssertEqual(count, 1)
        XCTAssertTrue(bus.hasPendingActions(for: .gateway))
        try bus.enqueueAction(first)
        var seen: [String] = []
        do {
            try await bus.processActions(for: .gateway) { cmd in
                seen.append(cmd.id)
                throw FleetBridgeBus.DeliveryError.rejected
            }
            XCTFail("Expected a refusal")
        } catch FleetBridgeBus.DeliveryError.rejected {}
        XCTAssertEqual(seen, [second.id])
        XCTAssertFalse(bus.hasPendingActions(for: .gateway))
        try bus.enqueueAction(second)
        let replay = await bus.processActions(for: .gateway) { _ in XCTFail("Repeated refused login") }
        XCTAssertEqual(replay, 0)
    }

    func testFallbackGatewayQuotaNormalizationIsMonotonicWithoutThresholdCliff() throws {
        let normalizeDefault = FleetBridgeBus.normalizeGatewayQuota(unit: nil)
        let v10000 = try XCTUnwrap(normalizeDefault(10_000))
        let v10001 = try XCTUnwrap(normalizeDefault(10_001))
        XCTAssertLessThan(v10000, v10001)
        XCTAssertEqual(v10000, 10_000.0 / 500_000.0, accuracy: 1e-12)
        XCTAssertEqual(v10001, 10_001.0 / 500_000.0, accuracy: 1e-12)
        XCTAssertNil(normalizeDefault(-1))
        XCTAssertNil(normalizeDefault(.nan))

        let gwURL = tempDir.appendingPathComponent("gw-quota.json")
        let bus = FleetBridgeBus(
            baseDirectoryURL: tempDir.appendingPathComponent("quota-bridge", isDirectory: true),
            gatewayFallbackStateURL: gwURL
        )
        let payload: [String: Any] = [
            "managedGroupKeys": [
                "raw-default": [
                    "status": "active",
                    "maskedKey": "sk-***",
                    "preservedAttributes": ["unlimited_quota": false, "remain_quota": 500_000, "used_quota": 10_000]
                ],
                "explicit-usd": [
                    "status": "active",
                    "maskedKey": "sk-***",
                    "preservedAttributes": ["unlimited_quota": false, "quota_unit": "usd", "remain_quota": 12.5, "used_quota": 3.25]
                ],
                "explicit-usd-field": [
                    "status": "active",
                    "maskedKey": "sk-***",
                    "preservedAttributes": ["unlimited_quota": false, "remain_quota": 999, "remain_quota_usd": 4.5, "used_quota_usd": 1.5]
                ],
            ]
        ]
        try JSONSerialization.data(withJSONObject: payload).write(to: gwURL)
        let fallback = try XCTUnwrap(bus.readFallbackGatewayPayload())
        let bySlug = Dictionary(uniqueKeysWithValues: fallback.groupQuotas.map { ($0.groupSlug, $0) })
        XCTAssertEqual(try XCTUnwrap(bySlug["raw-default"]?.remainingQuotaUSD), 1.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(bySlug["raw-default"]?.usedQuotaUSD), 0.02, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(bySlug["explicit-usd"]?.remainingQuotaUSD), 12.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(bySlug["explicit-usd"]?.usedQuotaUSD), 3.25, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(bySlug["explicit-usd-field"]?.remainingQuotaUSD), 4.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(bySlug["explicit-usd-field"]?.usedQuotaUSD), 1.5, accuracy: 1e-9)
    }

    func testActionOutboxRoundTripAndDrain() throws {
        let bus = FleetBridgeBus(
            baseDirectoryURL: tempDir.appendingPathComponent("bridge", isDirectory: true),
            gatewayFallbackStateURL: tempDir.appendingPathComponent("missing.json")
        )
        try bus.enqueueAction(
            FleetBridgeActionCommand(
                targetSlot: .host,
                action: "wake_node",
                arguments: ["node_id": "gaofeng-workstation"]
            )
        )
        try bus.enqueueAction(
            FleetBridgeActionCommand(
                targetSlot: .link,
                action: "open_opl_app"
            )
        )

        let hostActions = bus.drainActions(for: .host)
        XCTAssertEqual(hostActions.count, 1)
        XCTAssertEqual(hostActions.first?.action, "wake_node")
        XCTAssertEqual(hostActions.first?.arguments["node_id"], "gaofeng-workstation")
        XCTAssertTrue(bus.drainActions(for: .host).isEmpty)

        let linkActions = bus.drainActions(for: .link)
        XCTAssertEqual(linkActions.count, 1)
        XCTAssertEqual(linkActions.first?.action, "open_opl_app")
    }
}

extension OPLFleetBridgeKitTests {
    func testDisplayFormattingAndProviderOrder() {
        XCTAssertEqual(FleetBridgeDisplayFormat.money(48_019.28), "$48,019.28")
        XCTAssertEqual(FleetBridgeDisplayFormat.money(54.91, currency: "CNY"), "¥54.91")
        XCTAssertEqual(FleetBridgeDisplayFormat.tokens(302_541_933), "302.5M tok")
        XCTAssertEqual(FleetBridgeDisplayFormat.tokens(0), "0 tok")

        let providers = [
            ProviderFuelItem(providerId: "claude", displayName: "Claude", billingMode: .officialSubscription, activeSessions: 1),
            ProviderFuelItem(providerId: "gemini_app", displayName: "Gemini App", billingMode: .officialSubscription),
            ProviderFuelItem(providerId: "codex", displayName: "Codex", billingMode: .officialSubscription, tokensPerSecond: 2_300),
            ProviderFuelItem(providerId: "agy", displayName: "Antigravity", billingMode: .officialSubscription, tokensPerSecond: 4_000),
        ]
        // Default preferences keep canonical spatial order (`codex` -> `agy` -> `gemini_app` -> `claude`) without dynamic jumping.
        XCTAssertEqual(ProviderFuelItem.displayOrder(providers).map(\.providerId), ["codex", "agy", "gemini_app", "claude"])
        // Explicit `.activeFirst` sort mode still supports generating-first ordering when opted in.
        XCTAssertEqual(
            ProviderFuelItem.displayOrder(providers, preferences: FleetBridgePreferences(fuelSortMode: .activeFirst)).map(\.providerId),
            ["agy", "codex", "claude", "gemini_app"]
        )

        // Harnesses maintain canonical order regardless of enabled/online toggle state.
        let harnesses = [
            LinkHarnessItem(id: "claude", harnessIds: ["claude"], name: "Claude", online: true, isEnabled: true, isReadOnly: false, statusLabel: ""),
            LinkHarnessItem(id: "agy", harnessIds: ["agy"], name: "Antigravity", online: false, isEnabled: false, isReadOnly: false, statusLabel: ""),
            LinkHarnessItem(id: "codex", harnessIds: ["codex"], name: "Codex", online: false, isEnabled: false, isReadOnly: false, statusLabel: ""),
        ]
        XCTAssertEqual(LinkHarnessItem.displayOrder(harnesses).map(\.id), ["codex", "agy", "claude"])

        // Online nodes never jump order when a node transitions between ready and leased.
        let leaseTestPayload = FleetHostSlotPayload(
            daemonAlive: true,
            nodes: [
                FleetBridgeNodeItem(nodeId: "mini", displayName: "M5 Pro Mac mini", liveState: .readyLan, isLocal: true, priority: 400),
                FleetBridgeNodeItem(nodeId: "ws", displayName: "RTX 4090 工作站", liveState: .readyLan, isLocal: false, priority: 850),
                FleetBridgeNodeItem(nodeId: "m4", displayName: "M4 Max MacBook Pro", liveState: .leased, isLocal: false, priority: 350),
            ]
        )
        XCTAssertEqual(leaseTestPayload.sortedOnlineNodes.map(\.nodeId), ["mini", "ws", "m4"])

        let targets = ["unknown", "crommacode", "dsh", "claude", "agy", "codex"].map {
            GatewayAgentRoutingItem(targetId: $0, displayName: $0, installed: true, gatewayActive: true, routingTitle: "")
        }
        XCTAssertEqual(
            GatewayAgentRoutingItem.displayOrder(targets).map(\.routingBadgeTitle),
            ["Codex", "Gemini", "Claude", "DeepSeek", "Gemini · DeepSeek", "已托管"]
        )
    }

    func testDeviceSymbolsAndSemanticNodeBadges() throws {
        for (device, symbol) in [
            ("Mac mini M5", "macmini"), ("MacBook Pro", "laptopcomputer"), ("iMac", "desktopcomputer"),
            ("Intel NUC", "pc"), ("Windows 工作站", "pc"), ("RTX 4090", "pc"),
            ("WSL2", "pc"), ("GPU 节点", "pc"), ("云主机", "cloud"), ("Linux", "server.rack"),
        ] {
            let node = FleetBridgeNodeItem(nodeId: "node", displayName: device, liveState: .offline)
            XCTAssertEqual(node.deviceSymbolName, symbol, device)
        }

        // Verify 7+ labels are preserved end-to-end without 4-label truncation, driving dual-track & capability badges
        let workstation = FleetBridgeNodeItem(
            nodeId: "gaofeng-workstation",
            displayName: "RTX 4090 Workstation",
            site: "home",
            liveState: .sleepingWakeable,
            hardwareSummary: "development · windows · wsl · gpu · hyperv · android-emulator · windows-clean-guest-reserve",
            labels: ["development", "windows", "wsl", "gpu", "hyperv", "android-emulator", "windows-clean-guest-reserve"],
            wakeCapable: true,
            priority: 850
        )
        XCTAssertEqual(workstation.deviceSymbolName, "pc")
        XCTAssertEqual(workstation.siteSymbolName, "house.fill")
        XCTAssertEqual(workstation.osFamily, .windowsWSL)
        XCTAssertEqual(workstation.osFamily?.isDualTrack, true)
        XCTAssertEqual(workstation.archFamily, .x86_64)
        XCTAssertEqual(workstation.capabilityBadges, [.gpu, .virtualization])

        let macMini = FleetBridgeNodeItem(
            nodeId: "gaofeng-mini-m5pro",
            displayName: "M5 Pro Mac mini",
            site: "home",
            liveState: .readyLan,
            labels: ["controller", "development", "macos", "apple-silicon", "mac-gui", "mac-signing", "tart"],
            isLocal: true,
            priority: 400
        )
        XCTAssertTrue(macMini.isController)
        XCTAssertEqual(macMini.osFamily, .macOS)
        XCTAssertEqual(macMini.archFamily, .arm64)
        XCTAssertEqual(macMini.archFamily?.dieMonogram, "A")
        XCTAssertEqual(macMini.capabilityBadges, [.virtualization])

        let mbpIntel = FleetBridgeNodeItem(
            nodeId: "gaofeng-mbp-i9",
            displayName: "Intel i9 MacBook Pro",
            site: "home",
            liveState: .readyLan,
            labels: ["development", "macos", "intel", "x86-64", "docker", "offload"],
            priority: 700
        )
        XCTAssertEqual(mbpIntel.osFamily, .macOS)
        XCTAssertEqual(mbpIntel.archFamily, .intelX86)
        XCTAssertEqual(mbpIntel.archFamily?.dieMonogram, "i")
        XCTAssertEqual(mbpIntel.capabilityBadges, [.container])

        // Legacy JSON without `labels` key still decodes cleanly
        let legacyNodeJSON = #"{"nodeId":"gaofeng-nuc","displayName":"RTX 3090 NUC","liveState":"sleeping_wakeable","hardwareSummary":"development · windows · wsl · gpu","wakeCapable":true,"sleepCapable":true,"isLocal":false,"priority":550}"#
        let decoded = try JSONDecoder().decode(FleetBridgeNodeItem.self, from: Data(legacyNodeJSON.utf8))
        XCTAssertEqual(decoded.labels, [])
        XCTAssertEqual(decoded.osFamily, .windowsWSL)
        XCTAssertEqual(decoded.archFamily, .intelX86)
        XCTAssertEqual(decoded.capabilityBadges, [.gpu])
    }

    func testRemoteTransportIntentAndPreview() {
        func record(_ command: String) -> FleetBridgeDispatchItem {
            FleetBridgeDispatchItem(runId: "test", executedOn: "local", commandSummary: command, status: .completed, startedAt: "")
        }
        let ssh = record(#"/bin/zsh -lc 'ssh -o BatchMode=yes -o ConnectTimeout=10 -p 2222 user@studio "cd repo && swift test"'"#)
        XCTAssertEqual(ssh.humanIntentTitle, "SSH 远端执行 · studio")
        XCTAssertEqual(ssh.cleanedCommandPreview, "cd repo && swift test")
        let rsync = record(#"rsync -avze "ssh -o BatchMode=yes" --exclude "build stuff" "./my source/" user@studio:/srv/work/"#)
        XCTAssertEqual(rsync.humanIntentTitle, "文件同步 · studio")
        XCTAssertEqual(rsync.cleanedCommandPreview, #""./my source/" → /srv/work/"#)
        let pull = record("rsync -a user@[fd00::1]:/srv/work/ ./")
        XCTAssertEqual(pull.humanIntentTitle, "文件同步 · fd00::1")
        XCTAssertEqual(pull.cleanedCommandPreview, "/srv/work/ → ./")
        XCTAssertEqual(record("swift test").humanIntentTitle, "运行测试验证")
    }

    @MainActor
    func testDirectoryWatcherObservesPreferenceSlotAndActionWrites() async throws {
        let bus = FleetBridgeBus(baseDirectoryURL: tempDir.appendingPathComponent("bridge"))
        var callback: XCTestExpectation?
        var observedLatency = 0.0
        var start = DispatchTime.now()
        let watcher = FleetBridgeDirectoryWatcher(bus: bus) {
            observedLatency = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
            callback?.fulfill()
            callback = nil
        }
        defer { watcher.stop() }

        let writes: [(String, () throws -> Void)] = [
            ("preferences", { try bus.writePreferences(FleetBridgePreferences()) }),
            ("slots", { try bus.publishSlot(FleetBridgeSlotEnvelope(slotId: .agent, appName: "Test")) }),
            ("actions", { try bus.enqueueAction(FleetBridgeActionCommand(targetSlot: .agent, action: "test")) }),
        ]
        for (name, write) in writes {
            let changed = expectation(description: name)
            callback = changed
            start = .now()
            try write()
            await fulfillment(of: [changed], timeout: 1)
            XCTAssertGreaterThanOrEqual(observedLatency, 40)
            print("Fleet Bridge watcher \(name) latency: \(observedLatency) ms")
        }
        let staged = tempDir.appendingPathComponent("preferences-next.json")
        try Data("{}".utf8).write(to: staged)
        let replaced = expectation(description: "preferences replaced by another process")
        callback = replaced
        let writer = Process()
        writer.executableURL = URL(fileURLWithPath: "/bin/mv")
        writer.arguments = ["-f", staged.path, bus.preferencesFileURL.path]
        start = .now()
        try writer.run()
        await fulfillment(of: [replaced], timeout: 1)
        writer.waitUntilExit()
        XCTAssertEqual(writer.terminationStatus, 0)
        print("Fleet Bridge watcher child process latency: \(observedLatency) ms")

        watcher.stop()
        let stopped = expectation(description: "no callbacks after stop")
        stopped.isInverted = true
        callback = stopped
        try bus.writePreferences(FleetBridgePreferences())
        await fulfillment(of: [stopped], timeout: 0.12)
    }

    func testFuelPreferencesBackwardCompatibleDecodingAndRoundTrip() throws {
        let legacyJSON = #"{"schema":"opl.fleet.bridge.preferences.v1","cooperationEnabled":false,"stripMode":"icon_only","updatedAt":"2026-12-06T01:00:00Z"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let legacy = try decoder.decode(FleetBridgePreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(legacy.cooperationEnabled)
        XCTAssertEqual(legacy.stripMode, .iconOnly)
        XCTAssertEqual(legacy.fuelSortMode, .custom)
        XCTAssertFalse(legacy.fuelAutoCollapseInactive)
        XCTAssertTrue(legacy.fuelProviderOrder.isEmpty)
        XCTAssertTrue(legacy.fuelProviderDisplayModes.isEmpty)

        let bus = FleetBridgeBus(baseDirectoryURL: tempDir.appendingPathComponent("prefs-bridge"))
        let custom = FleetBridgePreferences(
            cooperationEnabled: true,
            stripMode: .throughput,
            fuelSortMode: .activeFirst,
            fuelAutoCollapseInactive: true,
            fuelProviderOrder: ["gemini_app", "codex", "antigravity_cli", "antigravity"],
            fuelProviderDisplayModes: ["claude": .hidden, "gemini_app": .expanded]
        )
        try bus.writePreferences(custom)
        let loaded = bus.readPreferences()
        XCTAssertEqual(loaded.fuelSortMode, .activeFirst)
        XCTAssertTrue(loaded.fuelAutoCollapseInactive)
        XCTAssertEqual(loaded.fuelProviderOrder, ["gemini_app", "codex", "antigravity_cli", "antigravity"])
        XCTAssertEqual(loaded.fuelProviderDisplayModes["claude"], .hidden)
        XCTAssertEqual(loaded.fuelProviderDisplayModes["gemini_app"], .expanded)
    }

    func testProviderFuelItemOrderingAndLowQuotaAlert() {
        let items = [
            ProviderFuelItem(providerId: "claude", displayName: "Claude Code", billingMode: .oplGatewayAPIKey),
            ProviderFuelItem(providerId: "antigravity_cli", displayName: "Antigravity CLI", billingMode: .oplGatewayAPIKey, tokensPerSecond: 120),
            ProviderFuelItem(
                providerId: "gemini_app",
                displayName: "Gemini App",
                billingMode: .officialSubscription,
                primaryWindow: FuelWindowGauge(label: "5h 会话窗口", usedPercent: 98),
                activeSessions: 4
            ),
            ProviderFuelItem(providerId: "codex", displayName: "Codex", billingMode: .oplGatewayAPIKey),
            ProviderFuelItem(providerId: "antigravity", displayName: "Antigravity", billingMode: .officialSubscription),
        ]

        // Default preferences keep canonical fixed order (`codex` -> `antigravity` -> `antigravity_cli` -> `gemini_app` -> `claude`).
        let defaultSorted = ProviderFuelItem.displayOrder(items, preferences: FleetBridgePreferences())
        XCTAssertEqual(defaultSorted.map(\.providerId), ["codex", "antigravity", "antigravity_cli", "gemini_app", "claude"])

        // ActiveFirst puts generating item (antigravity_cli) first, then activeSessions (gemini_app), then default rank (codex, antigravity, claude).
        let activeSorted = ProviderFuelItem.displayOrder(items, preferences: FleetBridgePreferences(fuelSortMode: .activeFirst))
        XCTAssertEqual(activeSorted.map(\.providerId), ["antigravity_cli", "gemini_app", "codex", "antigravity", "claude"])

        // Custom order hides claude and respects explicit user sequence even when another item is generating.
        let customPrefs = FleetBridgePreferences(
            fuelSortMode: .custom,
            fuelProviderOrder: ["codex", "antigravity", "gemini_app", "antigravity_cli"],
            fuelProviderDisplayModes: ["claude": .hidden]
        )
        let customSorted = ProviderFuelItem.displayOrder(items, preferences: customPrefs)
        XCTAssertEqual(customSorted.map(\.providerId), ["codex", "antigravity", "gemini_app", "antigravity_cli"])
        XCTAssertEqual(ProviderFuelItem.orderedForSettings(items, preferences: customPrefs).map(\.providerId), ["codex", "antigravity", "gemini_app", "antigravity_cli", "claude"])

        XCTAssertTrue(try XCTUnwrap(items.first { $0.providerId == "gemini_app" }).hasLowQuotaAlert)
        XCTAssertFalse(try XCTUnwrap(items.first { $0.providerId == "codex" }).hasLowQuotaAlert)
    }

    func testNodeHardwareSpecsAndCpuModelArchInference() throws {
        let ws = FleetBridgeNodeItem(
            nodeId: "gaofeng-workstation",
            displayName: "RTX 4090 Workstation",
            site: "home",
            networkTier: "lan",
            liveState: .sleepingWakeable,
            labels: ["development", "windows", "wsl", "gpu", "hyperv"],
            cpuCores: 32,
            memoryGb: 64,
            gpuSummary: "RTX 4090 24G",
            cpuModel: "13th Gen Intel(R) Core(TM) i9-13900K",
            wakeCapable: true,
            sleepCapable: true
        )
        XCTAssertEqual(ws.osFamily, .windowsWSL)
        XCTAssertEqual(ws.archFamily, .intelX86)
        XCTAssertEqual(ws.compactComputeSpecText, "32C · 64G")
        XCTAssertEqual(ws.compactGpuBadgeText, "4090 24G")
        XCTAssertTrue(ws.computeSpecTooltip.contains("i9-13900K"))

        let mini = FleetBridgeNodeItem(
            nodeId: "gaofeng-mini-m5pro",
            displayName: "M5 Pro Mac mini",
            site: "home",
            networkTier: "lan",
            liveState: .readyLan,
            labels: ["controller", "macos", "apple-silicon", "tart"],
            cpuCores: 18,
            memoryGb: 64,
            gpuSummary: nil,
            cpuModel: "Apple M5 Pro",
            isLocal: true
        )
        XCTAssertEqual(mini.archFamily, .arm64)
        XCTAssertEqual(mini.compactComputeSpecText, "18C · 64G")
        XCTAssertNil(mini.compactGpuBadgeText)
        XCTAssertTrue(mini.computeSpecTooltip.contains("统一内存"))
    }

    func testNodePlatformAIComputeBadgesAndHoverSummary() throws {
        func workstation(_ name: String, gpu: String, memory: Int? = nil, labels: [String] = ["windows", "gpu"]) -> FleetBridgeNodeItem {
            FleetBridgeNodeItem(
                nodeId: name.lowercased().replacingOccurrences(of: " ", with: "-"),
                displayName: name,
                liveState: .readyLan,
                labels: labels,
                memoryGb: memory,
                gpuSummary: gpu,
                cpuModel: "13th Gen Intel(R) Core(TM) i9-13900K CPU @ 3.00GHz"
            )
        }
        func assertCUDA(_ node: FleetBridgeNodeItem, bars: Int, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(node.aiComputeBadge, FleetNodeAIComputeBadge(ecosystem: .cuda, bars: bars), file: file, line: line)
        }

        let rtx4090 = workstation("RTX 4090 Workstation", gpu: "NVIDIA RTX 4090 24G", memory: 64)
        assertCUDA(rtx4090, bars: 3)
        XCTAssertEqual(rtx4090.platformStack, .windows)
        XCTAssertTrue(rtx4090.hoverDetailSummary.contains("独显 NVIDIA RTX 4090 24G"))
        XCTAssertTrue(rtx4090.hoverDetailSummary.contains("13900K"))
        XCTAssertFalse(rtx4090.hoverDetailSummary.contains("(R)"))

        assertCUDA(workstation("RTX 3090 NUC", gpu: "RTX 3090 24G"), bars: 2)

        let m4Max = FleetBridgeNodeItem(
            nodeId: "m4-max", displayName: "M4 Max Mac Studio", liveState: .readyLan,
            labels: ["macos", "apple-silicon"], memoryGb: 128
        )
        XCTAssertEqual(m4Max.platformStack, .appleSilicon)
        XCTAssertEqual(m4Max.aiComputeBadge, FleetNodeAIComputeBadge(ecosystem: .mlx, bars: 3))
        XCTAssertTrue(m4Max.hoverDetailSummary.contains("Apple 统一内存 GPU/ANE"))

        let m5Pro = FleetBridgeNodeItem(
            nodeId: "m5-pro", displayName: "M5 Pro Mac mini", liveState: .readyLan,
            labels: ["macos", "apple-silicon"], memoryGb: 64
        )
        XCTAssertEqual(m5Pro.aiComputeBadge, FleetNodeAIComputeBadge(ecosystem: .mlx, bars: 2))

        let m2 = FleetBridgeNodeItem(
            nodeId: "m2-air", displayName: "M2 Air MacBook Air", liveState: .readyLan,
            labels: ["macos", "apple-silicon"], memoryGb: 24
        )
        XCTAssertEqual(m2.aiComputeBadge, FleetNodeAIComputeBadge(ecosystem: .mlx, bars: 1))

        let intelMBP = FleetBridgeNodeItem(
            nodeId: "intel-i9-mbp", displayName: "Intel i9 MBP", liveState: .readyLan,
            labels: ["macos", "intel"], gpuSummary: "Radeon Pro 5500M",
            cpuModel: "Intel Core i9 CPU @ 2.3GHz"
        )
        XCTAssertEqual(intelMBP.platformStack, .appleIntel)
        XCTAssertNil(intelMBP.aiComputeBadge)
        XCTAssertTrue(intelMBP.hoverDetailSummary.contains("传统独显 Radeon Pro 5500M（无 CUDA）"))

        let intelIMac = FleetBridgeNodeItem(
            nodeId: "intel-i9-imac", displayName: "Intel i9 iMac", liveState: .readyLan,
            labels: ["macos", "intel"], gpuSummary: "Radeon Pro 580X"
        )
        XCTAssertNil(intelIMac.aiComputeBadge)

        let wsl = workstation("WSL2 Workstation", gpu: "RTX 4090 24G", labels: ["windows", "wsl", "linux"])
        XCTAssertEqual(wsl.platformStack, .windowsWSL)
        XCTAssertTrue(wsl.hoverDetailSummary.contains("WSL2 + Win 双轨"))
    }

    func testConsumeActionsAtomicInflightRecoveryAndSerializedPreferencesUpdate() throws {
        let bus = FleetBridgeBus(
            baseDirectoryURL: tempDir.appendingPathComponent("bridge-sm048", isDirectory: true),
            gatewayFallbackStateURL: tempDir.appendingPathComponent("missing.json")
        )
        let cmd = FleetBridgeActionCommand(
            targetSlot: .host,
            action: "wake_node",
            arguments: ["node_id": "node-alpha"]
        )
        try bus.enqueueAction(cmd)

        enum TestHandlerError: Error { case transientFailure }
        XCTAssertThrowsError(try bus.consumeActions(for: .host, handler: { _ in
            throw TestHandlerError.transientFailure
        }))
        // Failed handler rolls .inflight back to .json so the command is never lost.
        XCTAssertTrue(bus.hasPendingActions(for: .host))

        // Simulate a crashed consumer leaving an orphaned .inflight.<dead_pid>.<ms> entry.
        let entries = try FileManager.default.contentsOfDirectory(at: bus.actionsDirectoryURL, includingPropertiesForKeys: nil)
        let pendingURL = try XCTUnwrap(entries.first { $0.lastPathComponent.hasSuffix(".json") && !$0.lastPathComponent.hasPrefix(".") })
        let deadInflight = bus.actionsDirectoryURL.appendingPathComponent(".\(pendingURL.lastPathComponent).inflight.999999.1000.deadbeef")
        XCTAssertEqual(Darwin.rename(pendingURL.path, deadInflight.path), 0)

        var executed: [String] = []
        let drained = bus.consumeActions(for: .host, pidChecker: { _ in false }) { item in
            executed.append(item.action)
        }
        XCTAssertEqual(drained.count, 1)
        XCTAssertEqual(executed, ["wake_node"])
        XCTAssertFalse(bus.hasPendingActions(for: .host))

        // Concurrent updatePreferences calls serialize via .preferences.lock without lost updates.
        DispatchQueue.concurrentPerform(iterations: 8) { idx in
            _ = try? bus.updatePreferences { prefs in
                prefs.fuelProviderDisplayModes["provider-\(idx)"] = .expanded
            }
        }
        let finalPrefs = bus.readPreferences()
        for idx in 0..<8 {
            XCTAssertEqual(finalPrefs.fuelProviderDisplayModes["provider-\(idx)"], .expanded)
        }
    }
}
