<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/opl-mac-menubar-kit-logo-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="assets/branding/opl-mac-menubar-kit-logo.webp" />
    <img src="assets/branding/opl-mac-menubar-kit-logo.webp" alt="opl-menubar-kit 标志" width="132" decoding="async" />
  </picture>
</p>

<p align="center"><a href="./README.md">English</a> | <strong>中文</strong></p>

<h1 align="center">opl-menubar-kit（<code>OPLMacMenuBarKit</code> + <code>OPLFleetBridgeKit</code>）</h1>

提供 OPL 家族通用 macOS 菜单栏液态玻璃界面组件与 Sparkle 2 自动更新原语的 SwiftPM 基础包。除主模块 `OPLMacMenuBarKit` 外，`v0.9.0+` 亦导出兼容早期独立伴侣多应用整合协议的 `OPLFleetBridgeKit`。

[OPL Fleet Bridge v1.0](https://github.com/gaofeng21cn/opl-fleet-bridge) 直接复用 `OPLMacMenuBarKit` 构建统一界面；具体舰队业务面板、节点身份编辑器、内置插件生命周期与产品更新源归属 Bridge 主仓。

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/opl-menubar-kit-overview-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="assets/branding/opl-menubar-kit-overview.webp" />
    <img src="assets/branding/opl-menubar-kit-overview.webp" alt="OPL MenuBar Kit 组件与更新架构总览" width="100%" decoding="async" loading="lazy" />
  </picture>
</p>

## 模块组成

- **`OPLMacMenuBarKit`**（`macOS 13+`，领域无关的菜单栏 UI 与自动更新原语）：
  - `OPLUpdateConfiguration` 与 `OPLAppUpdater`：统一的 Sparkle 2 生命周期管理、温和定时更新探测、可选启动后静默检查及 SwiftUI/AppKit 状态绑定。
  - `OPLMenuBarUpdateBadge` 与 `OPLMenuBarBadgedLabel`：面向 SwiftUI `MenuBarExtra` 与 AppKit `NSStatusItem` 模板图标的轻量高光更新提示圆点。
  - `OPLMenuBarSurface`、`OPLMenuBarHeader`、`OPLMenuBarErrorBanner`、`OPLMenuBarCollapsibleSection`、`OPLMenuBarUpdateBanner`、`OPLMenuBarFooter`：统一的五段式 macOS 菜单栏弹窗布局组件；内置 `OPLPopoverCanvasModifier` 确保浅色瓷冰（Porcelain）与深色曜石蓝（Obsidian）画布不透出桌面杂乱背景。
  - `OPLWindowStyle`、`OPLStatusIndicator`、`OPLWindowNoticeBanner`：统一的 Apple HIG 原生主窗口排版度量、`7pt` 语义状态指示灯与顶部通知栏。
  - `OPLStatusMenuUpdateHelper`：面向传统 AppKit `NSMenu` 状态栏应用的统一更新横幅与版本检查菜单项构建器。
- **`OPLFleetBridgeKit`**（`macOS 13+`，独立伴侣兼容层）：
  - `FleetBridgeSlotEnvelope` 与 `FleetBridgeBus`：原子级 `0700`/`0600` 本地槽位总线（`~/.local/state/opl-fleet/bridge/slots/{host,agent,link,gateway}.json`）与跨槽位动作队列。
  - `FleetBridgeElection`：确定性单图标主节点选举（`Host [100] -> Agent [80] -> Link [60]`，`Gateway [40, canLead = false]`），在不中断后台守护进程的前提下动态收敛菜单栏图标。
  - `FleetBridgeStripLabel`、`FleetBridgeUnifiedPopover` 与 `FleetBridgeNotificationRouter`：紧凑状态栏指标条、三标签合一弹窗（本机与燃料 · 手机远控 · 多机舰队）以及 L0/L1/L2 三级温和系统通知路由。

## 接入方式

在 `Package.swift` 中添加 SwiftPM 依赖：

```swift
.package(url: "https://github.com/gaofeng21cn/opl-menubar-kit", from: "0.9.0")
```

按 OPL Sparkle 打包规范，在应用 Target 中保留 `.product(name: "Sparkle", package: "Sparkle")` 与 `-rpath @executable_path/../Frameworks`。完整交互与视觉规范参见 [`DESIGN.md`](./DESIGN.md)。
