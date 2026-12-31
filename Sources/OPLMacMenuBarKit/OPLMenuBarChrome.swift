#if os(macOS)
import AppKit
import SwiftUI

public enum OPLMenuBarStyle {
    public static let defaultWidth: CGFloat = 380
    public static let sectionPadding: CGFloat = 16
    public static let statusDotSize: CGFloat = 7
    public static let appIconSize: CGFloat = 32

    public static func canvasBaseColor(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.110, green: 0.118, blue: 0.142)
            : Color(red: 0.953, green: 0.961, blue: 0.976)
    }

    public static func cardFillColor(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.165, green: 0.176, blue: 0.210)
            : Color.white
    }

    public static func subRowFillColor(isDark: Bool) -> Color {
        isDark
            ? Color(red: 0.212, green: 0.226, blue: 0.266).opacity(0.66)
            : Color(red: 0.963, green: 0.971, blue: 0.986)
    }

    public static func specularHighlightColor(isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.15) : Color.white.opacity(0.92)
    }
}

public enum OPLWindowStyle {
    public static let sidebarMinWidth: CGFloat = 200
    public static let sidebarIdealWidth: CGFloat = 225
    public static let sidebarMaxWidth: CGFloat = 270
    public static let inspectorMinWidth: CGFloat = 280
    public static let inspectorIdealWidth: CGFloat = 320
    public static let inspectorMaxWidth: CGFloat = 380
    public static let statusDotSize: CGFloat = 7
}

public struct OPLStatusIndicator: View {
    public let title: String
    public let color: Color

    public init(title: String, color: Color) {
        self.title = title
        self.color = color
    }

    public var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(
                    width: OPLWindowStyle.statusDotSize,
                    height: OPLWindowStyle.statusDotSize
                )
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

public struct OPLWindowNoticeBanner<Actions: View>: View {
    public let message: String
    public let dotColor: Color
    public let onDismiss: (() -> Void)?
    private let actions: Actions

    public init(
        message: String,
        dotColor: Color = .accentColor,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.message = message
        self.dotColor = dotColor
        self.onDismiss = onDismiss
        self.actions = actions()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Circle()
                .fill(dotColor)
                .frame(
                    width: OPLWindowStyle.statusDotSize,
                    height: OPLWindowStyle.statusDotSize
                )

            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer(minLength: 8)

            actions

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("关闭提示")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

public extension OPLWindowNoticeBanner where Actions == EmptyView {
    init(
        message: String,
        dotColor: Color = .accentColor,
        onDismiss: (() -> Void)? = nil
    ) {
        self.init(message: message, dotColor: dotColor, onDismiss: onDismiss) {
            EmptyView()
        }
    }
}

public struct OPLMenuBarSymbolIcon: View {
    public let systemImage: String
    public let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    public init(systemImage: String, tint: Color = .accentColor) {
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        tint.opacity(colorScheme == .dark ? 0.24 : 0.16),
                        tint.opacity(colorScheme == .dark ? 0.10 : 0.07),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(
                width: OPLMenuBarStyle.appIconSize,
                height: OPLMenuBarStyle.appIconSize
            )
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(tint.opacity(colorScheme == .dark ? 0.30 : 0.20), lineWidth: 0.75)
            }
            .overlay {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .accessibilityHidden(true)
    }
}

private struct OPLPopoverCanvasModifier: ViewModifier {
    let accentTint: Color?
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let base = OPLMenuBarStyle.canvasBaseColor(isDark: isDark)
        let glow = accentTint ?? (isDark ? Color.cyan : Color.blue)

        content
            .background {
                ZStack {
                    Rectangle()
                        .fill(.thickMaterial)
                    Rectangle()
                        .fill(base.opacity(isDark ? 0.96 : 0.97))
                    LinearGradient(
                        colors: [
                            glow.opacity(isDark ? 0.065 : 0.040),
                            Color.clear,
                        ],
                        startPoint: .topLeading,
                        endPoint: .center
                    )
                }
                .ignoresSafeArea()
            }
    }
}

private struct OPLMenuBarCardModifier: ViewModifier {
    let tint: Color?
    let isHero: Bool
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let cardFill = OPLMenuBarStyle.cardFillColor(isDark: isDark)

        content
            .background {
                if isHero {
                    let heroTint = tint ?? .accentColor
                    shape
                        .fill(cardFill)
                        .overlay {
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        heroTint.opacity(isDark ? 0.15 : 0.075),
                                        heroTint.opacity(isDark ? 0.035 : 0.015),
                                        Color.clear,
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        }
                        .shadow(
                            color: Color.black.opacity(isDark ? 0.24 : 0.045),
                            radius: isDark ? 8 : 6,
                            x: 0,
                            y: 2
                        )
                } else {
                    shape
                        .fill(cardFill)
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(isDark ? 0.06 : 0.03))
                            }
                        }
                        .shadow(
                            color: Color.black.opacity(isDark ? 0.16 : 0.03),
                            radius: isDark ? 4 : 4,
                            x: 0,
                            y: 1.5
                        )
                }
            }
            .overlay {
                if isHero {
                    let heroTint = tint ?? .accentColor
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                heroTint.opacity(isDark ? 0.42 : 0.28),
                                isDark ? Color.white.opacity(0.12) : heroTint.opacity(0.10),
                                isDark ? heroTint.opacity(0.14) : Color(red: 0.82, green: 0.86, blue: 0.92).opacity(0.75),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.9
                    )
                } else {
                    let baseStroke: Color = (tint != nil)
                        ? (tint ?? .accentColor).opacity(isDark ? 0.26 : 0.20)
                        : (isDark
                            ? Color.white.opacity(0.09)
                            : Color(red: 0.83, green: 0.86, blue: 0.92).opacity(0.88))
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                (tint != nil) ? baseStroke : OPLMenuBarStyle.specularHighlightColor(isDark: isDark),
                                baseStroke,
                                baseStroke.opacity(isDark ? 0.72 : 0.92),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.8
                    )
                }
            }
    }
}

public extension View {
    func oplMenuBarCard(
        tint: Color? = nil,
        isHero: Bool = false,
        cornerRadius: CGFloat = 12
    ) -> some View {
        modifier(OPLMenuBarCardModifier(tint: tint, isHero: isHero, cornerRadius: cornerRadius))
    }

    @ViewBuilder
    func oplMenuBarSurface(
        width: CGFloat = OPLMenuBarStyle.defaultWidth,
        accentTint: Color? = nil
    ) -> some View {
        self
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .modifier(OPLPopoverCanvasModifier(accentTint: accentTint))
    }

    @ViewBuilder
    func oplSidebarFooter<Footer: View>(@ViewBuilder _ content: () -> Footer) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.safeAreaBar(edge: .bottom, alignment: .leading, spacing: 0) {
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        } else {
            oplLegacySidebarFooter(content)
        }
        #else
        oplLegacySidebarFooter(content)
        #endif
    }

    @ViewBuilder
    private func oplLegacySidebarFooter<Footer: View>(@ViewBuilder _ content: () -> Footer) -> some View {
        self.safeAreaInset(edge: .bottom, spacing: 0) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.bar)
                .overlay(alignment: .top) { Divider() }
        }
    }
}

public struct OPLMenuBarHeader<Icon: View, Trailing: View>: View {
    public let title: String
    public let subtitle: String
    public let statusColor: Color?
    public let subtitleColor: Color
    private let icon: Icon
    private let trailing: Trailing

    public init(
        title: String,
        subtitle: String,
        statusColor: Color? = nil,
        subtitleColor: Color = .secondary,
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.statusColor = statusColor
        self.subtitleColor = subtitleColor
        self.icon = icon()
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 12) {
            icon

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let statusColor {
                        Circle()
                            .fill(statusColor)
                            .frame(
                                width: OPLMenuBarStyle.statusDotSize,
                                height: OPLMenuBarStyle.statusDotSize
                            )
                    }
                    Text(subtitle)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.caption)
                .foregroundStyle(subtitleColor)
            }

            Spacer(minLength: 8)

            trailing
        }
        .padding(OPLMenuBarStyle.sectionPadding)
    }
}

public extension OPLMenuBarHeader where Icon == AnyView {
    init(
        title: String,
        subtitle: String,
        systemImage: String = "square.grid.2x2",
        statusColor: Color? = nil,
        subtitleColor: Color = .secondary,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            statusColor: statusColor,
            subtitleColor: subtitleColor,
            icon: {
                AnyView(OPLMenuBarSymbolIcon(systemImage: systemImage))
            },
            trailing: trailing
        )
    }
}

public extension OPLMenuBarHeader where Icon == AnyView, Trailing == EmptyView {
    init(
        title: String,
        subtitle: String,
        systemImage: String = "square.grid.2x2",
        statusColor: Color? = nil,
        subtitleColor: Color = .secondary
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            systemImage: systemImage,
            statusColor: statusColor,
            subtitleColor: subtitleColor
        ) {
            EmptyView()
        }
    }
}

public struct OPLMenuBarErrorBanner: View {
    public let message: String
    public let tint: Color
    public let onDismiss: (() -> Void)?

    public init(message: String, tint: Color = .orange, onDismiss: (() -> Void)? = nil) {
        self.message = message
        self.tint = tint
        self.onDismiss = onDismiss
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(tint)
                .font(.caption)
                .padding(.top, 2)

            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("关闭提示")
            }
        }
        .padding(.horizontal, OPLMenuBarStyle.sectionPadding)
        .padding(.vertical, 10)
        .background(tint.opacity(0.12))
    }
}

public final class OPLPopoverSizingHostingController<Content: View>: NSHostingController<Content> {
    public weak var attachedPopover: NSPopover?

    public init(rootView: Content, popover: NSPopover? = nil) {
        self.attachedPopover = popover
        super.init(rootView: rootView)
        self.sizingOptions = [.preferredContentSize]
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        harmonizePopoverFrameMaterial()
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        harmonizePopoverFrameMaterial()
        syncPopoverSize()
    }

    private func harmonizePopoverFrameMaterial() {
        var node: NSView? = view.superview
        while let current = node {
            if let effectView = current as? NSVisualEffectView, effectView.blendingMode != .withinWindow {
                effectView.blendingMode = .withinWindow
            }
            node = current.superview
        }
    }

    public func syncPopoverSize() {
        let fitting = view.fittingSize
        guard fitting.width > 10, fitting.height > 10 else { return }
        let maxScreenHeight = (NSScreen.main?.visibleFrame.height ?? 900) * 0.85
        let target = NSSize(
            width: ceil(fitting.width),
            height: ceil(min(fitting.height, maxScreenHeight))
        )
        if abs(preferredContentSize.width - target.width) > 0.5
            || abs(preferredContentSize.height - target.height) > 0.5
        {
            preferredContentSize = target
        }
        if let pop = attachedPopover, pop.isShown,
            abs(pop.contentSize.width - target.width) > 0.5
                || abs(pop.contentSize.height - target.height) > 0.5
        {
            pop.contentSize = target
        }
    }
}

public struct OPLMenuBarCollapsibleSection<HeaderTrailing: View, Content: View>: View {
    public let title: String
    public let systemImage: String
    public let summary: String
    public let statusColor: Color?
    public let iconTint: Color
    public let cardStyle: Bool
    public let attentionOnlyDot: Bool
    @Binding public var isExpanded: Bool
    private let hasHeaderTrailing: Bool
    private let headerTrailing: HeaderTrailing
    private let content: Content
    @Environment(\.colorScheme) private var colorScheme

    public init(
        title: String,
        systemImage: String,
        summary: String,
        statusColor: Color? = nil,
        iconTint: Color = .accentColor,
        cardStyle: Bool = false,
        attentionOnlyDot: Bool = false,
        isExpanded: Binding<Bool>,
        @ViewBuilder headerTrailing: () -> HeaderTrailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.summary = summary
        self.statusColor = statusColor
        self.iconTint = iconTint
        self.cardStyle = cardStyle
        self.attentionOnlyDot = attentionOnlyDot
        self._isExpanded = isExpanded
        self.hasHeaderTrailing = HeaderTrailing.self != EmptyView.self
        self.headerTrailing = headerTrailing()
        self.content = content()
    }

    private var shouldShowStatusDot: Bool {
        guard let statusColor else { return false }
        if cardStyle && !summary.isEmpty { return false }
        if !attentionOnlyDot { return true }
        return statusColor == .orange || statusColor == .red
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let inner = VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: hasHeaderTrailing ? 6 : 0) {
                Button {
                    if #available(macOS 14, *) {
                        withAnimation(.snappy(duration: 0.16)) { isExpanded.toggle() }
                    } else {
                        withAnimation(.easeOut(duration: 0.16)) { isExpanded.toggle() }
                    }
                } label: {
                    HStack(spacing: 9) {
                        if cardStyle {
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .fill(iconTint.opacity(isDark ? 0.18 : 0.12))
                                .frame(width: 24, height: 24)
                                .overlay {
                                    Image(systemName: systemImage)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(iconTint)
                                }
                                .accessibilityHidden(true)

                            Text(title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        } else {
                            Label(title, systemImage: systemImage)
                                .font(.subheadline.weight(.semibold))
                        }

                        Spacer(minLength: 6)

                        if shouldShowStatusDot, let statusColor {
                            Circle()
                                .fill(statusColor)
                                .frame(
                                    width: OPLMenuBarStyle.statusDotSize,
                                    height: OPLMenuBarStyle.statusDotSize
                                )
                        }

                        if !summary.isEmpty {
                            if cardStyle {
                                let isAlert = (statusColor == .orange || statusColor == .red)
                                Text(summary)
                                    .font(.caption2.weight(.medium).monospacedDigit())
                                    .foregroundStyle(isAlert ? (statusColor ?? .secondary) : .secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        (isAlert
                                            ? (statusColor ?? .orange).opacity(0.14)
                                            : (isDark ? Color.white.opacity(0.075) : Color(red: 0.935, green: 0.946, blue: 0.968))),
                                        in: Capsule()
                                    )
                                    .layoutPriority(1)
                            } else {
                                Text(summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .layoutPriority(1)
                            }
                        }

                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue(summary)
                .accessibilityHint(isExpanded ? "收起\(title)" : "展开\(title)")

                if hasHeaderTrailing {
                    headerTrailing
                }
            }

            if isExpanded {
                if cardStyle {
                    Rectangle()
                        .fill(isDark ? Color.white.opacity(0.07) : Color(red: 0.88, green: 0.90, blue: 0.94))
                        .frame(height: 0.75)
                        .padding(.top, 10)
                    content
                        .padding(.top, 10)
                } else {
                    content
                        .padding(.top, 12)
                }
            }
        }
        .padding(.horizontal, cardStyle ? 13 : OPLMenuBarStyle.sectionPadding)
        .padding(.vertical, cardStyle ? 10.5 : OPLMenuBarStyle.sectionPadding)

        if cardStyle {
            inner.oplMenuBarCard(cornerRadius: 12)
        } else {
            inner
        }
    }
}

public extension OPLMenuBarCollapsibleSection where HeaderTrailing == EmptyView {
    init(
        title: String,
        systemImage: String,
        summary: String,
        statusColor: Color? = nil,
        iconTint: Color = .accentColor,
        cardStyle: Bool = false,
        attentionOnlyDot: Bool = false,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title,
            systemImage: systemImage,
            summary: summary,
            statusColor: statusColor,
            iconTint: iconTint,
            cardStyle: cardStyle,
            attentionOnlyDot: attentionOnlyDot,
            isExpanded: isExpanded,
            headerTrailing: { EmptyView() },
            content: content
        )
    }
}

public struct OPLMenuBarUpdateBanner: View {
    @ObservedObject public var updater: OPLAppUpdater

    public init(updater: OPLAppUpdater) {
        self.updater = updater
    }

    public var body: some View {
        if let updateVersion = updater.availableUpdateDisplayLabel {
            HStack(spacing: 8) {
                Label("发现新版本 \(updateVersion)", systemImage: "arrow.down.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                Spacer()
                Button("立即更新", action: updater.checkForUpdates)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
    }
}

public struct OPLMenuBarFooter<LeadingControls: View, MoreMenu: View>: View {
    @ObservedObject public var updater: OPLAppUpdater
    public let appName: String
    public let versionLabel: String?
    public let errorMessage: String?
    public let onQuit: () -> Void
    private let hasMoreMenu: Bool
    private let leadingControls: LeadingControls
    private let moreMenu: MoreMenu
    @Environment(\.colorScheme) private var colorScheme

    public init(
        updater: OPLAppUpdater,
        appName: String,
        versionLabel: String? = nil,
        errorMessage: String? = nil,
        onQuit: @escaping () -> Void,
        @ViewBuilder leadingControls: () -> LeadingControls,
        @ViewBuilder moreMenu: () -> MoreMenu
    ) {
        self.updater = updater
        self.appName = appName
        self.versionLabel = versionLabel
        self.errorMessage = errorMessage
        self.onQuit = onQuit
        self.hasMoreMenu = MoreMenu.self != EmptyView.self
        self.leadingControls = leadingControls()
        self.moreMenu = moreMenu()
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        VStack(spacing: 8) {
            OPLMenuBarUpdateBanner(updater: updater)

            HStack(spacing: 8) {
                leadingControls

                Spacer(minLength: 8)

                if hasMoreMenu {
                    Menu {
                        moreMenu
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 26, height: 26)
                            .background(
                                isDark ? Color.white.opacity(0.07) : Color.white,
                                in: Circle()
                            )
                            .overlay {
                                Circle()
                                    .strokeBorder(
                                        isDark ? Color.white.opacity(0.09) : Color(red: 0.84, green: 0.87, blue: 0.92),
                                        lineWidth: 0.65
                                    )
                            }
                            .contentShape(Circle())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .foregroundStyle(.secondary)
                    .help("更多选项")
                }

                Button(action: onQuit) {
                    Image(systemName: "power")
                        .font(.system(size: 12.5, weight: .medium))
                        .frame(width: 26, height: 26)
                        .background(
                            isDark ? Color.white.opacity(0.07) : Color.white,
                            in: Circle()
                        )
                        .overlay {
                            Circle()
                                .strokeBorder(
                                    isDark ? Color.white.opacity(0.09) : Color(red: 0.84, green: 0.87, blue: 0.92),
                                    lineWidth: 0.65
                                )
                        }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("退出 \(appName)")
            }

            if let errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 8) {
                Text(versionLabel ?? updater.currentVersionAndBuildLabel)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)

                Spacer()

                Button(action: updater.checkForUpdates) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 11, weight: .medium))
                        Text(updater.hasAvailableUpdate ? "查看更新" : "检查更新")
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(updater.canCheckForUpdates ? .secondary : .tertiary)
                .disabled(!updater.canCheckForUpdates)
                .help(updater.isConfigured ? "检查应用更新" : "仅在打包安装后的应用内可用")
            }
            .font(.caption2)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(isDark ? Color.white.opacity(0.07) : Color(red: 0.86, green: 0.88, blue: 0.93))
                .frame(height: 0.75)
        }
    }
}

public extension OPLMenuBarFooter where MoreMenu == EmptyView {
    init(
        updater: OPLAppUpdater,
        appName: String,
        versionLabel: String? = nil,
        errorMessage: String? = nil,
        onQuit: @escaping () -> Void,
        @ViewBuilder leadingControls: () -> LeadingControls
    ) {
        self.init(
            updater: updater,
            appName: appName,
            versionLabel: versionLabel,
            errorMessage: errorMessage,
            onQuit: onQuit,
            leadingControls: leadingControls,
            moreMenu: { EmptyView() }
        )
    }
}
#endif
