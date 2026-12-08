# OPL 家族原生 macOS 状态栏、主窗口与自动更新统一规范

本文件定义 One Person Lab 全家族**真 macOS 原生应用**（SwiftUI / AppKit 原生渲染，严格区别于 Electron / `WKWebView` 跨端 WebUI 套壳应用）在 **Sparkle 2 自动更新提示**、**状态栏面板 UI 语言** 与 **主窗口 Apple 官方 HIG 范式** 上的统一标准；代码级公共组件归口于 `OPLMacMenuBarKit`。

### 架构适用边界（真原生 vs. WebUI 套壳）

- **适用本规范（真 macOS 原生版）**：
  - **带主窗口应用**：`OPL Gateway Companion`（控制面母版样板）、`Photo Steward`（控制面母版）、`GLKVM Native / MAP Desk`（远程视口母版）。
  - **纯状态栏伴侣**：`OPL Fleet Agent`（Popover 母本）、`OPL Link MenuBar`（Popover）、`OPL Gemini Companion`（原生 `NSMenu`）。
- **混合真原生导航壳 + Web 内容画布**：
  - `OPL NetFleet`（主窗口导航层采用 AppKit 原生 `NSSplitViewController` 悬浮 Liquid Glass 侧栏 + 统一 `NSToolbar` 胶囊工具栏，`WKWebView` 仅渲染右侧纯净业务内容层，系统菜单栏复用本库 `OPLStatusMenuUpdateHelper` 与更新角标）。
- **独立维护（跨端桌面工作台）**：
  - `One Person Lab App / OPL Studio`（Electron + React / Cordis 跨平台工作台）。

## 一、统一「主动、温和」自动更新体验

所有通过 `Info.plist` (`SUFeedURL` + `SUPublicEDKey` + `SUEnableAutomaticChecks = true` + `SUAutomaticallyUpdate = false` + `SUScheduledCheckInterval = 21600`) 分发的 macOS 应用统一遵循以下行为：

0. **本地化声明（防 `Sparkle.framework` 回退英文）**：所有嵌入 `Sparkle.framework` 的 macOS 应用必须在 `Info.plist` 中声明 `CFBundleDevelopmentRegion = zh-Hans`、`CFBundleLocalizations`（至少包含 `zh-Hans`、`zh_CN`、`zh-Hant`、`zh_TW`、`zh_HK`、`en`）以及 `CFBundleAllowMixedLocalizations = true`，确保中文系统下更新弹窗与提示文案一致显示简体中文。

1. **检查时机**：
   - **定时检查**：每 6 小时自动后台检查一次。
   - **启动静默探测**：应用启动约 `20s` 后，若开启了自动检查且距离上次检查超过 `15m`，自动调用 `checkForUpdatesInBackground()`；无更新完全静默，不弹出系统提示框或抢占焦点。
2. **禁止冷不丁抢焦点弹窗**：
   - `supportsGentleScheduledUpdateReminders = true`，且 `standardUserDriverShouldHandleShowingScheduledUpdate` 返回 `false`。
   - **不使用** macOS 系统通知中心（`UNUserNotificationCenter`）推送干扰横幅。
3. **两层统一感知通道（免打扰但一眼可见）**：
   - **状态栏微角标 + Tooltip**：发现新版本时，在状态栏图标旁渲染 `5.5–6pt` 系统强调色（`controlAccentColor`）小圆点；鼠标悬停 tooltip 与辅助标签自动追加 ` · 发现新版本 vX.Y.Z`。
   - **面板 / 菜单 / 侧边栏内固定提示**：
     - SwiftUI `.window` 面板：固定位于 **Footer 顶部（控制行上方）**，展示 `arrow.down.circle.fill` + `发现新版本 vX.Y.Z` + `.borderedProminent` 按钮 `立即更新`。
     - 经典 `NSMenu` 状态栏应用：在状态摘要区下方展示可用菜单项 `发现新版本 vX.Y.Z — 立即更新…`。
     - 主窗口应用（如 `OPL Gateway Companion`、`Photo Steward`）：在侧边栏底部版本区与「设置 → 应用更新」同时呈现 `OPLMenuBarUpdateBanner`。
   - 用户点击「立即更新」或「检查更新」响应后，清除待处理微角标与横幅状态。

## 二、统一状态栏 Popover UI 语言（SwiftUI `.window`）

以 `OPL Fleet Agent` 的克制原生态风格为全家族基线，让跨应用用户“类似的功能永远在类似的位置找到”：

- **画布与分段**：宽度 `380pt`，macOS 26+ 不覆写窗口背景以直接释放系统原生 Liquid Glass 弹层材质（macOS 15 回退 `.containerBackground(.regularMaterial, for: .window)`），分段内边距 `16pt`，分段之间使用满宽 `Divider()`，不嵌套多层自定义底色圆角大卡片。
- **标准五段骨架**：
  1. **Header（顶栏）**：左侧采用 `32×32` `OPLMenuBarSymbolIcon`（单色语义 SF Symbol + `.quaternary` 连续圆角底托，**禁止**把 Dock 专用的 4 层 Z 轴 3D Liquid Glass `applicationIconImage` 缩小塞进弹层或侧栏左上角）+ 主标题（`.headline`）+ `7pt` 状态圆点与单行摘要（`.caption`）；右侧放置总开关或高频图标按钮。
  2. **Notice Banner（按需错误条）**：位于顶栏下方，使用 `OPLMenuBarErrorBanner` 统一呈现可关闭告警。
  3. **Primary Hero & Status Sections（核心业务区）**：按各应用定位展示核心指标/账号/开关；次级内嵌块仅允许使用系统 `.quaternary` 轻量圆角底，禁止硬编码米黄/紫蓝私有底色。
  4. **Collapsible Sections（次级折叠区）**：统一采用 `OPLMenuBarCollapsibleSection` —— 左侧图标标题（`.subheadline.weight(.semibold)`）+ 右侧状态点/单行摘要 + 旋转 `90°` 的 `chevron.right`。
  5. **Standard Two-Row Footer（标准双行底栏）**：
     - `[按需]` `发现新版本 vX.Y.Z` + `立即更新` 横幅（控制行上方）。
     - **控制行**：左起放高频开关（如 `登录时启动`，统一 `.switch` + `.small`）或主入口；右端统一收口 **`gearshape` 更多菜单**（如有次级设置）+ 显式 **`power` 退出按钮**。
     - **版本元信息行**：左对齐显式版本 `vX.Y.Z (N)`（等宽 `.tertiary`）；右对齐直出 `arrow.down.circle` + **`检查更新` / `查看更新`**（不藏进二级齿轮菜单）。

## 三、统一真 macOS 原生主窗口 UI 语言（Apple 官方 HIG 双母版）

所有真 macOS 原生主窗口严格对齐 macOS Tahoe (26) / 27 官方系统应用与 Apple Liquid Glass HIG（**导航与控制层悬浮玻璃，内容层标准克制材质**），遵循**两套标准窗口母版**与**五条克制纪律**：

### 1. 母版 A：控制面与配置管理型主窗口（对标 macOS「系统设置」+「访达」）
适用于 `OPL Gateway Companion`、`Photo Steward` 等多模块管理与目录审查应用：
- **扁平一级悬浮玻璃侧边栏**：顶层采用 `NavigationSplitView` + `.listStyle(.sidebar)` + `.windowToolbarStyle(.unified)`（推荐侧栏宽度 `min: 190–205, ideal: 215–225, max: 260–270`），侧栏左上角**严禁**重复放置微缩 AppIcon 或应用标题。侧栏底部状态区在 macOS 26+ 统一使用 `safeAreaBar(edge: .bottom)`（`oplSidebarFooter`），禁止叠加不透明直角 `.background(.bar)` 切割悬浮玻璃胶囊底边圆角。按业务域在 Sidebar 内使用 `Section` 分组，**禁止**在详情页顶部二次叠加 `.segmented` 分段栏或内嵌 `TabView`。应用级路径与通用偏好统一收口至标准 `Settings` 场景（`⌘,`）。
- **`Form(.grouped)` 替代手搓卡片墙**：账号状态、用量统计、密钥托管、Agent 开关与目录配置统一使用 `Form { Section("...") { LabeledContent ... } }.formStyle(.grouped)`（注意不要在 `Form(.grouped)` 外再叠加多余 `.padding()`，保持系统原生滚动边距），禁止手写多层描边 `GroupBox` 统计砖块。
- **结构化列表 + 右侧可收起 `.inspector`**：多列数据页使用原生 `Table`（配 `.searchable(..., placement: .toolbar)`），单条详情面板使用 macOS 14+ 原生 `.inspector(isPresented:)`（推荐宽度 `min: 270, ideal: 310, max: 380`）并在工具栏提供 `sidebar.trailing` 显隐按钮，替代僵硬的 `HSplitView`。
- **单标题栏与上下文工具栏**：页面标题与一句式摘要统一通过 `.navigationTitle` 与 `.navigationSubtitle` 交由窗口 Unified Toolbar 渲染，**禁止**在正文第一行重复手写 `.title2` 大标题；Toolbar 按钮挂载在当前激活的子视图上，不跨页常驻无关操作。

### 2. 母版 B：远程画布与视口型主窗口（对标 macOS「屏幕共享 / QuickTime」）
适用于 `MAP Desk (GLKVM Native)` 等实时画面与设备接管应用：
- **Unified Toolbar 承载模式与连接态**：单窗口采用 `.windowToolbarStyle(.unified)`，应用名与实时连接摘要放入 `.navigationTitle` / `.navigationSubtitle`，模式切换采用原生 `.pickerStyle(.segmented)` 放入 `ToolbarItem(placement: .principal)`，连接与详情气泡放入 `.primaryAction`，不在画布上方自绘假标题栏。
- **纯净视口 + `.bar` 系统状态底栏**：中央区域最大化留给高对比度画面视口；底部快捷键提示与帧率参数统一使用 `.safeAreaInset(edge: .bottom, spacing: 0)` + `.bar` 系统材质与顶部分割线。

### 3. 全家族色彩与状态指示纪律
- **零私有主题色**：禁止在原生 macOS 界面中硬编码自定义品牌色板（如旧 `MacLinkTheme`、`MAPBrand`），主操作按钮与高亮控件 100% 跟随系统 `Color.accentColor`。
- **统一 `7pt` 语义状态点（`OPLStatusIndicator`）**：状态表达统一采用 `7pt` 实心圆点（`.green` 正常/在线、`.orange` 待处理/需关注、`.red` 异常、`Color.accentColor` 有待同步变更、`.secondary` 未启用）配合 `.secondary` 文本，不堆叠五颜六色的高饱和胶囊徽章或跑马灯标签墙（长模型列表统一收敛为计数 + `DisclosureGroup` 展开）。
