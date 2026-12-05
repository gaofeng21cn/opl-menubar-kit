#if os(macOS)
import AppKit
import CoreImage.CIFilterBuiltins
import OPLMacMenuBarKit
import SwiftUI

private struct BridgeTabHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

public struct FleetBridgeStripLabel: View {
    public let symbolName: String
    public let stripText: String
    public let hasUpdate: Bool
    public let hasWarning: Bool

    public init(
        symbolName: String,
        stripText: String,
        hasUpdate: Bool = false,
        hasWarning: Bool = false
    ) {
        self.symbolName = symbolName
        self.stripText = stripText
        self.hasUpdate = hasUpdate
        self.hasWarning = hasWarning
    }

    public var body: some View {
        OPLMenuBarBadgedLabel(hasUpdate: hasUpdate) {
            HStack(spacing: 4) {
                Image(systemName: hasWarning ? "exclamationmark.triangle.fill" : symbolName)
                if !stripText.isEmpty {
                    Text(stripText)
                        .font(.caption.monospacedDigit())
                }
            }
        }
    }
}

public struct FleetBridgeUnifiedPopover<ExtraDiagnostics: View>: View {
    @MainActor
    private final class PopoverLayoutState: ObservableObject {
        @Published var measuredTabHeight: CGFloat = 0
    }

    public let state: FleetBridgeState
    @Binding public var selectedTab: FleetBridgeTab
    @ObservedObject public var updater: OPLAppUpdater
    public let appName: String
    public let versionLabel: String?
    public let onSendAction: (FleetBridgeActionCommand) -> Void
    public let onToggleCooperation: (Bool) -> Void
    public let onSelectStripMode: ((FleetBridgeStripMode) -> Void)?
    public let onToggleNotifications: (Bool) -> Void
    public let notificationsEnabled: Bool
    public let onRefresh: () -> Void
    public let onQuit: () -> Void
    private let extraDiagnostics: ExtraDiagnostics
    @StateObject private var layoutState = PopoverLayoutState()
    @Environment(\.displayScale) private var displayScale

    private static var maxScrollableBodyHeight: CGFloat { 580 }

    public init(
        state: FleetBridgeState,
        selectedTab: Binding<FleetBridgeTab>,
        updater: OPLAppUpdater,
        appName: String,
        versionLabel: String? = nil,
        notificationsEnabled: Bool = true,
        onSendAction: @escaping (FleetBridgeActionCommand) -> Void,
        onToggleCooperation: @escaping (Bool) -> Void,
        onSelectStripMode: ((FleetBridgeStripMode) -> Void)? = nil,
        onToggleNotifications: @escaping (Bool) -> Void,
        onRefresh: @escaping () -> Void,
        onQuit: @escaping () -> Void,
        @ViewBuilder extraDiagnostics: () -> ExtraDiagnostics
    ) {
        self.state = state
        self._selectedTab = selectedTab
        self.updater = updater
        self.appName = appName
        self.versionLabel = versionLabel ?? "Fleet Bridge v0.7" + (
            (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
                .map { " · \($0)" } ?? ""
        )
        self.notificationsEnabled = notificationsEnabled
        self.onSendAction = onSendAction
        self.onToggleCooperation = onToggleCooperation
        self.onSelectStripMode = onSelectStripMode
        self.onToggleNotifications = onToggleNotifications
        self.onRefresh = onRefresh
        self.onQuit = onQuit
        self.extraDiagnostics = extraDiagnostics()
    }

    private var effectiveTab: FleetBridgeTab {
        if state.availableTabs.contains(selectedTab) {
            return selectedTab
        }
        return state.availableTabs.first ?? .fuel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection

            if let err = state.hostPayload?.lastError, !err.isEmpty {
                Divider()
                OPLMenuBarErrorBanner(message: err, tint: .red)
            } else if let host = state.hostPayload, (host.flowNeedsActionCount > 0 || host.flowBlockedCount > 0) {
                Divider()
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: OPLMenuBarStyle.statusDotSize, height: OPLMenuBarStyle.statusDotSize)
                    Text("Flow 待拍板 \(host.flowNeedsActionCount) 项 · 阻塞 \(host.flowBlockedCount) 项")
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button("打开看板") {
                        onSendAction(FleetBridgeActionCommand(targetSlot: .host, action: "open_flow_dashboard"))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(.horizontal, OPLMenuBarStyle.sectionPadding)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.1))
            }

            if state.availableTabs.count >= 2 {
                Divider()
                HStack(spacing: 0) {
                    let tabs = state.availableTabs
                    ForEach(tabs.indices, id: \.self) { index in
                        let tab = tabs[index]
                        tabButton(tab)
                        if index + 1 < tabs.count {
                            let showDivider = tab != effectiveTab && tabs[index + 1] != effectiveTab
                            Rectangle()
                                .fill(Color.primary.opacity(showDivider ? 0.18 : 0))
                                .frame(width: 1 / displayScale, height: 12)
                                .frame(width: 4)
                                .accessibilityHidden(true)
                                .allowsHitTesting(false)
                        }
                    }
                }
                .padding(3)
                .background(.quaternary, in: Capsule())
                .accessibilityLabel("舰桥模块")
                .padding(.horizontal, OPLMenuBarStyle.sectionPadding)
                .padding(.vertical, 10)
            }

            Divider()

            adaptiveTabContainer

            Divider()

            footerSection
        }
        .oplMenuBarSurface(width: 400)
    }

    private func tabButton(_ tab: FleetBridgeTab) -> some View {
        let selected = effectiveTab == tab
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { selectedTab = tab }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: tab.systemImage)
                Text(tab.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if tab == .fleet && (state.hostPayload?.totalActiveTasks ?? 0) > 0 {
                    Circle().fill(Color.orange).frame(width: 5, height: 5)
                        .accessibilityLabel("有活跃任务")
                }
            }
            .font(.caption.weight(selected ? .semibold : .medium))
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 27)
            .background {
                if selected {
                    Capsule().fill(.background)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var adaptiveTabContainer: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                measuredActiveTabBody
                    .id("bridge-tab-body")
            }
            .frame(height: layoutState.measuredTabHeight > 0
                ? min(layoutState.measuredTabHeight, Self.maxScrollableBodyHeight)
                : Self.maxScrollableBodyHeight)
            .onChange(of: effectiveTab) { _ in proxy.scrollTo("bridge-tab-body", anchor: .top) }
        }
    }

    private var measuredActiveTabBody: some View {
        activeTabBody
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: BridgeTabHeightKey.self, value: proxy.size.height)
                }
            )
            .onPreferenceChange(BridgeTabHeightKey.self) { newHeight in
                if newHeight > 0, abs(layoutState.measuredTabHeight - newHeight) > 1.0 {
                    layoutState.measuredTabHeight = newHeight
                }
            }
    }

    @ViewBuilder
    private var activeTabBody: some View {
        switch effectiveTab {
        case .fuel:
            FleetFuelPulseTabView(
                agent: state.agentPayload,
                gateway: state.gatewayPayload,
                onSendAction: onSendAction
            )
        case .link:
            FleetLinkWorkbenchTabView(
                link: state.linkPayload,
                onSendAction: onSendAction
            )
        case .fleet:
            FleetDispatchTabView(
                host: state.hostPayload,
                onSendAction: onSendAction
            )
        }
    }

    private var headerSection: some View {
        let title = state.isUnifiedBridgeMode ? "OPL Fleet Bridge" : appName
        let subtitle = buildHeaderSubtitle()
        let dotColor: Color = state.hasAttentionWarning ? .orange : .green

        return OPLMenuBarHeader(
            title: title,
            subtitle: subtitle,
            systemImage: state.statusSymbolName,
            statusColor: dotColor
        ) {
            HStack(spacing: 6) {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                }
                .buttonStyle(.borderless)
                .help("立即刷新全部状态")
            }
        }
    }

    private func buildHeaderSubtitle() -> String {
        var parts: [String] = []
        if let agent = state.agentPayload {
            parts.append("本机 \(FleetBridgeElection.compactThroughputText(agent.tokensPerSecond))")
        }
        if let link = state.linkPayload, link.remoteEnabled {
            if link.connectedDevices > 0 {
                parts.append("手机在线 \(link.connectedDevices) 台")
            } else if link.relayStatus == "ready" {
                parts.append("远控待命")
            }
        }
        if let host = state.hostPayload {
            if !host.daemonAlive {
                return "宿主守护服务未运行"
            }
            if !host.nodes.isEmpty {
                parts.append("\(host.onlineNodeCount)/\(host.nodes.count) 机在线")
            }
            if host.totalActiveTasks > 0 {
                parts.append("\(host.totalActiveTasks) 个运行中任务")
            }
        }
        return parts.isEmpty ? "舰队就绪 · 实时感知已开启" : parts.joined(separator: " · ")
    }

    private var footerSection: some View {
        OPLMenuBarFooter(
            updater: updater,
            appName: appName,
            versionLabel: versionLabel,
            onQuit: onQuit
        ) {
            HStack(spacing: 8) {
                Button("Flow 看板") {
                    onSendAction(FleetBridgeActionCommand(targetSlot: .host, action: "open_flow_dashboard"))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button("网关面板") {
                    onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "open_gateway_window"))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        } moreMenu: {
            if let onSelectStripMode {
                Menu("顶栏状态显示") {
                    ForEach(FleetBridgeStripMode.allCases) { mode in
                        Button {
                            onSelectStripMode(mode)
                        } label: {
                            HStack {
                                Text(mode.menuTitle)
                                if state.stripMode == mode {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Divider()
            }
            Toggle(
                "合并舰队组件为单状态栏图标",
                isOn: Binding(
                    get: { state.cooperationEnabled },
                    set: { onToggleCooperation($0) }
                )
            )
            Toggle(
                "任务投递与唤醒消息通知",
                isOn: Binding(
                    get: { notificationsEnabled },
                    set: { onToggleNotifications($0) }
                )
            )
            Divider()
            extraDiagnostics
        }
    }
}

// MARK: - Tab 1: Local Machine Pulse, Dual-Track Fuel & OPL Gateway (100% Unified with OPL Fleet Agent)

public struct FleetFuelPulseTabView: View {
    @MainActor
    private final class ViewState: ObservableObject {
        @Published var isFuelExpanded = true
        @Published var isGatewayExpanded = false
        @Published var isSourcesExpanded = false
        @Published var isCockpitExpanded = false
        @Published var showGatewayLoginForm = false
        @Published var gatewayEmail = ""
        @Published var gatewayPassword = ""
        @Published var gatewayCustomBaseURL = ""
        @Published var showGatewayAdvancedURL = false
        @Published var manualCockpitURLDraft = ""
        @Published var didInitGatewayDefault = false
        @Published var optimisticWindow: String?
    }

    public let agent: FleetAgentSlotPayload?
    public let gateway: FleetGatewaySlotPayload?
    public let onSendAction: (FleetBridgeActionCommand) -> Void
    @StateObject private var ui = ViewState()

    public init(
        agent: FleetAgentSlotPayload?,
        gateway: FleetGatewaySlotPayload?,
        onSendAction: @escaping (FleetBridgeActionCommand) -> Void
    ) {
        self.agent = agent
        self.gateway = gateway
        self.onSendAction = onSendAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            localThroughputHero

            if let providers = agent?.providers, !providers.isEmpty {
                Divider()
                dualTrackFuelCollapsible(providers)
            }

            Divider()
            gatewayCollapsibleSection

            if let agent, !agent.sources.isEmpty {
                Divider()
                sourcesCollapsibleSection(agent)
            }

            if let cockpit = agent?.cockpit {
                Divider()
                cockpitCollapsibleSection(cockpit)
            }
        }
        .onChange(of: agent?.windowLabel) { newWindow in
            if ui.optimisticWindow == newWindow { ui.optimisticWindow = nil }
        }
        .task(id: ui.optimisticWindow) {
            guard let window = ui.optimisticWindow else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled && ui.optimisticWindow == window { ui.optimisticWindow = nil }
        }
        .onAppear {
            if !ui.didInitGatewayDefault {
                ui.didInitGatewayDefault = true
                if gateway?.signedIn != true || (gateway?.pendingModelDiffCount ?? 0) > 0 {
                    ui.isGatewayExpanded = true
                }
            }
        }
    }

    // 1. Hero Section: Exact same visual grammar as OPL Fleet Agent MonitorPanel
    @ViewBuilder
    private var localThroughputHero: some View {
        if let agent {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    let windows = agent.availableWindows.isEmpty ? ["1m", "5m", "30m", "1h"] : agent.availableWindows
                    Picker(
                        "统计窗口",
                        selection: Binding(
                            get: { ui.optimisticWindow ?? agent.windowLabel },
                            set: { newWindow in
                                ui.optimisticWindow = newWindow
                                onSendAction(
                                    FleetBridgeActionCommand(
                                        targetSlot: .agent,
                                        action: "set_metric_window",
                                        arguments: ["window": newWindow]
                                    )
                                )
                            }
                        )
                    ) {
                        ForEach(windows, id: \.self) { win in
                            Text(["1m": "1 分钟", "5m": "5 分钟", "30m": "30 分钟", "1h": "1 小时"][win] ?? win).tag(win)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    Menu {
                        ForEach([5, 15, 30, 60], id: \.self) { sec in
                            Button {
                                onSendAction(
                                    FleetBridgeActionCommand(
                                        targetSlot: .agent,
                                        action: "set_refresh_cadence",
                                        arguments: ["seconds": "\(sec)"]
                                    )
                                )
                            } label: {
                                HStack {
                                    Text(sec == 60 ? "每 1 分钟刷新" : "每 \(sec) 秒刷新")
                                    if agent.refreshCadenceSeconds == sec {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("打开 Codex 会话目录") {
                            onSendAction(FleetBridgeActionCommand(targetSlot: .agent, action: "open_codex_sessions"))
                        }
                        Button("打开 Antigravity 会话目录") {
                            onSendAction(FleetBridgeActionCommand(targetSlot: .agent, action: "open_agy_sessions"))
                        }
                        Divider()
                        Button(agent.launchAtLoginEnabled ? "✓ 登录时自动启动 Agent" : "登录时自动启动 Agent") {
                            onSendAction(
                                FleetBridgeActionCommand(
                                    targetSlot: .agent,
                                    action: "set_launch_at_login",
                                    arguments: ["enabled": agent.launchAtLoginEnabled ? "false" : "true"]
                                )
                            )
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "clock.arrow.circlepath")
                            Text("\(agent.refreshCadenceSeconds)s")
                                .monospacedDigit()
                        }
                        .font(.caption)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("采样刷新间隔与会话目录快捷入口")
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(detailedRateText(agent.tokensPerSecond))
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .layoutPriority(1)
                    Text("token/s")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 12)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(String(format: "%.1f", agent.requestsPerMinute))
                            .font(.headline.weight(.semibold).monospacedDigit())
                        Text("请求/分钟")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                let rates: [(title: String, value: Double, color: Color)] = [
                    ("输入", max(0, agent.inputTokensPerSecond - agent.cachedInputTokensPerSecond), .blue),
                    ("缓存", agent.cachedInputTokensPerSecond, .teal),
                    ("输出", agent.outputTokensPerSecond, .indigo),
                    ("推理", agent.reasoningTokensPerSecond, .purple),
                ]
                let total = rates.reduce(0) { $0 + max(0, $1.value) }
                VStack(spacing: 7) {
                    GeometryReader { geometry in
                        HStack(spacing: 0) {
                            if total > 0 {
                                ForEach(rates.indices, id: \.self) { index in
                                    rates[index].color
                                        .frame(width: geometry.size.width * max(0, rates[index].value) / total)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.quaternary)
                        .clipShape(Capsule())
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                    HStack(spacing: 0) {
                        ForEach(rates.indices, id: \.self) { index in
                            let rate = rates[index]
                            rateBarColumn(title: rate.title, value: rate.value, color: rate.color)
                        }
                    }
                }

                HStack(spacing: 16) {
                    Label("\(agent.activeSessions) 个活跃会话", systemImage: "rectangle.stack")
                    Spacer()
                    Text(String(format: "缓存占比 %.0f%%", agent.cacheRatio * 100))
                        .monospacedDigit()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .padding(OPLMenuBarStyle.sectionPadding)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "waveform.path.ecg")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32, height: 32)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("本机脉搏采集未运行")
                        .font(.subheadline.weight(.semibold))
                    Text("启动 OPL Fleet Agent 实时统计 Token/s 与配额。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("启动采集") {
                    onSendAction(FleetBridgeActionCommand(targetSlot: .agent, action: "launch_agent_app"))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(OPLMenuBarStyle.sectionPadding)
        }
    }

    private func rateBarColumn(title: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
            Text(detailedRateText(value))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // 2. Collapsible Section: Dual-Track Fuel Quotas
    private func dualTrackFuelCollapsible(_ providers: [ProviderFuelItem]) -> some View {
        let sorted = ProviderFuelItem.displayOrder(providers)
        return OPLMenuBarCollapsibleSection(
            title: "配额与双轨燃料",
            systemImage: "gauge.with.dots.needle.67percent",
            summary: fuelSectionSummary(sorted),
            isExpanded: $ui.isFuelExpanded
        ) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(sorted) { provider in
                    providerCard(provider)
                }
            }
        }
    }

    private func fuelSectionSummary(_ providers: [ProviderFuelItem]) -> String {
        let withWindows = providers.filter { $0.primaryWindow != nil || $0.secondaryWindow != nil }
        if let gw = gateway, let bal = gw.formattedBalance {
            if !withWindows.isEmpty {
                return "Gateway \(bal) · \(withWindows.count) 项订阅"
            }
            return "Gateway \(bal)"
        }
        if let sub = withWindows.first,
           let win = sub.primaryWindow ?? sub.secondaryWindow
        {
            return "\(sub.displayName) 剩余 \(Int(round(win.remainingPercent)))%"
        }
        return "\(providers.count) 项工具"
    }

    private func providerCard(_ provider: ProviderFuelItem) -> some View {
        let matchedGroup = provider.gatewayGroupSlug.flatMap { slug in
            gateway?.groupQuotas.first { $0.groupSlug.lowercased() == slug.lowercased() }
        }
        let windows = [provider.primaryWindow, provider.secondaryWindow].compactMap { $0 }
        let active = provider.isActive
        let gatewayBilled = provider.billingMode == .oplGatewayAPIKey
        let detail = gatewayBilled
            ? (matchedGroup.map { "\($0.displayName) · \($0.maskedKey)" } ?? provider.accountOrEndpointLabel ?? "OPL Gateway")
            : (provider.accountOrEndpointLabel ?? provider.billingMode.badgeTitle)
        let usage: String? = {
            if let rate = provider.tokensPerSecond, rate > 0 { return "\(detailedRateText(rate)) t/s" }
            if gatewayBilled, let used = matchedGroup?.usedQuotaUSD { return "已用 \(FleetBridgeDisplayFormat.money(used))" }
            if provider.backupSubscriptionAvailable && windows.isEmpty { return "订阅兜底" }
            return active ? "\(provider.activeSessions) 个会话" : nil
        }()

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(active ? Color.green : Color.secondary.opacity(0.45))
                    .frame(width: 6, height: 6)
                Text(provider.displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(detail)
                Spacer(minLength: 0)
                if let usage {
                    Text(usage)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
            }
            ForEach(windows.indices, id: \.self) { index in
                windowGaugeRow(windows[index])
            }
            if gatewayBilled, let group = matchedGroup, !group.unlimited, let remaining = group.remainingQuotaUSD {
                let total = remaining + (group.usedQuotaUSD ?? 0)
                HStack {
                    Text("密钥余量")
                    Spacer()
                    Text(FleetBridgeDisplayFormat.money(remaining)).monospacedDigit()
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if let used = group.usedQuotaUSD, used >= 0, total > 0 {
                    let percent = min(100, max(0, remaining / total * 100))
                    Text("剩余 \(Int(percent.rounded()))%").font(.caption2.monospacedDigit())
                    ProgressView(value: percent, total: 100).controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
    }

    private func windowGaugeRow(_ gauge: FuelWindowGauge) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(gauge.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("剩余 \(Int(round(gauge.remainingPercent)))%")
                    .font(.caption2.weight(.medium).monospacedDigit())
                if let hint = gauge.resetHint, !hint.isEmpty {
                    Text("· \(hint)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            ProgressView(value: gauge.remainingPercent, total: 100)
                .controlSize(.small)
                .tint(gauge.remainingPercent < 15 ? .red : (gauge.remainingPercent < 35 ? .orange : .accentColor))
        }
    }

    // 3. Collapsible Section: OPL Gateway Account, Inline Login & CLI Routing
    private var gatewayCollapsibleSection: some View {
        let signedIn = gateway?.signedIn == true
        let summary: String = {
            if let gateway, gateway.signedIn {
                return "\(gateway.groupQuotas.count) 组密钥"
            }
            return "未登录"
        }()

        return OPLMenuBarCollapsibleSection(
            title: "OPL Gateway 模型网关",
            systemImage: "key.radiowaves.forward",
            summary: summary,
            statusColor: signedIn ? .green : .orange,
            isExpanded: $ui.isGatewayExpanded
        ) {
            if let gateway, gateway.signedIn {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        if let email = gateway.accountEmailMasked {
                            Text(email)
                                .font(.caption.weight(.medium))
                        }
                        if let todayCost = gateway.todayCost {
                            Text("· 今日 \(FleetBridgeDisplayFormat.money(todayCost, currency: gateway.balanceCurrency))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if let todayTokens = gateway.todayTokens {
                            Text("· \(FleetBridgeDisplayFormat.tokens(todayTokens))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu {
                            Button("刷新账户余额与分组密钥") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "refresh_gateway"))
                            }
                            Button("探测并刷新模型白名单") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "probe_models"))
                            }
                            Button("一键同步已安装 CLI") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "sync_all_agents"))
                            }
                            Divider()
                            Button("打开完整网关面板…") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "open_gateway_window"))
                            }
                            Button("退出 OPL Gateway 账号", role: .destructive) {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "sign_out"))
                            }
                        } label: {
                            Label("管理", systemImage: "ellipsis.circle")
                                .font(.caption)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    if let err = gateway.lastError, !err.isEmpty {
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    } else if gateway.pendingModelDiffCount > 0 {
                        HStack {
                            Text("检测到 \(gateway.pendingModelDiffCount) 项模型白名单更新")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("立即同步") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "sync_model_changes"))
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                    }

                    if !gateway.agentTargets.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(GatewayAgentRoutingItem.displayOrder(gateway.agentTargets)) { target in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(target.installed ? (target.gatewayActive ? Color.green : Color.orange) : Color.secondary.opacity(0.4))
                                        .frame(width: 6, height: 6)
                                    Text(target.displayName)
                                        .font(.caption)
                                    Spacer()
                                    Text(target.routingBadgeTitle)
                                        .font(.caption2)
                                        .foregroundStyle(target.gatewayActive && target.installed ? Color.accentColor : .secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.quaternary, in: Capsule())
                                    if target.installed {
                                        Toggle(
                                            target.displayName,
                                            isOn: Binding(
                                                get: { target.gatewayActive },
                                                set: { enableGateway in
                                                    onSendAction(
                                                        FleetBridgeActionCommand(
                                                            targetSlot: .gateway,
                                                            action: "set_agent_routing",
                                                            arguments: [
                                                                "target": target.targetId,
                                                                "enabled": enableGateway ? "true" : "false",
                                                            ]
                                                        )
                                                    )
                                                }
                                            )
                                        )
                                        .labelsHidden()
                                        .toggleStyle(.switch)
                                        .controlSize(.mini)
                                        .disabled(gateway.isBusy)
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("登录后自动认领分组 API Key、联动余额并分发至本机 CLI。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let err = gateway?.lastError, !err.isEmpty {
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }

                    if ui.showGatewayLoginForm {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("OPL Gateway 邮箱", text: $ui.gatewayEmail)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                            SecureField("密码", text: $ui.gatewayPassword)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .onSubmit { submitGatewaySignIn() }

                            if ui.showGatewayAdvancedURL {
                                TextField("可选自定义网关地址（留空默认）", text: $ui.gatewayCustomBaseURL)
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)
                                    .font(.caption.monospaced())
                            }

                            HStack(spacing: 6) {
                                Button(gateway?.isBusy == true ? "登录中…" : "登录并同步密钥") {
                                    submitGatewaySignIn()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(
                                    ui.gatewayEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        || ui.gatewayPassword.isEmpty
                                        || gateway?.isBusy == true
                                )

                                Button(ui.showGatewayAdvancedURL ? "收起地址" : "自定义地址") {
                                    ui.showGatewayAdvancedURL.toggle()
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.small)

                                Spacer()

                                Button("取消") {
                                    ui.showGatewayLoginForm = false
                                    ui.gatewayPassword = ""
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.small)
                            }
                        }
                    } else {
                        HStack(spacing: 8) {
                            Button("账号密码登录") {
                                ui.showGatewayLoginForm = true
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Button("打开网关面板…") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "open_gateway_window"))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    private func submitGatewaySignIn() {
        let trimmedEmail = ui.gatewayEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !ui.gatewayPassword.isEmpty else { return }
        var args: [String: String] = [
            "email": trimmedEmail,
            "password": ui.gatewayPassword,
        ]
        let trimmedBase = ui.gatewayCustomBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBase.isEmpty {
            args["base_url"] = trimmedBase
        }
        onSendAction(FleetBridgeActionCommand(targetSlot: .gateway, action: "sign_in", arguments: args))
        ui.gatewayPassword = ""
        ui.showGatewayLoginForm = false
    }

    // 4. Collapsible Section: Local Telemetry Sources (Codex / Antigravity)
    private func sourcesCollapsibleSection(_ agent: FleetAgentSlotPayload) -> some View {
        let enabledNames = agent.sources.filter(\.enabled).map(\.displayName)
        let summary = enabledNames.isEmpty ? "全部停用" : enabledNames.joined(separator: " + ")

        return OPLMenuBarCollapsibleSection(
            title: "本机数据源",
            systemImage: "square.stack.3d.up",
            summary: summary,
            isExpanded: $ui.isSourcesExpanded
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(agent.sources) { source in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(!source.enabled ? Color.secondary.opacity(0.45) : (source.ready ? Color.green : Color.orange))
                            .frame(width: 7, height: 7)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.displayName)
                                .font(.subheadline.weight(.medium))
                            Text(source.statusLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Text(source.enabled ? "\(detailedRateText(source.tokensPerSecond)) t/s" : "已关闭")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(source.enabled && source.ready ? .primary : .secondary)

                        Toggle(
                            source.displayName,
                            isOn: Binding(
                                get: { source.enabled },
                                set: { isOn in
                                    onSendAction(
                                        FleetBridgeActionCommand(
                                            targetSlot: .agent,
                                            action: "set_source_enabled",
                                            arguments: [
                                                "source": source.sourceId,
                                                "enabled": isOn ? "true" : "false",
                                            ]
                                        )
                                    )
                                }
                            )
                        )
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // 5. Collapsible Section: OPL Fleet Cockpit
    private func cockpitCollapsibleSection(_ cockpit: AgentCockpitSettingsItem) -> some View {
        let dotColor: Color = cockpit.isLive ? .green : (cockpit.hasError ? .red : .secondary)

        return OPLMenuBarCollapsibleSection(
            title: "Fleet Cockpit 座舱",
            systemImage: "display.2",
            summary: cockpit.statusLabel,
            statusColor: dotColor,
            isExpanded: $ui.isCockpitExpanded
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Toggle(
                        "发送聚合指标",
                        isOn: Binding(
                            get: { cockpit.enabled },
                            set: { isOn in
                                onSendAction(
                                    FleetBridgeActionCommand(
                                        targetSlot: .agent,
                                        action: "set_ambient_enabled",
                                        arguments: ["enabled": isOn ? "true" : "false"]
                                    )
                                )
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)

                    Spacer()

                    Toggle(
                        "自动发现",
                        isOn: Binding(
                            get: { cockpit.autoDiscover },
                            set: { isOn in
                                onSendAction(
                                    FleetBridgeActionCommand(
                                        targetSlot: .agent,
                                        action: "set_ambient_autodiscover",
                                        arguments: ["enabled": isOn ? "true" : "false"]
                                    )
                                )
                            }
                        )
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!cockpit.enabled)

                    Button {
                        onSendAction(FleetBridgeActionCommand(targetSlot: .agent, action: "rediscover_ambient"))
                    } label: {
                        Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!cockpit.enabled || !cockpit.autoDiscover)
                    .help("重新发现局域网 OPL Fleet Cockpit")
                }

                if cockpit.enabled && !cockpit.autoDiscover {
                    HStack(spacing: 6) {
                        TextField("座舱地址（如 192.168.1.20）", text: $ui.manualCockpitURLDraft)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .font(.caption.monospaced())
                            .onAppear {
                                if ui.manualCockpitURLDraft.isEmpty {
                                    ui.manualCockpitURLDraft = cockpit.manualURL
                                }
                            }
                        Button("应用") {
                            onSendAction(
                                FleetBridgeActionCommand(
                                    targetSlot: .agent,
                                    action: "set_ambient_manual_url",
                                    arguments: ["url": ui.manualCockpitURLDraft]
                                )
                            )
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else if let ep = cockpit.endpointDisplay, !ep.isEmpty {
                    Text(ep)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if cockpit.needsPairingApproval {
                    Button {
                        onSendAction(FleetBridgeActionCommand(targetSlot: .agent, action: "open_ambient_pairing"))
                    } label: {
                        Label("打开座舱配对批准页", systemImage: "checkmark.shield")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if !cockpit.petOptions.isEmpty {
                    HStack {
                        Label("宠物", systemImage: "bird")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker(
                            "宠物",
                            selection: Binding(
                                get: { cockpit.petValue },
                                set: { petVal in
                                    onSendAction(
                                        FleetBridgeActionCommand(
                                            targetSlot: .agent,
                                            action: "set_ambient_pet",
                                            arguments: ["pet": petVal]
                                        )
                                    )
                                }
                            )
                        ) {
                            ForEach(cockpit.petOptions) { opt in
                                Text(opt.label).tag(opt.value)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.small)
                    }
                    .disabled(!cockpit.enabled)
                }

                if !cockpit.machineId.isEmpty {
                    HStack(spacing: 8) {
                        Label("节点 ID", systemImage: "tag")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(cockpit.machineId)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if cockpit.canResetMachineId {
                            Button("同步") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .agent, action: "reset_ambient_machine_id"))
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
    }

    private func detailedRateText(_ v: Double) -> String {
        if v >= 1_000 { return String(format: "%.1fk", v / 1_000.0) }
        if v >= 100 { return String(format: "%.0f", v) }
        return String(format: "%.1f", v)
    }
}

// MARK: - Tab 2: OPL Fleet Link (Collapsible Sections + Inline QR Pairing & Workbench)

public struct FleetLinkWorkbenchTabView: View {
    @MainActor
    private final class ViewState: ObservableObject {
        @Published var isHarnessesExpanded = true
        @Published var isDevicesExpanded = false
        @Published var isAccountExpanded = false
        @Published var isWorkbenchExpanded = false
        @Published var showAccountSignInForm = false
        @Published var emailInput = ""
        @Published var passwordInput = ""
        @Published var totpInput = ""
        @Published var copiedPairing = false
        @Published var didInitDefaults = false
    }

    public let link: FleetLinkSlotPayload?
    public let onSendAction: (FleetBridgeActionCommand) -> Void
    @StateObject private var ui = ViewState()

    public init(
        link: FleetLinkSlotPayload?,
        onSendAction: @escaping (FleetBridgeActionCommand) -> Void
    ) {
        self.link = link
        self.onSendAction = onSendAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let link {
                remoteHeroSection(link)

                if let err = link.lastError, !err.isEmpty {
                    Divider()
                    OPLMenuBarErrorBanner(message: err, tint: .orange)
                }

                Divider()
                harnessesCollapsibleSection(link)

                Divider()
                devicesCollapsibleSection(link)

                Divider()
                accountCollapsibleSection(link)

                Divider()
                oplWorkbenchCollapsibleSection(link)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "iphone.and.arrow.forward")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 32, height: 32)
                        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("OPL Fleet Link 尚未运行")
                            .font(.subheadline.weight(.semibold))
                        Text("启动电脑端远控宿主后，手机 OPL Link 即可端到端加密连接。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("启动远控") {
                        onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "launch_link_app"))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(OPLMenuBarStyle.sectionPadding)
            }
        }
        .onAppear {
            if !ui.didInitDefaults, let link {
                ui.didInitDefaults = true
                ui.isDevicesExpanded = link.connectedDevices > 0
                ui.isAccountExpanded = !link.accountSignedIn
                ui.isWorkbenchExpanded = link.oplAppRunningCount > 0
            }
        }
    }

    // 1. Hero Card: Master Switch + 1-Click QR Code Pairing
    private func remoteHeroSection(_ link: FleetLinkSlotPayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(link.computerName ?? "当前电脑")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("Fleet Link")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                    HStack(spacing: 6) {
                        Circle()
                            .fill(relayDotColor(link))
                            .frame(width: OPLMenuBarStyle.statusDotSize, height: OPLMenuBarStyle.statusDotSize)
                        Text(relayHumanText(link))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Toggle(
                    "开启手机远程访问",
                    isOn: Binding(
                        get: { link.remoteEnabled },
                        set: { enabled in
                            onSendAction(
                                FleetBridgeActionCommand(
                                    targetSlot: .link,
                                    action: "set_remote_enabled",
                                    arguments: ["enabled": enabled ? "true" : "false"]
                                )
                            )
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(link.isMutating)
            }

            if let pairing = link.activePairing {
                inlineQRCodeCard(pairing)
            } else {
                HStack(spacing: 8) {
                    Button {
                        ui.copiedPairing = false
                        onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "create_pairing"))
                    } label: {
                        Label("生成手机配对二维码", systemImage: "qrcode")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!link.remoteEnabled || link.relayStatus != "ready" || link.isMutating)

                    if link.remoteEnabled && link.relayStatus != "ready" {
                        Button("重连中继") {
                            onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "reconnect_remote"))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
        .padding(OPLMenuBarStyle.sectionPadding)
    }

    private func inlineQRCodeCard(_ pairing: LinkPairingSnapshot) -> some View {
        TimelineView(.periodic(from: .now, by: 1.0)) { context in
            let remaining = pairing.secondsRemaining(now: context.date)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("用手机 OPL Link 扫码直连", systemImage: "qrcode")
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Text(remaining > 0 ? "\(remaining)s" : "已过期")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(remaining > 15 ? Color.secondary : Color.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }

                HStack(alignment: .center, spacing: 12) {
                    if let qrImage = Self.makeQRCodeImage(for: pairing.pairingURL) {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 100, height: 100)
                            .padding(6)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        if let fp = pairing.hostFingerprint, !fp.isEmpty {
                            Text("核对本机公钥指纹")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(fp)
                                .font(.system(.caption, design: .monospaced).weight(.semibold))
                                .textSelection(.enabled)
                        }
                        Text("单次有效，扫码后建立端到端加密通道。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            Button(ui.copiedPairing ? "已复制" : "复制链接") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(pairing.pairingURL, forType: .string)
                                ui.copiedPairing = true
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)

                            Button("刷新") {
                                ui.copiedPairing = false
                                onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "create_pairing"))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)

                            Button("收起") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "clear_pairing"))
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.mini)
                        }
                    }
                }
            }
            .padding(10)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
    }

    // 2. Collapsible Section: Local Harnesses
    private func harnessesCollapsibleSection(_ link: FleetLinkSlotPayload) -> some View {
        OPLMenuBarCollapsibleSection(
            title: "可远控本机工具",
            systemImage: "cpu",
            summary: "\(link.onlineHarnesses) 个在线",
            statusColor: link.onlineHarnesses > 0 ? .green : .secondary,
            isExpanded: $ui.isHarnessesExpanded
        ) {
            if !link.harnesses.isEmpty {
                VStack(spacing: 4) {
                    ForEach(LinkHarnessItem.displayOrder(link.harnesses)) { item in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(item.online ? Color.green : (item.isEnabled ? Color.orange : Color.secondary))
                                .frame(width: 6, height: 6)
                            Text(item.name)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .layoutPriority(1)
                            Spacer(minLength: 4)
                            Text(item.isReadOnly ? "\(item.statusLabel) · 只读" : item.statusLabel)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Toggle(
                                item.name,
                                isOn: Binding(
                                    get: { item.isEnabled },
                                    set: { enabled in
                                        onSendAction(
                                            FleetBridgeActionCommand(
                                                targetSlot: .link,
                                                action: "set_harnesses_enabled",
                                                arguments: [
                                                    "ids": item.harnessIds.joined(separator: ","),
                                                    "enabled": enabled ? "true" : "false",
                                                ]
                                            )
                                        )
                                    }
                                )
                            )
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .disabled(link.isMutating)
                        }
                    }
                }
            } else {
                Text("已启用 \(link.onlineHarnesses) 个本地 Harness。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // 3. Collapsible Section: Paired Mobile Devices
    private func devicesCollapsibleSection(_ link: FleetLinkSlotPayload) -> some View {
        let summary = link.pairedDevices > 0
            ? "在线 \(link.connectedDevices)/\(link.pairedDevices) 台"
            : "暂无设备"

        return OPLMenuBarCollapsibleSection(
            title: "已授权移动设备",
            systemImage: "iphone",
            summary: summary,
            statusColor: link.connectedDevices > 0 ? .green : .secondary,
            isExpanded: $ui.isDevicesExpanded
        ) {
            if link.devices.isEmpty {
                Text("当前暂无已配对手机 · 同账号登录自动发现，免登录可点击上方生成二维码扫码。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(link.devices) { dev in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(dev.isConnected ? Color.green : Color.secondary.opacity(0.5))
                                .frame(width: 6, height: 6)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(dev.deviceName)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                HStack(spacing: 4) {
                                    Text(dev.isConnected ? "当前在线" : "离线")
                                    if let seen = dev.lastSeenLabel, !seen.isEmpty {
                                        Text("· \(seen)")
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("移除") {
                                onSendAction(
                                    FleetBridgeActionCommand(
                                        targetSlot: .link,
                                        action: "revoke_device",
                                        arguments: ["device_id": dev.deviceId]
                                    )
                                )
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.mini)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                }
            }
        }
    }

    // 4. Collapsible Section: OPL Account Auto-Discovery
    private func accountCollapsibleSection(_ link: FleetLinkSlotPayload) -> some View {
        let summary = link.accountSignedIn ? (link.accountEmail ?? "已绑定") : "未绑定"

        return OPLMenuBarCollapsibleSection(
            title: "OPL 账号自动发现",
            systemImage: "person.crop.circle",
            summary: summary,
            statusColor: link.accountSignedIn ? .green : .orange,
            isExpanded: $ui.isAccountExpanded
        ) {
            if link.accountSignedIn && !ui.showAccountSignInForm {
                HStack(spacing: 8) {
                    Text("同账号登录手机 OPL Link 即可免扫码自动发现此电脑。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Button("在浏览器打开 OPL 账号中心") {
                            onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "open_gateway_portal"))
                        }
                        Button("更换账号（退出当前授权）", role: .destructive) {
                            onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "sign_out_account"))
                        }
                    } label: {
                        Label("账号", systemImage: "ellipsis.circle")
                            .font(.caption)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            } else if link.pending2FA {
                VStack(alignment: .leading, spacing: 6) {
                    Text("输入双重认证（2FA）6 位验证码")
                        .font(.caption.weight(.semibold))
                    TextField("6 位动态验证码", text: $ui.totpInput)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    HStack(spacing: 8) {
                        Button("验证并完成绑定") {
                            onSendAction(
                                FleetBridgeActionCommand(
                                    targetSlot: .link,
                                    action: "verify_2fa",
                                    arguments: ["code": ui.totpInput.trimmingCharacters(in: .whitespacesAndNewlines)]
                                )
                            )
                            ui.totpInput = ""
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(ui.totpInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || link.isMutating)

                        Button("取消") {
                            onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "cancel_sign_in"))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("绑定同一 OPL 账号后，手机无需扫码即可自动发现这台电脑。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if ui.showAccountSignInForm {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("OPL 账号邮箱", text: $ui.emailInput)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                            SecureField("密码", text: $ui.passwordInput)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .onSubmit { submitLinkSignIn() }
                            HStack(spacing: 6) {
                                Button("登录并绑定") {
                                    submitLinkSignIn()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(
                                    ui.emailInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                        || ui.passwordInput.isEmpty
                                        || link.isMutating
                                )
                                Spacer()
                                Button("取消") {
                                    ui.showAccountSignInForm = false
                                    ui.passwordInput = ""
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.small)
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            if link.oplCliAvailable {
                                Button("复用本机 OPL 账号") {
                                    onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "reuse_opl_account"))
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(link.isMutating)
                            }
                            Button("账号密码登录") {
                                ui.showAccountSignInForm = true
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button("账号中心") {
                                onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "open_gateway_portal"))
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    private func submitLinkSignIn() {
        let email = ui.emailInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty, !ui.passwordInput.isEmpty else { return }
        onSendAction(
            FleetBridgeActionCommand(
                targetSlot: .link,
                action: "sign_in_account",
                arguments: ["email": email, "password": ui.passwordInput]
            )
        )
        ui.passwordInput = ""
        ui.showAccountSignInForm = false
    }

    // 5. Collapsible Section: One Person Lab Desktop Workbench
    private func oplWorkbenchCollapsibleSection(_ link: FleetLinkSlotPayload) -> some View {
        let summary = link.oplAppConnected
            ? (link.oplAppRunningCount > 0 ? "运行中 (\(link.oplAppRunningCount))" : "在线")
            : "未启动"

        return OPLMenuBarCollapsibleSection(
            title: "One Person Lab 工作台",
            systemImage: "macwindow",
            summary: summary,
            statusColor: link.oplAppConnected ? .green : .secondary,
            isExpanded: $ui.isWorkbenchExpanded
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Button(link.oplAppConnected ? (link.oplAppWindowVisible ? "隐藏窗口" : "显示窗口") : "启动 OPL App") {
                        onSendAction(
                            FleetBridgeActionCommand(
                                targetSlot: .link,
                                action: link.oplAppConnected ? "toggle_opl_app_window" : "open_opl_app"
                            )
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("新建任务") {
                        onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "new_opl_task"))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    if link.oplAppConnected {
                        Button("运行状态") {
                            onSendAction(FleetBridgeActionCommand(targetSlot: .link, action: "open_opl_runtime"))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if !link.recentThreads.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("最近对话")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(link.recentThreads.prefix(5)) { thread in
                            Button {
                                onSendAction(
                                    FleetBridgeActionCommand(
                                        targetSlot: .link,
                                        action: "open_opl_thread",
                                        arguments: ["thread_id": thread.id]
                                    )
                                )
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: thread.isRunning ? "circle.dotted" : "bubble.left")
                                        .font(.caption2)
                                        .foregroundStyle(thread.isRunning ? Color.accentColor : .secondary)
                                    Text(thread.title)
                                        .font(.caption)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "arrow.up.forward")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func relayDotColor(_ link: FleetLinkSlotPayload) -> Color {
        guard link.remoteEnabled else { return .secondary }
        switch link.relayStatus {
        case "ready": return .green
        case "connecting", "reconnecting": return .orange
        case "account_required", "error": return .orange
        default: return .secondary
        }
    }

    private func relayHumanText(_ link: FleetLinkSlotPayload) -> String {
        guard link.remoteEnabled else { return "手机远程访问已暂停" }
        switch link.relayStatus {
        case "ready":
            return link.connectedDevices > 0
                ? "已连接 \(link.connectedDevices) 台手机 · 端到端加密"
                : "中继就绪 · 端到端加密直连优先"
        case "connecting", "reconnecting":
            return "正在连接远控中继…"
        case "account_required":
            return "请绑定账号或生成二维码连接手机"
        default:
            return "远控状态：\(link.relayStatus)"
        }
    }

    private static func makeQRCodeImage(for text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }
        let rep = NSCIImageRep(ciImage: outputImage.transformed(by: CGAffineTransform(scaleX: 6, y: 6)))
        let nsImage = NSImage(size: rep.size)
        nsImage.addRepresentation(rep)
        return nsImage
    }
}

// MARK: - Tab 3: Multi-Machine Fleet (100% OPLMenuBarCollapsibleSection + Priority Sorting & Visual Dispatch Anchors)

public struct FleetDispatchTabView: View {
    @MainActor
    private final class ViewState: ObservableObject {
        @Published var isOnlineNodesExpanded = true
        @Published var isInactiveNodesExpanded = false
        @Published var isDispatchesExpanded = true
        @Published var showProbeDispatches = false
    }

    public let host: FleetHostSlotPayload?
    public let onSendAction: (FleetBridgeActionCommand) -> Void
    @StateObject private var ui = ViewState()

    public init(
        host: FleetHostSlotPayload?,
        onSendAction: @escaping (FleetBridgeActionCommand) -> Void
    ) {
        self.host = host
        self.onSendAction = onSendAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let host {
                onlineNodesCollapsible(host)

                let inactiveNodes = host.sortedInactiveNodes
                if !inactiveNodes.isEmpty {
                    Divider()
                    inactiveNodesCollapsible(inactiveNodes)
                }

                Divider()
                dispatchesCollapsible(host)
            } else {
                Text("正在连接 OPL Fleet Host 宿主守护服务…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(OPLMenuBarStyle.sectionPadding)
            }
        }
    }

    // 1. Collapsible Section: Online Machines (Local First -> Leased -> Priority DESC)
    private func onlineNodesCollapsible(_ host: FleetHostSlotPayload) -> some View {
        let onlineNodes = host.sortedOnlineNodes
        return OPLMenuBarCollapsibleSection(
            title: "在线算力机器",
            systemImage: "server.rack",
            summary: "\(onlineNodes.count)/\(host.nodes.count) 台在线",
            statusColor: onlineNodes.isEmpty ? .orange : .green,
            isExpanded: $ui.isOnlineNodesExpanded
        ) {
            if onlineNodes.isEmpty {
                Text("当前暂无在线机器，可在下方展开唤醒休眠节点。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(onlineNodes) { node in
                        nodeRow(node)
                    }
                }
            }
        }
    }

    // 2. Collapsible Section: Unified Sleeping & Offline Machines
    private func inactiveNodesCollapsible(_ inactiveNodes: [FleetBridgeNodeItem]) -> some View {
        let wakeCount = inactiveNodes.filter { $0.liveState == .sleepingWakeable || $0.wakeCapable }.count
        let offlineCount = max(0, inactiveNodes.count - wakeCount)
        let summaryText: String = {
            if wakeCount > 0 && offlineCount > 0 {
                return "\(wakeCount) 可唤醒 · \(offlineCount) 离线"
            } else if wakeCount > 0 {
                return "\(wakeCount) 台可唤醒"
            }
            return "\(offlineCount) 台离线"
        }()

        return OPLMenuBarCollapsibleSection(
            title: "休眠与离线机器",
            systemImage: "moon.zzz",
            summary: summaryText,
            statusColor: wakeCount > 0 ? .orange : .secondary,
            isExpanded: $ui.isInactiveNodesExpanded
        ) {
            VStack(spacing: 6) {
                ForEach(inactiveNodes) { node in
                    nodeRow(node)
                }
            }
        }
    }

    private func nodeRow(_ node: FleetBridgeNodeItem) -> some View {
        HStack(spacing: 8) {
            let tint = nodeDotColor(node.liveState)
            Image(systemName: node.deviceSymbolName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 29, height: 29)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(tint)
                        .frame(width: 6, height: 6)
                        .padding(2)
                }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(node.displayName)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)

                    if node.isController {
                        Text("主控")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.indigo)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.indigo.opacity(0.14), in: Capsule())
                    }

                    if node.isLocal {
                        Text("本机")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    } else if let site = node.humanSiteLabel {
                        Text(site)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }


                }

                HStack(spacing: 4) {
                    Text(node.liveState == .readyLan ? "局域网直连" : node.liveState == .readyTailscale ? "异地组网" : node.liveState.label)
                    if let leaseOwner = node.activeLeaseOwner, !leaseOwner.isEmpty {
                        Text("· 租约 \(leaseOwner)")
                            .foregroundStyle(Color.accentColor)
                    } else if let hw = node.humanHardwareSummary {
                        Text("· \(hw)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            if !node.isLocal {
                if node.liveState == .sleepingWakeable || (!node.liveState.isOnline && node.wakeCapable) {
                    Button("唤醒") {
                        onSendAction(
                            FleetBridgeActionCommand(
                                targetSlot: .host,
                                action: "wake_node",
                                arguments: ["node_id": node.nodeId]
                            )
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                } else if node.liveState.isOnline && node.liveState != .leased && node.sleepCapable {
                    Button("休眠") {
                        onSendAction(
                            FleetBridgeActionCommand(
                                targetSlot: .host,
                                action: "sleep_node",
                                arguments: ["node_id": node.nodeId]
                            )
                        )
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
        .padding(.vertical, 3)
    }

    // 3. Collapsible Section: Visually Anchored Task Dispatches (Running Pinned First!)
    private func dispatchesCollapsible(_ host: FleetHostSlotPayload) -> some View {
        let ordered = host.sortedDispatches
        let primaryItems = ordered.filter { !$0.isRoutineConnectivityProbe }
        let probeItems = ordered.filter(\.isRoutineConnectivityProbe)
        let summaryText = host.remoteRunningJobs > 0
            ? "\(host.remoteRunningJobs) 个运行中"
            : (primaryItems.isEmpty ? "无近期任务" : "近期 \(primaryItems.count) 条")

        return OPLMenuBarCollapsibleSection(
            title: "任务投递动态",
            systemImage: "paperplane",
            summary: summaryText,
            statusColor: host.remoteRunningJobs > 0 ? .accentColor : nil,
            isExpanded: $ui.isDispatchesExpanded
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if primaryItems.isEmpty && probeItems.isEmpty {
                    Text("近期暂无跨机器或后台投递任务记录。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    if !primaryItems.isEmpty {
                        VStack(spacing: 7) {
                            ForEach(primaryItems.prefix(6)) { item in
                                dispatchAnchorCard(item, nodes: host.nodes)
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                            Text("当前无业务投递任务（已完成 \(probeItems.count) 次节点连通自检）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if !probeItems.isEmpty {
                        Button {
                            ui.showProbeDispatches.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: ui.showProbeDispatches ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                Text(primaryItems.isEmpty ? "查看连通自检明细（\(probeItems.count) 条）" : "已折叠 \(probeItems.count) 条底层连通自检")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)

                        if ui.showProbeDispatches {
                            VStack(spacing: 6) {
                                ForEach(probeItems.prefix(4)) { item in
                                    dispatchAnchorCard(item, nodes: host.nodes)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func dispatchAnchorCard(_ item: FleetBridgeDispatchItem, nodes: [FleetBridgeNodeItem]) -> some View {
        let statusColor = dispatchAccentColor(item.status)
        let targetName = item.targetDisplayName(using: nodes)

        return HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(statusColor)
                .frame(width: 3)
                .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    HStack(spacing: 3) {
                        Image(systemName: item.carrierSymbolName)
                            .font(.system(size: 9, weight: .semibold))
                        Text(item.carrierBadgeTitle)
                            .font(.caption2.weight(.semibold))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary.opacity(0.8), in: Capsule())

                    Image(systemName: "arrow.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)

                    Text(targetName)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)

                    if item.woken {
                        Text("⚡唤醒")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    } else if let ch = item.humanRouteChannelLabel, ch != "本机直跑" {
                        Text(ch)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    Text(dispatchStatusPillText(item))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(statusColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(statusColor.opacity(0.12), in: Capsule())
                }

                HStack(spacing: 6) {
                    if let project = item.cleanProjectContext {
                        HStack(spacing: 3) {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 9))
                            Text(project)
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }

                    Text(item.humanIntentTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if let rel = relativeTimestampText(item.startedAt) {
                        Text(rel)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                let preview = item.cleanedCommandPreview
                if !preview.isEmpty && !item.isRoutineConnectivityProbe {
                    Text(preview)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.leading, 8)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
        }
        .background(.quaternary.opacity(0.38), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func nodeDotColor(_ state: FleetNodeLiveState) -> Color {
        switch state {
        case .readyLan, .readyTailscale: return .green
        case .leased: return .accentColor
        case .sleepingWakeable, .drift: return .orange
        case .offline: return .secondary
        }
    }

    private func dispatchAccentColor(_ status: FleetDispatchStatus) -> Color {
        switch status {
        case .started: return .accentColor
        case .completed: return .green
        case .failed: return .red
        case .timedOut: return .orange
        case .unknown: return .secondary
        }
    }

    private func dispatchStatusPillText(_ item: FleetBridgeDispatchItem) -> String {
        switch item.status {
        case .started:
            return "运行中"
        case .completed:
            return formatDuration(item.durationMs, prefix: "完成")
        case .failed:
            if let code = item.exitCode {
                return "失败 (\(code))"
            }
            return "失败"
        case .timedOut:
            return "超时"
        case .unknown:
            return "未知"
        }
    }

    private func formatDuration(_ ms: Int?, prefix: String) -> String {
        guard let ms, ms > 0 else { return prefix }
        if ms < 1000 { return "\(prefix) · \(ms)ms" }
        let sec = Double(ms) / 1000.0
        if sec < 60 { return String(format: "%@ · %.1fs", prefix, sec) }
        return String(format: "%@ · %.1fm", prefix, sec / 60.0)
    }

    private func relativeTimestampText(_ iso: String) -> String? {
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let date = f1.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
        guard let date else { return nil }
        let delta = Date().timeIntervalSince(date)
        if delta < 45 { return "刚刚" }
        if delta < 3600 { return "\(max(1, Int(delta / 60))) 分钟前" }
        if delta < 86400 { return "\(Int(delta / 3600)) 小时前" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
#endif
