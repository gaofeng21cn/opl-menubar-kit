<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/opl-mac-menubar-kit-logo-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="assets/branding/opl-mac-menubar-kit-logo.webp" />
    <img src="assets/branding/opl-mac-menubar-kit-logo.webp" alt="opl-menubar-kit logo" width="132" decoding="async" />
  </picture>
</p>

<p align="center"><strong>English</strong> | <a href="./README.zh-CN.md">中文</a></p>

<h1 align="center">opl-menubar-kit (<code>OPLMacMenuBarKit</code> + <code>OPLFleetBridgeKit</code>)</h1>

SwiftPM package providing shared macOS UI and Sparkle 2 update primitives through `OPLMacMenuBarKit`. The v0.9.0 package also exports `OPLFleetBridgeKit` for standalone companions using the earlier multi-app menu bar integration.

[OPL Fleet Bridge v1.0](https://github.com/gaofeng21cn/opl-fleet-bridge) consumes `OPLMacMenuBarKit` for its shared UI. The Bridge repository owns its fleet panels, node identity editor, built-in plugin lifecycle, and product update feed.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/opl-menubar-kit-overview-dark.webp" />
    <source media="(prefers-color-scheme: light)" srcset="assets/branding/opl-menubar-kit-overview.webp" />
    <img src="assets/branding/opl-menubar-kit-overview.webp" alt="OPL MenuBar Kit architecture overview" width="100%" decoding="async" loading="lazy" />
  </picture>
</p>

## Products

- `OPLMacMenuBarKit` (`macOS 13+`, domain-agnostic UI & update primitives):
  - `OPLUpdateConfiguration` & `OPLAppUpdater`: Unified Sparkle 2 lifecycle, gentle scheduled update detection, optional post-launch silent background checks, and App/UI state binding.
  - `OPLMenuBarUpdateBadge` & `OPLMenuBarBadgedLabel`: Subtle accent dot badge for SwiftUI `MenuBarExtra` labels and template-aware AppKit `NSStatusItem` buttons.
  - `OPLMenuBarSurface`, `OPLMenuBarHeader`, `OPLMenuBarErrorBanner`, `OPLMenuBarCollapsibleSection`, `OPLMenuBarUpdateBanner`, `OPLMenuBarFooter`: Unified 5-section macOS MenuBar popover layout components.
  - `OPLMenuBarSurface` uses the internal `OPLPopoverCanvasModifier` to keep content behind the Porcelain and Obsidian popover canvases from showing through. `OPLMenuBarCollapsibleSection` accepts a `headerTrailing` view for header actions.
  - `OPLWindowStyle`, `OPLStatusIndicator`, `OPLWindowNoticeBanner`: Shared Apple HIG layout metrics, `7pt` semantic status dot indicator, and subtle `.bar` window notice banner for native macOS main windows.
  - `OPLStatusMenuUpdateHelper`: Unified `NSMenu` update banner & versioned check item builder for classic AppKit status bar apps.
- `OPLFleetBridgeKit` (`macOS 13+`, compatibility product for standalone companions):
  - `FleetBridgeSlotEnvelope` & `FleetBridgeBus`: Atomic `0700`/`0600` local slot bus (`~/.local/state/opl-fleet/bridge/slots/{host,agent,link,gateway}.json`), cross-slot `actions/` outbox, and read-only `gateway-state.json` fallback reader.
  - `FleetBridgeElection`: Deterministic single-icon leader election (`OPL Fleet Host [100] -> OPL Fleet Agent [80] -> OPL Fleet Link [60]`, with `OPL Gateway Companion [40, canLead = false]`), supporting zero-dependency standalone self-bootstrapping or automatic multi-app unification via AppKit `NSStatusItem.isVisible` without terminating background daemons.
  - `FleetBridgeStripLabel` & `FleetBridgeUnifiedPopover`: Compact status bar metrics strip and single-window Liquid Glass 3-tab popover (**① `本机与燃料` (`.fuel`) · ② `手机远控` (`.link`) · ③ `多机舰队` (`.fleet`)**) with explicit Official Subscription Window (`Codex` / `Antigravity` / `Gemini App` 3-pool fail-open) vs. OPL Gateway API-Key fuel gauges.
  - The fleet panel shows live in-flight task counts, with a local and remote breakdown, and moves active jobs to the top. The Full Disk Access banner provides an action to open the corresponding macOS System Settings page.
  - `FleetBridgeNotificationRouter`: Three-tier gentle `UNUserNotificationCenter` router (`L0` silent short commands, `L1` wake/long-job/terminal banners, `L2` Flow attention prompts).

## Usage

Add the SwiftPM dependency in `Package.swift`:

```swift
.package(url: "https://github.com/gaofeng21cn/opl-menubar-kit", from: "0.9.0")
```

Keep `.product(name: "Sparkle", package: "Sparkle")` and `-rpath @executable_path/../Frameworks` in your app target as required by `OPL` Sparkle packaging contracts.

See [`DESIGN.md`](./DESIGN.md) for the OPL family auto-update, MenuBar popover, and native macOS main-window HIG specification.
