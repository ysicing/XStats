// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import AppKit
import Cleaner
import Localization
import Metrics
import SwiftUI

/// 主窗口。左侧切换页面，右侧是仪表盘、各指标详情与工具页；窗口宽高都可调整。
/// macOS 26 起侧边栏是一块浮在窗口里的液态玻璃面板，顶栏控件是玻璃胶囊；
/// 更早的系统上侧边栏、标题栏与页面在同一张底色上，不分栏着色，也不画分隔线
public struct MainWindowView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.isSnapshot) private var isSnapshot
  @State private var cleanerTab: CleanerPage.Tab = .clean

  public init() {}

  public var body: some View {
    @Bindable var wellness = model.wellness
    HStack(alignment: .top, spacing: 0) {
      MainSidebar()
        .frame(width: DS.Size.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(alignment: .top) {
          WindowDragArea().frame(height: DS.Size.windowHeader)
        }
        .modifier(SidebarPanel())

      content
        .frame(minWidth: DS.Size.panelWidth, maxWidth: .infinity)
        .frame(maxHeight: isSnapshot ? nil : .infinity, alignment: .top)
    }
    .frame(width: isSnapshot ? DS.Size.sidebarWidth + DS.Size.panelWidth : nil)
    .fixedSize(horizontal: false, vertical: isSnapshot)
    .background(DS.Palette.background)
    // 需要等待的任务进行中，整个窗口压暗并显示加载框
    .loadingHUD(
      isSnapshot ? nil : busyMessage, detail: isSnapshot ? nil : busyDetail,
      progress: isSnapshot ? nil : busyProgress,
      cleanerStage: isSnapshot ? nil : busyCleanerStage,
      onCancel: isSnapshot ? nil : busyCancel
    )
    // 内容延伸到透明标题栏下方，由顶栏高度留出红绿灯按钮的位置
    .ignoresSafeArea()
    // 文案在各视图计算时翻译好，切换语言后整棵视图重建
    .appLanguageEnvironment()
    .onAppear { leaveThermalPageWithoutFans() }
    .onChange(of: model.store.fanCount) { leaveThermalPageWithoutFans() }
    .onChange(of: model.settings.panelTab) { previous, current in
      if previous.sidebarTab == .rest, current == .settingsFeatures,
        model.settings.timerAndBreaksDestination == nil
      {
        model.featureSettingsTab = .optional
      }
    }
    .alert(tr("无法关闭显示器"), isPresented: $wellness.displaySleepFailed) {
      Button(tr("完成"), role: .cancel) {}
    } message: {
      if model.restWindows?.hasActiveRest == true {
        Text(tr("休息计时仍会继续，请稍后重试。"))
      }
    }
  }

  /// 旧版记住的散热页在确认无风扇时改为展示移入能耗的温度内容；
  /// 风扇数量未知时保留选择，避免启动探测完成前改写偏好。
  private func leaveThermalPageWithoutFans() {
    if model.settings.panelTab == .thermal, model.store.fanCount == 0 {
      model.settings.panelTab = .battery
    }
  }

  /// 顶栏在上、页面在下。没有用 macOS 26 的 safeAreaBar 让页面从顶栏下面滚过：
  /// 它在 macOS 上会在交界处画一条分隔线，滚动边缘样式设成柔和或隐藏都去不掉
  private var content: some View {
    VStack(spacing: 0) {
      // 滚动内容会延伸到标题栏下面；顶栏垫底色遮住它，同时保持按钮可点击。
      PageHeader(cleanerTab: $cleanerTab)
        .background(DS.Palette.background)
        .zIndex(1)
      page
    }
  }

  /// 需要等待、期间不宜继续操作的任务
  private var busyMessage: String? {
    if let busyCleanerStage { return busyCleanerStage.message }
    if model.uninstaller.isRemoving { return tr("正在移除…") }
    if model.diagnostics.phase == .collecting { return tr("正在导出诊断信息…") }
    if model.maintenance.isApplyingDNS { return tr("正在修改 DNS…") }
    return nil
  }

  private var busyCleanerStage: CleanerHUDStage? {
    guard model.cleaner.phase == .cleaning else { return nil }
    if model.cleaner.report != nil {
      return model.cleaner.isCancelling ? .skippingVerification : .verifying
    }
    return model.cleaner.isCancelling ? .stopping : .cleaning
  }

  private var busyDetail: String? {
    guard busyCleanerStage == nil, !model.uninstaller.isRemoving,
      model.diagnostics.phase == .collecting
    else { return nil }
    return model.diagnostics.stage.detail
  }

  private var busyProgress: CleanProgress? {
    guard model.cleaner.phase == .cleaning else { return nil }
    return model.cleaner.cleanProgress
  }

  private var busyCancel: (() -> Void)? {
    guard model.cleaner.phase == .cleaning, !model.cleaner.isCancelling else { return nil }
    return { model.cleaner.cancelOperation() }
  }

  private var page: some View {
    Group {
      if let module = model.settings.panelTab.monitoringModule, module != .battery,
        !model.settings.isModuleEnabled(module)
      {
        DisabledMonitoringPage(module: module)
      } else {
        switch model.settings.panelTab {
        case .overview: OverviewPage()
        case .system: SystemInfoPage()
        case .history: HistoryPage()
        case .activity: ActivityPage()
        case .aiUsage: AIUsagePage()
        case .audio: DetailPage { AudioMixerContent() }
        case .connections: NetworkConnectionsPage()
        case .cpu: DetailPage { CPUPopover() }
        case .gpu: DetailPage { GPUPopover() }
        case .memory: DetailPage { MemoryPopover() }
        case .disk: DiskPage()
        case .network:
          DetailPage {
            NetworkPopover()
            NetworkSettings()
          }
        case .thermal: ThermalPage()
        case .battery: EnergyPage()
        case .processes: ProcessesPage()
        case .ports: PortsPage()
        case .keepAwake: KeepAwakePage()
        case .rest: TimerPage()
        case .wellness: WellnessPage()
        case .cleaner: CleanerPage(tab: $cleanerTab)
        case .uninstaller: AppManagementPage()
        case .startupItems: AppManagementPage()
        case .settingsGeneral: SettingsTabPage { GeneralSettings() }
        case .settingsAutomation: SettingsTabPage { AutomationSettingsPage() }
        case .settingsShortcuts: ShortcutSettingsPage()
        case .settingsFeatures: FeatureSettings()
        case .settingsMenuBar: SettingsTabPage { MenuBarSettings() }
        case .settingsNotifications: SettingsTabPage { NotificationSettings() }
        case .settingsSync: SyncSettingsPage()
        case .settingsAccount: SettingsTabPage { GeneralSettings() }
        case .settingsHelper: SettingsTabPage { HelperSettings() }
        case .settingsAbout: SettingsTabPage { AboutSettings() }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: isSnapshot ? nil : .infinity, alignment: .top)
    // 截图时页面取自身高度：侧边栏更高时，多出的高度不能分给页面里可伸展的卡片
    .fixedSize(horizontal: false, vertical: isSnapshot)
  }
}

/// macOS 26：侧边栏浮在窗口里，四周留一圈边距，整块是液态玻璃，红绿灯按钮落在面板里
private struct SidebarPanel: ViewModifier {
  @Environment(\.isSnapshot) private var isSnapshot

  func body(content: Content) -> some View {
    if DS.Glass.isAvailable, !isSnapshot {
      // 红绿灯在面板外：面板从标题栏下方开始，标题栏那一条是窗口底色，按住可以拖动窗口
      let shape = RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
      content
        // glassEffect 只画表面，不会裁掉上滚时越过面板边界的导航项。
        .clipShape(shape)
        .environment(\.isInsideGlass, true)
        .dsGlass(in: shape)
        .padding(.horizontal, DS.Space.s2)
        .padding(.bottom, DS.Space.s2)
        .padding(.top, DS.Size.windowHeader)
        .background(alignment: .top) { WindowDragArea().frame(height: DS.Size.windowHeader) }
    } else {
      content
    }
  }
}

/// 指标详情页：复用菜单栏弹窗的内容，显示全部区块
struct DetailPage<Content: View>: View {
  @ViewBuilder var content: Content

  var body: some View {
    PageScroll { content }
      .environment(\.isDetailPage, true)
  }
}

private struct MainSidebar: View {
  @Environment(AppModel.self) private var model

  @Environment(\.isSnapshot) private var isSnapshot

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s3) {
      // 三组导航加起来较高，窗口矮时侧边栏自己滚动，底部按钮始终可见
      if isSnapshot {
        navigation
      } else {
        ScrollView { navigation.overlayScrollers() }
          .scrollBounceBehavior(.basedOnSize)
          .clipped()
      }

      HStack(spacing: 0) {
        ThemeToggle()
        IconButton(systemName: "ladybug", help: tr("在 GitHub 提交问题")) {
          NSWorkspace.shared.open(FeedbackLinks.githubBugReport)
        }
        IconButton(
          systemName: "chevron.left.forwardslash.chevron.right", logoName: "github",
          help: tr("GitHub 项目")
        ) {
          NSWorkspace.shared.open(FeedbackLinks.githubRepository)
        }
        if hasTelegram {
          IconButton(
            systemName: "paperplane", logoName: "site-telegram", logoIsTemplate: false,
            help: tr("Telegram 频道 @ysicing_channel")
          ) {
            NSWorkspace.shared.open(FeedbackLinks.telegramChannel)
          }
        }
        Spacer(minLength: 0)
        IconButton(systemName: "power", help: tr("退出 XStats")) { model.quit() }
      }
      .padding(.leading, DS.Space.s2)
    }
    // 只在本机有能打开 tg:// 的 Telegram 时显示；窗口重新可见时复查一次，覆盖期间安装或卸载。
    .task(id: model.isMainWindowVisible) {
      hasTelegram =
        NSWorkspace.shared.urlForApplication(toOpen: FeedbackLinks.telegramChannel) != nil
    }
    .padding(.leading, DS.Space.s1)
    .padding(.trailing, DS.Space.s3)
    .padding(.top, sidebarTopPadding)
    .padding(.bottom, DS.Space.s3)
  }

  private var usesGlassPanel: Bool { DS.Glass.isAvailable && !isSnapshot }

  @State private var hasTelegram = false

  /// 侧边栏内容离自身顶边的距离：玻璃面板在标题栏下方，只留一点边距；没有面板时给红绿灯留出标题栏的高度
  private var sidebarTopPadding: CGFloat {
    usesGlassPanel ? DS.Space.s3 : DS.Size.windowHeader + DS.Space.s2
  }

  private var navigation: some View {
    VStack(alignment: .leading, spacing: DS.Space.s1) {
      group(
        tr("监控"),
        PanelTab.monitors.filter { tab in
          switch tab {
          case .activity: model.settings.activityFeatureEnabled
          case .thermal: model.store.supportsFans
          default: true
          }
        })
      group(
        tr("工具"),
        PanelTab.tools.filter { tab in
          switch tab {
          case .aiUsage: model.settings.aiUsageEnabled
          case .audio: model.settings.audioEnabled
          case .rest: model.settings.timerAndBreaksDestination != nil
          case .wellness: false
          case .cleaner: model.settings.cleanerEnabled
          case .processes: model.settings.processesEnabled
          case .ports: model.settings.showsPortsInSidebar
          default: true
          }
        })
      group(tr("设置"), PanelTab.settings)
    }
    .sidebarGlider()
    // 光条的发光向左溢出几个点，留出空间避免被滚动区域裁掉
    .padding(.leading, DS.Space.s2)
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func badge(for tab: PanelTab) -> Tone? {
    switch tab {
    case .settingsAbout: model.updates.hasAvailableUpdate ? .primary : nil
    case .settingsGeneral: model.helper.isOutdated ? .warning : nil
    default: nil
    }
  }

  @ViewBuilder
  private func group(_ title: String, _ tabs: [PanelTab]) -> some View {
    Text(title)
      .dsFont(.xs, weight: .medium)
      .foregroundStyle(DS.Palette.textTertiary)
      .padding(.horizontal, DS.Space.s2)
      .padding(.top, DS.Space.s2)
    MainActorForEach(tabs) { tab in
      let settings = model.settings
      let isCombined = tab == .rest && settings.showsCombinedTimerAndBreaks
      let destination = tab == .rest ? settings.timerAndBreaksDestination ?? tab : tab
      SidebarButton(
        title: isCombined ? tr("计时与休息") : destination.title,
        symbol: isCombined ? tab.symbol : destination.symbol,
        isSelected: settings.panelTab.sidebarTab == tab, wrapsTitle: isCombined,
        badge: badge(for: tab)
      ) {
        settings.panelTab = destination
      }
    }
  }
}

enum FeedbackLinks {
  static let githubRepository = URL(string: "https://github.com/ysicing/XStats")!
  static let commandBarGuide = githubRepository.appending(path: "blob/main/docs/COMMAND_BAR.md")
  static let telegramChannel = URL(string: "tg://resolve?domain=ysicing_channel")!
  static let githubBugReport = URL(
    string: "https://github.com/ysicing/XStats/issues/new?template=bug_report.md")!
}

struct PageHeader: View {
  @Environment(AppModel.self) private var model
  @Binding var cleanerTab: CleanerPage.Tab

  var body: some View {
    @Bindable var settings = model.settings
    let tab = settings.panelTab
    let showsTimerAndBreaksPicker = tab.sidebarTab == .rest && settings.showsCombinedTimerAndBreaks

    HStack(spacing: DS.Space.s3) {
      if tab == .settingsHelper {
        IconButton(systemName: "chevron.backward", help: tr("返回")) {
          settings.panelTab = .settingsGeneral
        }
      } else if tab == .connections {
        Button {
          settings.panelTab = .network
        } label: {
          Label(PanelTab.network.title, systemImage: "chevron.backward")
        }
        .buttonStyle(DSButtonStyle(kind: .secondary))
        .help(tr("返回网络页"))
        .accessibilityLabel(tr("返回网络页"))
        .accessibilityIdentifier("network.connections.back")
      }
      // 拖动层只覆盖标题和空白，操作控件保持可点击。
      Text(showsTimerAndBreaksPicker ? tr("计时与休息") : tab.headerTitle)
        .dsFont(.base, weight: .semibold)
        .foregroundStyle(DS.Palette.textPrimary)
        .lineLimit(showsTimerAndBreaksPicker && model.keepAwake.isActive ? 2 : 1)
        .fixedSize(
          horizontal: tab == .network || (showsTimerAndBreaksPicker && !model.keepAwake.isActive),
          vertical: showsTimerAndBreaksPicker
        )
        .layoutPriority(tab == .network || showsTimerAndBreaksPicker ? 1 : 0)
        .frame(maxHeight: .infinity)
        .background(WindowDragArea())

      Spacer(minLength: 0)
        .frame(maxHeight: .infinity)
        .background(WindowDragArea())

      if showsTimerAndBreaksPicker {
        Picker(tr("计时与休息"), selection: $settings.panelTab) {
          Text(PanelTab.rest.title).tag(PanelTab.rest)
          Text(PanelTab.wellness.title).tag(PanelTab.wellness)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityIdentifier("timerAndBreaks.pagePicker")

        Spacer(minLength: 0)
          .frame(maxHeight: .infinity)
          .background(WindowDragArea())
      }

      if model.keepAwake.isActive {
        // 与右边的按钮同高，顶栏里的控件高度一致
        HStack(spacing: DS.Space.s1) {
          Image(systemName: "cup.and.saucer.fill")
          Text(tr("防休眠已开启")).lineLimit(1).fixedSize()
        }
        .dsFont(.xs, weight: .medium)
        .foregroundStyle(DS.Palette.primary)
        .padding(.horizontal, DS.Space.s3)
        .frame(height: DS.Size.controlHeight)
        .dsGlass(in: Capsule(), fallback: DS.Palette.primary.opacity(0.12))
      }
      if tab == .rest || tab == .wellness, let windows = model.restWindows,
        windows.canRestoreRest, tab == (windows.hasActiveWellnessBreak ? .wellness : .rest)
      {
        IconButton(systemName: windows.restoreReminderSymbol, help: windows.restoreReminderTitle) {
          windows.restoreRest()
        }
      }
      if (tab == .rest && settings.restEnabled)
        || (tab == .wellness && model.wellness.isEyeRestActive)
      {
        IconButton(systemName: "rectangle.inset.filled", help: tr("收起到迷你 HUD")) {
          model.collapseToRestHUD()
        }
      }
      if tab == .memory { PurgeMemoryButton() }
      if tab == .disk && settings.cleanerEnabled {
        Button {
          cleanerTab = .clean
          settings.panelTab = .cleaner
        } label: {
          Label(tr("清理空间"), systemImage: PanelTab.cleaner.symbol)
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(DSButtonStyle(kind: .secondary))
      }
      if tab == .processes {
        Button {
          model.openActivityMonitor()
        } label: {
          Label(tr("活动监视器"), systemImage: "arrow.up.forward.app")
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(DSButtonStyle(kind: .secondary))
        .help(tr("打开系统活动监视器"))
        .accessibilityLabel(tr("打开系统活动监视器"))
      }
      if tab == .cleaner {
        Button {
          model.openProjectPurgeWindow()
        } label: {
          HStack(spacing: DS.Space.s1) {
            Image(systemName: "shippingbox")
            Text(tr("项目产物")).lineLimit(1).fixedSize()
          }
        }
        .buttonStyle(DSButtonStyle(kind: .secondary))
        .help(tr("按需扫描项目构建产物，逐项选择后移到废纸篓。"))
      }
      if tab == .network {
        NetworkToolsToolbar()
          .layoutPriority(1)
      }
      // 每个监控页都能在这里开关自己的菜单栏项目；能耗页有两项，各带一个小标签
      let items = tab.menuBarItems.filter { model.availableMenuBarItems.contains($0) }
      if !items.isEmpty {
        // macOS 26 上这一组是一颗玻璃胶囊，与访达工具栏的分组一致
        HStack(spacing: DS.Space.s3) {
          let caption = Text(tr("在菜单栏显示"))
            .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary).fixedSize()
          if tab == .network {
            ViewThatFits(in: .horizontal) {
              caption
              Image(systemName: "menubar.rectangle")
                .foregroundStyle(DS.Palette.textSecondary)
                .help(tr("在菜单栏显示"))
            }
          } else {
            caption
          }
          MainActorForEach(items) { item in
            let moduleEnabled = settings.isModuleEnabled(for: item)
            if items.count > 1 {
              Text(item.popoverTitle).dsFont(.xs).foregroundStyle(DS.Palette.textTertiary)
            }
            DSToggle(
              isOn: Binding(
                get: { settings.isEnabled(item) }, set: { settings.setEnabled(item, $0) }),
              label: tr("在菜单栏显示\(item.title)")
            )
            .help(moduleEnabled ? tr("开启后图标出现在菜单栏；按住 ⌘ 键拖动图标可以调整位置") : tr("加入菜单栏时会同时启用功能"))
          }
        }
        .modifier(HeaderControlGroup())
        .layoutPriority(tab == .network ? 1 : 0)
      }
    }
    .padding(.horizontal, DS.Space.s3 + DS.Space.s1)
    // 52pt 高的顶栏里，32pt 的按钮与开关组上下各留 10pt
    .frame(height: DS.Size.windowHeader)
  }
}

struct NetworkToolsToolbar: View {
  private enum Sheet: String, Identifiable {
    case ip, ports
    var id: Self { self }
  }

  @Environment(AppModel.self) private var model
  @State private var presentedSheet: Sheet?

  var body: some View {
    HStack(spacing: DS.Space.s2) {
      ViewThatFits(in: .horizontal) {
        quickActions.labelStyle(.titleAndIcon).fixedSize()
        quickActions.labelStyle(.iconOnly).fixedSize()
      }
      toolsMenu.fixedSize()
    }
    .buttonStyle(DSButtonStyle(kind: .secondary))
    .sheet(item: $presentedSheet) { sheet in
      switch sheet {
      case .ip:
        LocalIPQueryView(openEgress: model.openEgressWindow)
          .environment(\.isPopover, false)
      case .ports:
        PortsSheet().environment(\.isPopover, false)
      }
    }
    .onChange(of: model.settings.showsPortsInNetwork) { _, visible in
      if !visible && presentedSheet == .ports { presentedSheet = nil }
    }
    .onChange(of: model.portNavigationTarget, initial: true) { _, port in
      if port != nil, model.settings.showsPortsInNetwork {
        presentedSheet = .ports
      }
    }
    .onChange(of: model.localIPQueryRequested, initial: true) { _, requested in
      if requested {
        presentedSheet = .ip
        model.localIPQueryRequested = false
      }
    }
    .onDisappear {
      presentedSheet = nil
      model.localIPQueryRequested = false
    }
  }

  private var quickActions: some View {
    HStack(spacing: DS.Space.s2) {
      Button {
        model.openSpeedTestWindow()
      } label: {
        Label(tr("网络测速"), systemImage: "gauge.with.dots.needle.67percent")
      }
      .help(tr("测本机宽带、国内分省三网延迟与全球节点"))
      .accessibilityIdentifier("network.tools.speed")
      Button {
        model.openEgressWindow()
      } label: {
        Label(tr("出口与分流"), systemImage: "arrow.triangle.branch")
      }
      .help(tr("检查 VPN 与代理是否生效、各网站从哪个出口出去"))
      .accessibilityIdentifier("network.tools.egress")
    }
  }

  private var toolsMenu: some View {
    Menu {
      if model.settings.canViewNetworkConnections {
        Button {
          model.settings.panelTab = .connections
        } label: {
          Label(PanelTab.connections.title, systemImage: PanelTab.connections.symbol)
        }
      }
      if model.settings.hostsEnabled {
        Button {
          model.openHosts(.manage)
        } label: {
          Label(tr("管理 Hosts"), systemImage: MenuBarItem.hosts.symbol)
        }
      }
      if model.settings.canViewNetworkConnections || model.settings.hostsEnabled {
        Divider()
      }
      Button {
        presentedSheet = .ip
      } label: {
        Label(tr("本机 IP 查询"), systemImage: "globe")
      }
      .accessibilityIdentifier("network.tools.ip")
      Button(action: model.openDNSBenchmarkWindow) {
        Label(tr("DNS 测试"), systemImage: "server.rack")
      }
      .accessibilityIdentifier("network.tools.dns")
      if model.settings.showsPortsInNetwork {
        Button {
          presentedSheet = .ports
        } label: {
          Label(PanelTab.ports.title, systemImage: PanelTab.ports.symbol)
        }
        .accessibilityIdentifier("network.tools.ports")
      }
    } label: {
      HStack(spacing: DS.Space.s1) {
        Text(tr("网络工具"))
        Image(systemName: "chevron.down").imageScale(.small)
      }
    }
    .menuStyle(.button)
    .menuIndicator(.hidden)
    .accessibilityIdentifier("network.tools.menu")
  }
}

/// 顶栏右侧的一组控件：macOS 26 上收进一颗玻璃胶囊，更早的系统直接排开
private struct HeaderControlGroup: ViewModifier {
  func body(content: Content) -> some View {
    if DS.Glass.isAvailable {
      content
        .padding(.leading, DS.Space.s4)
        .padding(.trailing, DS.Space.s2)
        .frame(height: DS.Size.controlHeight)
        .dsGlass(in: Capsule())
    } else {
      content
    }
  }
}

/// 在浅色与深色之间切换；当前跟随系统时，切到与系统相反的那一种
private struct ThemeToggle: View {
  @Environment(AppModel.self) private var model
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    let isDark = colorScheme == .dark
    IconButton(systemName: isDark ? "sun.max" : "moon", help: isDark ? tr("切换到浅色") : tr("切换到深色")) {
      model.settings.appearance = isDark ? .light : .dark
    }
  }
}

struct AppGlyph: View {
  var size: CGFloat = DS.Size.controlHeight

  private static let brandIcon: NSImage =
    Bundle.module.url(forResource: "xstats-logo", withExtension: "png", subdirectory: "Logos")
    .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage

  var body: some View {
    Image(nsImage: Self.brandIcon)
      .resizable()
      .interpolation(.high)
      .frame(width: size, height: size)
      .accessibilityHidden(true)
  }
}
