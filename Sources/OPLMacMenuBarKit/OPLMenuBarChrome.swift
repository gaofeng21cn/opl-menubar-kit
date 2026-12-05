#if os(macOS)
import AppKit
import SwiftUI

public enum OPLMenuBarStyle {
    public static let defaultWidth: CGFloat = 380
    public static let sectionPadding: CGFloat = 16
    public static let statusDotSize: CGFloat = 7
    public static let appIconSize: CGFloat = 32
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

    public init(systemImage: String, tint: Color = .accentColor) {
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(.quaternary.opacity(0.65))
            .frame(
                width: OPLMenuBarStyle.appIconSize,
                height: OPLMenuBarStyle.appIconSize
            )
            .overlay {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .accessibilityHidden(true)
    }
}

public extension View {
    @ViewBuilder
    func oplMenuBarSurface(width: CGFloat = OPLMenuBarStyle.defaultWidth) -> some View {
        let sized = self
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
        if #available(macOS 26.0, *) {
            // Let MenuBarExtra(.window) adopt macOS 26+ native Liquid Glass popover material.
            sized
        } else if #available(macOS 15.0, *) {
            sized.containerBackground(.regularMaterial, for: .window)
        } else {
            sized.background(.regularMaterial)
        }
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

    public override func viewDidLayout() {
        super.viewDidLayout()
        syncPopoverSize()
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

public struct OPLMenuBarCollapsibleSection<Content: View>: View {
    public let title: String
    public let systemImage: String
    public let summary: String
    public let statusColor: Color?
    @Binding public var isExpanded: Bool
    private let content: Content

    public init(
        title: String,
        systemImage: String,
        summary: String,
        statusColor: Color? = nil,
        isExpanded: Binding<Bool>,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.systemImage = systemImage
        self.summary = summary
        self.statusColor = statusColor
        self._isExpanded = isExpanded
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if #available(macOS 14, *) {
                    withAnimation(.snappy(duration: 0.16)) { isExpanded.toggle() }
                } else {
                    withAnimation(.easeOut(duration: 0.16)) { isExpanded.toggle() }
                }
            } label: {
                HStack(spacing: 8) {
                    Label(title, systemImage: systemImage)
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if let statusColor {
                        Circle()
                            .fill(statusColor)
                            .frame(
                                width: OPLMenuBarStyle.statusDotSize,
                                height: OPLMenuBarStyle.statusDotSize
                            )
                    }
                    if !summary.isEmpty {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(1)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(summary)
            .accessibilityHint(isExpanded ? "收起\(title)" : "展开\(title)")

            if isExpanded {
                content
                    .padding(.top, 12)
            }
        }
        .padding(OPLMenuBarStyle.sectionPadding)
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
        VStack(spacing: 10) {
            OPLMenuBarUpdateBanner(updater: updater)

            HStack(spacing: 8) {
                leadingControls

                Spacer(minLength: 8)

                if hasMoreMenu {
                    Menu {
                        moreMenu
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("更多选项")
                }

                Button(action: onQuit) {
                    Image(systemName: "power")
                }
                .buttonStyle(.borderless)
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
        .padding(OPLMenuBarStyle.sectionPadding)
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
