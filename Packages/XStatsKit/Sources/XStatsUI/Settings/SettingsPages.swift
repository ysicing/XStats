// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import AppKit
import CaptureUI
import HelperShared
import Localization
import Metrics
import SwiftUI
import DockIcons

/// 主窗口里的设置页：与其他页面同样的滚动容器，打开时刷新登录项与辅助工具状态
struct SettingsTabPage<Content: View>: View {
  @Environment(AppModel.self) private var model
  @ViewBuilder var content: Content

  var body: some View {
    PageScroll { content }
      .onAppear {
        model.refreshLaunchAtLogin()
        model.helper.refreshStatus()
      }
  }
}

struct SettingsGroup<Content: View>: View {
  var caption: String?
  @ViewBuilder var content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s2) {
      if let caption {
        Text(caption).dsFont(.xs, weight: .medium).foregroundStyle(DS.Palette.textSecondary)
      }
      VStack(alignment: .leading, spacing: 0) {
        content
      }
      .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
    }
  }
}

/// 分组内的一行，自带内边距与分隔线
struct GroupRow<Content: View>: View {
  var showsDivider = true
  @ViewBuilder var content: Content

  var body: some View {
    VStack(spacing: 0) {
      if showsDivider { HairlineDivider() }
      content
        .padding(.horizontal, DS.Space.s4)
        .padding(.vertical, DS.Space.s3)
    }
  }
}

// MARK: - 通用

struct GeneralSettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var settings = model.settings

    SettingsGroup {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("外观"), subtitle: tr("主窗口与弹窗的配色；菜单栏始终跟随系统")) {
          SegmentedControl(
            selection: $settings.appearance,
            options: AppearanceMode.allCases.map { ($0, $0.title) }
          )
          .frame(width: DS.Size.sidebarWidth + DS.Space.s12)
        }
      }
      GroupRow {
        SettingRow(
          title: tr("登录时启动"), subtitle: model.launchAtLoginError ?? tr("开机后自动在菜单栏显示 XStats")
        ) {
          DSToggle(
            isOn: Binding(
              get: { model.launchAtLoginEnabled },
              set: { model.setLaunchAtLogin($0) }),
            label: tr("登录时启动"))
        }
      }
      GroupRow {
        SettingRow(title: tr("启动时显示主窗口")) {
          DSToggle(isOn: $settings.showMainWindowOnLaunch, label: tr("启动时显示主窗口"))
        }
      }
      GroupRow {
        SettingRow(title: tr("关窗后保留程序坞图标"), subtitle: tr("打开窗口时自动显示图标；关闭后仍可从程序坞与 ⌘Tab 找到 XStats")) {
          DSToggle(isOn: $settings.showDockIcon, label: tr("关窗后保留程序坞图标"))
        }
      }
      GroupRow {
        SettingRow(title: tr("刷新频率"), subtitle: tr("只显示菜单栏时的采样间隔；打开弹窗或主窗口时为 1 秒（进程页 2 秒）")) {
          SegmentedControl(
            selection: $settings.refreshSeconds,
            options: AppSettings.refreshOptions.map { ($0, tr("\($0) 秒")) }
          )
          .frame(width: DS.Size.sidebarWidth + DS.Space.s12)
        }
      }
      GroupRow {
        SettingRow(title: tr("语言"), subtitle: tr("应用 UI 语言")) {
          LanguagePicker(selection: $settings.language)
            .help(tr("立即切换；显示器、应用名称等由系统提供的文字在下次启动时切换"))
        }
      }
      GroupRow {
        SettingRow(title: tr("温度单位")) {
          SegmentedControl(
            selection: $settings.useFahrenheit, options: [(false, "°C"), (true, "°F")]
          )
          .frame(width: DS.Size.sidebarWidth / 2 + DS.Space.s6)
        }
      }
    }

    SettingsGroup {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("快捷键"), icon: "keyboard") {
          Button(tr("管理快捷键")) { model.openShortcutSettings() }
            .buttonStyle(DSButtonStyle(kind: .secondary))
        }
      }
      GroupRow {
        Button {
          model.settings.panelTab = .settingsHelper
        } label: {
          HStack(spacing: DS.Space.s3) {
            Label(tr("辅助工具"), systemImage: "lock.shield")
              .foregroundStyle(DS.Palette.textPrimary)
            Spacer(minLength: DS.Space.s2)
            Text(model.helper.status.title)
              .foregroundStyle(DS.Palette.textSecondary)
            if model.helper.isOutdated
              || (settings.hostsEnabled && model.helper.isReady && !model.helper.canWriteHosts)
            {
              Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(DS.Palette.warning)
            }
            Image(systemName: "chevron.forward")
              .foregroundStyle(DS.Palette.textTertiary)
          }
          .dsFont(.sm)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.helper")
      }
    }
  }
}

// MARK: - 通知

struct NotificationSettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var settings = model.settings
    let alerts = model.alerts

    if alerts.authorization == .denied {
      InfoBanner(icon: "bell.slash", text: tr("XStats 的通知被关闭了，打开的提醒不会显示。"), tone: .warning) {
        Button(tr("打开通知设置")) { alerts.openNotificationSettings() }
          .buttonStyle(DSButtonStyle(kind: .primary))
      }
    }

    SettingsGroup(caption: tr("发生这些状况时发送系统通知，点通知打开对应页面")) {
      GroupRow(showsDivider: false) {
        SettingRow(
          title: tr("新版本更新"), subtitle: tr("后台发现新版本时通知，每个版本仅提醒一次"), icon: "arrow.down.circle"
        ) {
          DSToggle(
            isOn: Binding(
              get: { settings.notifyUpdates },
              set: { enabled in
                settings.notifyUpdates = enabled
                if enabled, alerts.authorization == .unknown { alerts.requestAuthorization() }
              }), label: tr("新版本更新"))
        }
      }
      ForEach(AlertKind.allCases) { kind in
        GroupRow {
          SettingRow(title: kind.title, subtitle: kind.detail, icon: kind.symbol) {
            DSToggle(
              isOn: Binding(
                get: { settings.enabledAlerts.contains(kind) },
                set: { on in
                  if on {
                    settings.enabledAlerts.insert(kind)
                  } else {
                    settings.enabledAlerts.remove(kind)
                  }
                }),
              label: kind.title)
          }
        }
        if kind == .cpuTemperature, settings.enabledAlerts.contains(.cpuTemperature) {
          GroupRow {
            SettingRow(title: tr("过热温度")) {
              SegmentedControl(
                selection: $settings.alertCPUTemperature,
                options: AppSettings.alertTemperatureOptions.map {
                  ($0, Format.temperature(Double($0), fahrenheit: settings.useFahrenheit))
                }
              )
              .frame(width: DS.Size.sidebarWidth + DS.Space.s12)
            }
          }
        }
        if kind == .cpuLoad, settings.enabledAlerts.contains(.cpuLoad) {
          GroupRow {
            SettingRow(title: tr("占用高于")) {
              SegmentedControl(
                selection: $settings.alertCPULoad,
                options: AppSettings.alertLoadOptions.map { ($0, "\($0)%") }
              )
              .frame(width: DS.Size.sidebarWidth + DS.Space.s6)
            }
          }
        }
      }
    }

    SettingsGroup {
      GroupRow(showsDivider: false) {
        SettingRow(
          title: tr("发送测试通知"),
          subtitle: alerts.authorization == .allowed ? tr("确认通知能正常显示") : tr("首次发送时系统会询问是否允许通知")
        ) {
          Button(tr("发送")) { alerts.sendTest() }
            .buttonStyle(DSButtonStyle(kind: .secondary))
        }
      }
    }
    .onAppear { alerts.refreshAuthorization() }
  }
}

// MARK: - 诊断

struct DiagnosticsSettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let diagnostics = model.diagnostics

    SettingsGroup(caption: tr("反馈问题")) {
      GroupRow(showsDivider: false) {
        SystemCheckReportView()
      }
      GroupRow {
        SettingRow(
          title: tr("导出诊断信息"),
          subtitle: tr("打包版本、系统与辅助工具状态、主要设置、最近 3 天的运行日志和最新 5 份崩溃报告，反馈问题时附上；会去掉序列号、IP 与硬件地址")
        ) {
          Button(diagnostics.phase == .collecting ? tr("正在导出…") : tr("导出…")) {
            diagnostics.export(model: model)
          }
          .buttonStyle(DSButtonStyle(kind: .secondary))
          .disabled(diagnostics.phase == .collecting)
        }
      }
      switch diagnostics.phase {
      case .finished(let url):
        GroupRow {
          InfoBanner(
            icon: "checkmark.circle.fill", text: tr("已导出 \(url.lastPathComponent)"), tone: .success
          ) {
            Button(tr("在访达中显示")) { diagnostics.reveal() }
              .buttonStyle(DSButtonStyle(kind: .secondary))
          }
        }
      case .failed(let message):
        GroupRow { InfoBanner(icon: "exclamationmark.triangle.fill", text: message, tone: .error) }
      default:
        EmptyView()
      }
    }
  }
}

// MARK: - 快捷键

/// 点一下开始录制，按下组合键完成；Esc 取消，⌫ 清除
struct ShortcutRecorder: View {
  @Environment(AppModel.self) private var model
  let actionTitle: String
  @Binding var hotKey: HotKey?
  var captureShortcuts: CaptureShortcuts = XStatsCapture.workspace.shortcuts
  @State private var recordingID = UUID()
  @State private var recording = false
  @State private var monitor: Any?
  @State private var recordingWindow: NSWindow?

  var body: some View {
    HStack(spacing: DS.Space.s1) {
      Button {
        recording ? stop() : start()
      } label: {
        Text(verbatim: recording ? tr("按下快捷键…") : hotKey?.display ?? tr("录制快捷键"))
          .dsFont(.sm, weight: hotKey == nil || recording ? .regular : .semibold)
          .monospacedDigit()
          .frame(minWidth: DS.Space.s16 + DS.Space.s12)
      }
      .buttonStyle(DSButtonStyle(kind: recording ? .primary : .secondary))
      .accessibilityLabel(tr("录制快捷键：\(actionTitle)"))
      .accessibilityValue(recording ? tr("按下快捷键…") : hotKey?.display ?? tr("未设置"))
      if hotKey != nil && !recording {
        MiniIconButton(systemName: "xmark.circle.fill", help: tr("清除快捷键：\(actionTitle)")) {
          hotKey = nil
        }
      }
    }
    .onDisappear { stop() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification))
    { _ in stop() }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
      notification in
      if let window = notification.object as? NSWindow, window === recordingWindow { stop() }
    }
  }

  private func start() {
    guard let window = NSApp.keyWindow else { return }
    ShortcutRecordingSession.shared.begin(recordingID, stop: stop)
    recordingWindow = window
    recording = true
    model.isRecordingShortcut = true
    captureShortcuts.setExternalRecording(true)
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard event.window === recordingWindow else {
        stop()
        return event
      }
      switch Int(event.keyCode) {
      case 53:  // Esc
        stop()
      // Delete
      case 51 where event.modifierFlags.intersection([.command, .option, .control]).isEmpty:
        hotKey = nil
        stop()
      default:
        let candidate = HotKey(
          keyCode: event.keyCode, modifiers: event.modifierFlags,
          key: event.charactersIgnoringModifiers ?? "")
        guard candidate.isValid else {
          NSSound.beep()
          return nil
        }
        hotKey = candidate
        stop()
      }
      return nil
    }
  }

  private func stop() {
    ShortcutRecordingSession.shared.end(recordingID)
    if recording {
      model.isRecordingShortcut = false
      captureShortcuts.setExternalRecording(false)
    }
    recording = false
    recordingWindow = nil
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
  }
}

// MARK: - 菜单栏

struct MenuBarSettings: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var itemDrag: MenuBarItemDrag?

  var body: some View {
    @Bindable var settings = model.settings

    MenuBarPreview()

    SettingsGroup(caption: tr("布局")) {
      GroupRow(showsDivider: false) {
        VStack(alignment: .leading, spacing: DS.Space.s3) {
          SettingRow(title: tr("菜单栏图标"), subtitle: settings.menuBarLayout.subtitle) { EmptyView() }
          SegmentedControl(
            selection: $settings.menuBarLayout,
            options: MenuBarLayout.allCases.map { ($0, $0.title) })
        }
      }
    }

    if settings.menuBarLayout == .iconOnly {
      TrioSettings()
    } else {
      SettingsGroup(caption: tr("整体风格")) {
        LazyVGrid(
          columns: [
            GridItem(.flexible(), spacing: DS.Space.s3),
            GridItem(.flexible(), spacing: DS.Space.s3),
          ],
          spacing: DS.Space.s3
        ) {
          ForEach(MenuBarStyle.allCases) { style in
            StyleCard(style: style, isSelected: settings.menuBarStyle == style) {
              settings.menuBarStyle = style
            }
          }
        }
        .padding(DS.Space.s3)
      }

    }

    SettingsGroup(caption: settings.menuBarLayout == .iconOnly ? tr("面板项目") : tr("显示项目")) {
      if settings.menuBarLayout == .combined {
        if settings.customMenuBarPlacementEnabled {
          GroupRow(showsDivider: false) {
            HStack(spacing: DS.Space.s2) {
              Spacer()
              Text(tr("菜单栏"))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 80)
              Text(tr("状态总览"))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 96)
            }
            .dsFont(.xs, weight: .medium)
            .multilineTextAlignment(.center)
            .foregroundStyle(DS.Palette.textSecondary)
          }
        }
      } else {
        GroupRow(showsDivider: false) {
          InfoBanner(
            icon: settings.menuBarLayout == .iconOnly ? "square.grid.2x2" : "hand.draw",
            text: settings.menuBarLayout == .iconOnly
              ? tr("所选项目显示在弹出面板中，原有图标风格会保留。")
              : tr("菜单栏里的图标可以调整顺序：按住 ⌘ 键拖动任意一个，松开后位置会一直保留。新开启的项目由系统安排位置，可能离其他图标较远，拖一下就能挪到一起。"))
        }
      }
      let order =
        (settings.menuBarLayout == .combined ? settings.menuBarOrder : MenuBarItem.allCases)
        .filter {
          model.availableMenuBarItems.contains($0)
            && ($0 != .hosts || !settings.usesIndependentHostsIcon)
        }
      let displayOrder = itemDrag?.previewOrder ?? order
      ForEach(Array(displayOrder.enumerated()), id: \.element) { index, item in
        let moduleEnabled = settings.isModuleEnabled(for: item)
        GroupRow(
          showsDivider: index > 0 || settings.menuBarLayout != .combined
            || settings.customMenuBarPlacementEnabled
        ) {
          VStack(alignment: .leading, spacing: DS.Space.s3) {
            SettingRow(
              title: item.title,
              subtitle: moduleEnabled ? itemSubtitle(item) : tr("尚未启用"),
              icon: item.symbol
            ) {
              HStack(spacing: DS.Space.s2) {
                if settings.menuBarLayout == .combined {
                  SettingsReorderHandle(title: item.title, animateCancellation: !reduceMotion) {
                    itemDrag = MenuBarItemDrag(
                      item: item, order: settings.menuBarOrder,
                      available: model.availableMenuBarItems)
                  } end: {
                    itemDrag = nil
                  }
                  .frame(width: DS.Size.segmentHeight, height: DS.Size.segmentHeight)
                  .help(tr("拖动以调整顺序"))
                  .accessibilityElement(children: .ignore)
                  .accessibilityAddTraits(.isButton)
                  .accessibilityLabel(item.title)
                  .accessibilityAction(named: tr("将\(item.title)向前移动")) {
                    settings.moveMenuBarItem(item, by: -1, among: model.availableMenuBarItems)
                  }
                  .accessibilityAction(named: tr("将\(item.title)向后移动")) {
                    settings.moveMenuBarItem(item, by: 1, among: model.availableMenuBarItems)
                  }
                }
                if settings.menuBarLayout == .combined, settings.customMenuBarPlacementEnabled {
                  Toggle(
                    isOn: Binding(
                      get: { settings.isEnabled(item) },
                      set: { settings.setEnabled(item, $0) })
                  ) {
                    Text(item.title) + Text(" · ") + Text(tr("菜单栏"))
                  }
                  .toggleStyle(.checkbox)
                  .labelsHidden()
                  .frame(width: 80)
                  Toggle(
                    isOn: Binding(
                      get: {
                        settings.combinedOverviewItems.contains(item)
                          && settings.isModuleEnabled(for: item)
                      },
                      set: { settings.setOverviewEnabled(item, $0) })
                  ) {
                    Text(item.title) + Text(" · ") + Text(tr("状态总览"))
                  }
                  .toggleStyle(.checkbox)
                  .labelsHidden()
                  .frame(width: 96)
                } else {
                  DSToggle(
                    isOn: Binding(
                      get: { settings.isEnabled(item) },
                      set: { settings.setEnabled(item, $0) }), label: item.title
                  )
                  .help(itemVisibilityHelp(item))
                }
              }
            }
            if moduleEnabled {
              if settings.isEnabled(item) {
                if settings.menuBarLayout != .iconOnly || item == .network {
                  ItemStyleRow(item: item)
                }
                if settings.menuBarLayout != .iconOnly, item == .aiUsage,
                  !model.aiUsage.availableMenuBarQuotaProviders.isEmpty
                {
                  AIQuotaMenuBarSelection()
                    .padding(.leading, DS.Size.iconStandalone + DS.Space.s3)
                }
              }
              if settings.customPopoverContentEnabled, !item.popoverSections.isEmpty,
                settings.isEnabled(item)
                  || (settings.menuBarLayout == .combined
                    && settings.orderedOverviewItems.contains(item))
              {
                PopoverSectionPicker(item: item)
              }
            }
          }
        }
        .opacity(itemDrag?.item == item ? 0 : 1)
        .onDrop(
          of: [SettingsReorderHandle.pasteboardType.rawValue],
          delegate: MenuBarItemDropDelegate(item: item, drag: $itemDrag) { draft in
            guard settings.menuBarLayout == .combined,
              let updated = draft.orderToCommit(
                current: settings.menuBarOrder, available: model.availableMenuBarItems)
            else { return false }
            settings.setMenuBarOrder(updated)
            return true
          }
        )
      }
      .dsSelectionAnimation(DS.Motion.usageSelection, value: displayOrder)
    }
    .onChange(of: settings.menuBarOrder) { itemDrag = nil }
    .onChange(of: settings.menuBarLayout) { itemDrag = nil }
    .onChange(of: model.availableMenuBarItems) { itemDrag = nil }
    .onChange(of: model.isMainWindowVisible) {
      if !model.isMainWindowVisible { itemDrag = nil }
    }
    .onDisappear { itemDrag = nil }

    SettingsGroup(caption: tr("高级")) {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("程序坞图标")) {
          DockIconPicker(
            selection: $settings.dockIconStyle,
            includesAutomatic: settings.menuBarLayout == .iconOnly)
        }
      }
      if settings.menuBarLayout != .iconOnly {
        GroupRow {
          SettingRow(title: tr("数值位置"), subtitle: tr("适用于双行文字及图形旁的双行文字")) {
            SegmentedControl(
              selection: $settings.menuBarValueOnTop,
              options: [(true, tr("上方")), (false, tr("下方"))]
            )
            .fixedSize()
          }
        }
      }
      GroupRow {
        SettingRow(
          title: tr("自定义弹窗内容"),
          subtitle: tr("选择各指标弹窗显示的内容，并调整排列顺序。")
        ) {
          DSToggle(isOn: $settings.customPopoverContentEnabled, label: tr("自定义弹窗内容"))
        }
      }
      if settings.menuBarLayout == .combined {
        GroupRow {
          SettingRow(
            title: tr("点击指标打开详情"), subtitle: tr("右键菜单可打开状态总览")
          ) {
            DSToggle(
              isOn: $settings.combinedItemDetailsEnabled, label: tr("点击指标打开详情"))
          }
        }
        GroupRow {
          SettingRow(title: tr("自定义展示位置")) {
            DSToggle(
              isOn: $settings.customMenuBarPlacementEnabled, label: tr("自定义展示位置"))
          }
        }
        GroupRow {
          SettingRow(title: tr("项目间距"), subtitle: tr("调整合并菜单栏中各项目之间的距离")) {
            Picker(tr("项目间距"), selection: $settings.menuBarItemSpacing) {
              ForEach(AppSettings.menuBarSpacingOptions, id: \.self) { value in
                Text(verbatim: value.formatted(.number.locale(L10n.locale)) + " pt").tag(value)
              }
            }
            .labelsHidden()
            .fixedSize()
          }
        }
      }
      if settings.menuBarLayout != .iconOnly {
        GroupRow {
          SettingRow(
            title: tr("高负载时着色"),
            subtitle: tr("占用偏高或电量偏低时用橙色、红色提示；电量 ≤20% 为橙色，≤10% 为红色")
          ) {
            DSToggle(isOn: $settings.colorizeHighLoad, label: tr("高负载时着色"))
          }
        }
      }
      GroupRow {
        SettingRow(title: tr("占用着色灵敏度"), subtitle: settings.loadSensitivity.detail) {
          SegmentedControl(
            selection: $settings.loadSensitivity,
            options: LoadSensitivity.allCases.map { ($0, $0.title) }
          )
          .fixedSize()
        }
      }
      if settings.menuBarLayout != .iconOnly {
        GroupRow {
          SettingRow(
            title: tr("蓝牙设备电量低时提示"),
            subtitle: tr("键盘、鼠标、耳机等低于 20% 时，在菜单栏的电池项目旁显示该设备的图标与电量；需要开启电池项目")
          ) {
            DSToggle(isOn: $settings.bluetoothLowBatteryInMenuBar, label: tr("蓝牙设备电量低时提示"))
          }
        }
      }
    }
  }

  /// 没有电池的 Mac 上，电池项目改为显示蓝牙设备电量
  private func itemSubtitle(_ item: MenuBarItem) -> String {
    item == .battery && model.store.battery == nil
      ? tr("这台 Mac 没有电池：菜单栏显示电量最低的蓝牙设备，弹窗只列蓝牙设备")
      : item.subtitle
  }

  private func itemVisibilityHelp(_ item: MenuBarItem) -> String {
    switch item {
    case .hosts: tr("在菜单栏显示\(item.title)")
    case .display: tr("只显示信息，参数控制在功能设置中启用")
    case .battery: tr("仅显示电池信息，采集在功能设置中启用")
    default: tr("加入菜单栏时会同时启用功能")
    }
  }

}

/// 菜单栏服务多选与数据来源开关独立，未知服务也能保留选择。
struct AIQuotaMenuBarSelection: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var providerDrag: AIQuotaProviderDrag?

  var body: some View {
    let limit = AppSettings.aiMenuBarProviderLimit.formatted(.number.locale(L10n.locale))
    let selected = model.settings.orderedAIMenuBarProviders
    let available = model.aiUsage.availableMenuBarQuotaProviders
    let providers =
      (providerDrag?.previewOrder ?? selected)
      + available.filter { !model.settings.aiMenuBarProviders.contains($0) }
    VStack(alignment: .leading, spacing: DS.Space.s2) {
      Text(tr("在菜单栏显示（最多 \(limit) 个）"))
        .dsFont(.xs).foregroundStyle(DS.Palette.textSecondary)
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 180), spacing: DS.Space.s4, alignment: .leading)],
        alignment: .leading, spacing: DS.Space.s3
      ) {
        ForEach(providers, id: \.self) { provider in
          HStack(spacing: DS.Space.s2) {
            Toggle(
              isOn: Binding(
                get: { model.settings.aiMenuBarProviders.contains(provider) },
                set: { enabled in
                  if enabled {
                    guard
                      model.settings.aiMenuBarProviders.count < AppSettings.aiMenuBarProviderLimit
                    else { return }
                    model.settings.aiMenuBarProviders.insert(provider)
                  } else {
                    model.settings.aiMenuBarProviders.remove(provider)
                  }
                })
            ) {
              Label {
                Text(AIServiceBrand.menuBarTitle(provider))
                  .fixedSize(horizontal: false, vertical: true)
              } icon: {
                if let name = AIServiceBrand.logoName(provider),
                  let logo = LogoCache.shared.image(named: name, template: true)
                {
                  Image(nsImage: logo).resizable().scaledToFit().frame(width: 14, height: 14)
                } else {
                  Image(systemName: "sparkles")
                }
              }
            }
            .toggleStyle(.checkbox)
            .dsFont(.sm)
            .accessibilityLabel(AIServiceBrand.menuBarTitle(provider))
            .disabled(
              !model.settings.aiMenuBarProviders.contains(provider)
                && selected.count >= AppSettings.aiMenuBarProviderLimit)
            Spacer(minLength: 0)
            if selected.count > 1, selected.contains(provider) {
              SettingsReorderHandle(
                title: AIServiceBrand.menuBarTitle(provider), animateCancellation: !reduceMotion
              ) {
                providerDrag = AIQuotaProviderDrag(
                  provider: provider, order: model.settings.orderedAIMenuBarProviders)
              } end: {
                providerDrag = nil
              }
              .frame(width: DS.Size.segmentHeight, height: DS.Size.segmentHeight)
              .help(tr("拖动以调整顺序"))
              .accessibilityElement(children: .ignore)
              .accessibilityAddTraits(.isButton)
              .accessibilityLabel(AIServiceBrand.menuBarTitle(provider))
              .accessibilityAction(
                named: tr("将\(AIServiceBrand.menuBarTitle(provider))向前移动")
              ) {
                move(provider, by: -1)
              }
              .accessibilityAction(
                named: tr("将\(AIServiceBrand.menuBarTitle(provider))向后移动")
              ) {
                move(provider, by: 1)
              }
            }
          }
          .contentShape(Rectangle())
          .opacity(providerDrag?.provider == provider ? 0 : 1)
          .onDrop(
            of: [SettingsReorderHandle.pasteboardType.rawValue],
            delegate: AIQuotaProviderDropDelegate(provider: provider, drag: $providerDrag) {
              draft in
              guard
                let order = draft.orderToCommit(
                  current: model.settings.orderedAIMenuBarProviders)
              else { return false }
              return model.settings.setAIMenuBarProviderOrder(order)
            })
        }
      }
      .dsSelectionAnimation(DS.Motion.usageSelection, value: providers)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .onChange(of: selected) { providerDrag = nil }
    .onChange(of: available) { providerDrag = nil }
    .onChange(of: model.isMainWindowVisible) {
      if !model.isMainWindowVisible { providerDrag = nil }
    }
    .onDisappear { providerDrag = nil }
  }

  private func move(_ provider: String, by offset: Int) {
    var order = model.settings.orderedAIMenuBarProviders
    guard let source = order.firstIndex(of: provider),
      order.indices.contains(source + offset)
    else { return }
    order.swapAt(source, source + offset)
    model.settings.setAIMenuBarProviderOrder(order)
  }
}

/// 单个项目自己的菜单栏风格：网速有自己的三种样式；其他项目默认跟随整体，也可以单独选一种。
/// 旁边用实时数据画出这一项现在在菜单栏里的样子；网络附加选项共用标签列，适应不同语言的标签长度。
private struct ItemStyleRow: View {
  @Environment(\.isSnapshot) private var isSnapshot
  @Environment(AppModel.self) private var model
  @Environment(\.colorScheme) private var colorScheme
  let item: MenuBarItem

  var body: some View {
    @Bindable var settings = model.settings
    Grid(alignment: .leading, horizontalSpacing: DS.Space.s3, verticalSpacing: DS.Space.s3) {
      if settings.menuBarLayout != .iconOnly {
        GridRow {
          Text(tr("菜单栏风格"))
            .dsFont(.xs)
            .foregroundStyle(DS.Palette.textSecondary)
            .fixedSize()
          HStack(spacing: DS.Space.s3) {
            if item == .network {
              Picker(tr("菜单栏风格"), selection: $settings.networkStyle) {
                ForEach(NetworkMenuStyle.allCases) { style in
                  Text(style.title).tag(style)
                }
              }
              .pickerStyle(.menu)
              .labelsHidden()
              .fixedSize()
            } else {
              let inheritedStyle = settings.menuBarStyle.resolved(for: item)
              Picker(
                tr("菜单栏风格"),
                selection: Binding(
                  get: { settings.styleOverrides[item] },
                  set: { settings.setStyleOverride($0, for: item) })
              ) {
                Text(tr("跟随整体（\(inheritedStyle.title)）")).tag(MenuBarStyle?.none)
                Divider()
                ForEach(MenuBarStyle.options(for: item)) { style in
                  Text(style.title).tag(MenuBarStyle?.some(style))
                }
              }
              .pickerStyle(.menu)
              .labelsHidden()
              .fixedSize()
            }
            // 窗口关闭后不再读取实时模型，解除 SwiftUI 对采样数据的观察。
            if model.isMainWindowVisible || isSnapshot { preview }
            Spacer(minLength: 0)
          }
        }
      }
      if item == .network {
        if settings.menuBarLayout != .iconOnly && settings.networkStyle == .dots {
          GridRow(alignment: .firstTextBaseline) {
            Text(tr("圆点颜色"))
              .dsFont(.xs)
              .foregroundStyle(DS.Palette.textSecondary)
              .fixedSize()
            NetworkMenuColorControls(
              colors: $settings.networkMenuColors,
              uploadTitle: tr("上传"), downloadTitle: tr("下载"), resetTitle: tr("恢复默认"))
          }
        }
        GridRow {
          Text(tr("IP 归属地"))
            .dsFont(.xs)
            .foregroundStyle(DS.Palette.textSecondary)
            .fixedSize()
          HStack(spacing: DS.Space.s3) {
            Picker(tr("IP 归属地"), selection: $settings.networkLocationStyle) {
              ForEach(NetworkLocationStyle.allCases) { style in
                Text(style.title).tag(style)
              }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            .disabled(!settings.publicIPLookup)
            Spacer(minLength: 0)
          }
        }
        .help(tr("与网络详情中的 IP 归属地共用查询结果和刷新，不额外联网。需开启公网 IP 查询。"))
      }
    }
    .padding(.leading, DS.Size.iconStandalone + DS.Space.s3)
  }

  /// 这一项按当前风格、实时读数画出来的样子，底色跟随浅色 / 深色外观
  private var preview: some View {
    let settings = model.settings
    let image = MenuBarRenderer.image(
      reading: MenuBarReading(model: model, items: [item]), items: [item],
      style: { settings.style(for: $0) }, networkStyle: settings.networkStyle,
      networkColors: settings.networkMenuColors,
      colorizeHighLoad: settings.colorizeHighLoad, fahrenheit: settings.useFahrenheit,
      itemGap: CGFloat(settings.menuBarItemSpacing), valueOnTop: settings.menuBarValueOnTop,
      loadSensitivity: settings.loadSensitivity)
    return Image(nsImage: MenuBarRenderer.preview(image, dark: colorScheme == .dark))
      .padding(.horizontal, DS.Space.s3)
      .frame(height: DS.Size.segmentHeight + DS.Space.s1)
      .background(DS.Palette.track, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
      .accessibilityLabel(tr("该项目在菜单栏里的实时效果"))
  }
}

/// 窄窗口和长译文将恢复按钮放到下一行，颜色选择仍与网络选项共用标签列。
struct NetworkMenuColorControls: View {
  @Binding var colors: NetworkMenuColors
  let uploadTitle: String
  let downloadTitle: String
  let resetTitle: String

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: DS.Space.s3) {
        pickers
        reset
      }
      VStack(alignment: .leading, spacing: DS.Space.s2) {
        pickers
        reset
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .controlSize(.small)
  }

  private var pickers: some View {
    HStack(spacing: DS.Space.s3) {
      ColorPicker(
        uploadTitle,
        selection: Binding(
          get: { Color(nsColor: colors.uploadColor) },
          set: { if let rgb = NetworkMenuColors.rgb(NSColor($0)) { colors.upload = rgb } }),
        supportsOpacity: false)
      ColorPicker(
        downloadTitle,
        selection: Binding(
          get: { Color(nsColor: colors.downloadColor) },
          set: { if let rgb = NetworkMenuColors.rgb(NSColor($0)) { colors.download = rgb } }),
        supportsOpacity: false)
    }
    .fixedSize()
  }

  private var reset: some View {
    Button(resetTitle) { colors = NetworkMenuColors() }
      .disabled(colors == NetworkMenuColors())
      .fixedSize()
  }
}

/// 每个指标独立排列，隐藏内容仍留在列表中，便于恢复原位。
struct PopoverSectionPicker: View {
  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State var isExpanded = false
  @State private var sectionDrag: PopoverSectionDrag?
  let item: MenuBarItem

  var body: some View {
    let settings = model.settings
    let order = settings.editablePopoverSections(
      for: item, hasBattery: model.store.battery != nil, supportsFans: model.store.supportsFans)
    let visibleCount = order.filter { settings.isVisible($0) }.count
    let displayOrder = sectionDrag?.previewOrder ?? order
    VStack(alignment: .leading, spacing: DS.Space.s2) {
      HStack(alignment: .firstTextBaseline, spacing: DS.Space.s3) {
        Button {
          DS.Motion.select { isExpanded.toggle() }
        } label: {
          HStack(spacing: DS.Space.s2) {
            Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
              .font(.system(size: DS.TextSize.xs.rawValue, weight: .semibold))
              .accessibilityHidden(true)
            Text(tr("弹窗内容")).fontWeight(.medium)
            Text(
              tr(
                "已显示 \(visibleCount.formatted(.number.locale(L10n.locale))) / \(order.count.formatted(.number.locale(L10n.locale))) 项"
              )
            )
            .foregroundStyle(DS.Palette.textSecondary)
            .monospacedDigit()
          }
          .fixedSize(horizontal: false, vertical: true)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? tr("已展开") : tr("已收起"))
        Spacer(minLength: 0)
        if isExpanded {
          Button(tr("恢复默认顺序")) {
            DS.Motion.select { settings.resetPopoverSectionOrder(for: item) }
          }
          .buttonStyle(.borderless)
          .fixedSize(horizontal: false, vertical: true)
          .disabled(settings.popoverSectionOrders[item] == nil)
        }
      }
      .dsFont(.xs)
      if isExpanded {
        VStack(spacing: 0) {
          ForEach(Array(displayOrder.enumerated()), id: \.element) { index, section in
            HStack(spacing: DS.Space.s3) {
              SettingsReorderHandle(title: section.title, animateCancellation: !reduceMotion) {
                sectionDrag = PopoverSectionDrag(section: section, order: order)
              } end: {
                sectionDrag = nil
              }
              .frame(width: DS.Size.iconStandalone, height: DS.Size.segmentHeight)
              .help(tr("拖动以调整顺序"))
              .accessibilityHidden(true)
              Toggle(
                isOn: Binding(
                  get: { settings.isVisible(section) },
                  set: { settings.setVisible(section, $0) })
              ) {
                Text(section.title).fixedSize(horizontal: false, vertical: true)
              }
              .toggleStyle(.checkbox)
              Spacer(minLength: 0)
              HStack(spacing: 0) {
                Button {
                  DS.Motion.select {
                    settings.movePopoverSection(section, for: item, by: -1, among: order)
                  }
                } label: {
                  Image(systemName: "arrow.up")
                    .frame(width: DS.Size.segmentHeight, height: DS.Size.segmentHeight)
                }
                .help(tr("将\(section.title)向前移动"))
                .accessibilityLabel(tr("将\(section.title)向前移动"))
                .disabled(index == 0)
                Button {
                  DS.Motion.select {
                    settings.movePopoverSection(section, for: item, by: 1, among: order)
                  }
                } label: {
                  Image(systemName: "arrow.down")
                    .frame(width: DS.Size.segmentHeight, height: DS.Size.segmentHeight)
                }
                .help(tr("将\(section.title)向后移动"))
                .accessibilityLabel(tr("将\(section.title)向后移动"))
                .disabled(index == order.count - 1)
              }
              .buttonStyle(.borderless)
              .controlSize(.small)
              .background(DS.Palette.track, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            }
            .dsFont(.xs)
            .padding(.horizontal, DS.Space.s3)
            .padding(.vertical, DS.Space.s2)
            .contentShape(Rectangle())
            .opacity(sectionDrag?.section == section ? 0 : 1)
            .onDrop(
              of: [SettingsReorderHandle.pasteboardType.rawValue],
              delegate: PopoverSectionDropDelegate(section: section, drag: $sectionDrag) { draft in
                let currentOrder = settings.editablePopoverSections(
                  for: item, hasBattery: model.store.battery != nil,
                  supportsFans: model.store.supportsFans)
                guard let offset = draft.offset(in: currentOrder)
                else {
                  return false
                }
                settings.movePopoverSection(
                  draft.section, for: item, by: offset, among: currentOrder)
                return true
              }
            )
            .overlay(alignment: .bottom) {
              if index < order.count - 1 {
                HairlineDivider().padding(.horizontal, DS.Space.s3)
              }
            }
          }
        }
        // 只在顺序变化时移动稳定标识的行；采样刷新与显示勾选不触发布局动画。
        .dsSelectionAnimation(DS.Motion.usageSelection, value: displayOrder)
        .background(DS.Palette.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.md))
        .overlay {
          RoundedRectangle(cornerRadius: DS.Radius.md)
            .strokeBorder(DS.Palette.border, lineWidth: DS.Size.stroke)
        }
        .transition(.opacity)
      }
    }
    .foregroundStyle(DS.Palette.textPrimary)
    .dsSelectionAnimation(DS.Motion.quick, value: isExpanded)
    .frame(maxWidth: DS.Size.settingsListWidth, alignment: .leading)
    .padding(.leading, DS.Size.iconStandalone + DS.Space.s3)
    .frame(maxWidth: .infinity, alignment: .leading)
    .onChange(of: order) { sectionDrag = nil }
    .onChange(of: isExpanded) { if !isExpanded { sectionDrag = nil } }
    .onDisappear { sectionDrag = nil }
  }
}

private struct StyleCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.colorScheme) private var colorScheme
  let style: MenuBarStyle
  let isSelected: Bool
  let action: () -> Void
  @State private var hovering = false

  /// 风扇标签比“0”宽，能直接看出两种双行风格的对齐差异。
  private var isStacked: Bool { style == .stacked || style == .stackedCenter }
  private var previewItems: [MenuBarItem] {
    isStacked ? [.cpu, .memory, .fan] : [.cpu, .memory, .gpu]
  }
  private var previewReading: MenuBarReading {
    guard isStacked else { return .sample }
    var reading = MenuBarReading.sample
    reading.fanRPM = 0
    return reading
  }

  var body: some View {
    let sample = MenuBarRenderer.image(
      reading: previewReading, items: previewItems,
      style: { _ in style }, networkStyle: model.settings.networkStyle,
      networkColors: model.settings.networkMenuColors,
      colorizeHighLoad: false, fahrenheit: model.settings.useFahrenheit,
      valueOnTop: model.settings.menuBarValueOnTop)
    Button(action: action) {
      VStack(alignment: .leading, spacing: DS.Space.s2) {
        // 预览按原尺寸显示，超出卡片宽度时等比缩小，保证各卡片对齐
        Image(nsImage: MenuBarRenderer.preview(sample, dark: colorScheme == .dark))
          .resizable()
          .aspectRatio(contentMode: .fit)
          .frame(maxWidth: sample.size.width, maxHeight: sample.size.height)
          .padding(.horizontal, DS.Space.s2)
          .frame(maxWidth: .infinity)
          .frame(height: DS.Size.controlHeight + DS.Space.s2)
          .background(DS.Palette.track, in: RoundedRectangle(cornerRadius: DS.Radius.sm))

        HStack(spacing: DS.Space.s1) {
          Text(style.title).dsFont(.sm, weight: .semibold).foregroundStyle(DS.Palette.textPrimary)
          Spacer()
          if isSelected {
            Image(systemName: "checkmark.circle.fill")
              .font(.system(size: DS.TextSize.sm.rawValue))
              .foregroundStyle(DS.Palette.primary)
          }
        }
        Text(style.detail)
          .dsFont(.xs)
          .foregroundStyle(DS.Palette.textSecondary)
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
          .frame(
            maxWidth: .infinity, minHeight: DS.TextSize.xs.rawValue * 3, alignment: .topLeading)
      }
      .padding(DS.Space.s2)
      .background(
        hovering && !isSelected ? DS.Palette.surfaceHover : Color.clear,
        in: RoundedRectangle(cornerRadius: DS.Radius.md)
      )
      .overlay(
        RoundedRectangle(cornerRadius: DS.Radius.md)
          .strokeBorder(
            isSelected ? DS.Palette.primary : DS.Palette.border,
            lineWidth: isSelected ? DS.Size.chartLine : DS.Size.stroke)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { hovering = $0 }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

private struct MenuBarPreview: View {
  @Environment(\.isSnapshot) private var isSnapshot
  @Environment(AppModel.self) private var model

  var body: some View {
    if model.isMainWindowVisible || isSnapshot {
      visiblePreview
    }
  }

  private var visiblePreview: some View {
    let image = MenuBarRenderer.image(for: model)
    return VStack(alignment: .leading, spacing: DS.Space.s2) {
      Text(tr("当前效果（实时数据）")).dsFont(.xs, weight: .medium).foregroundStyle(DS.Palette.textSecondary)
      // 实时图标宽度会随启用的项目变化；并排时两张预览可能撑出设置页。
      VStack(spacing: DS.Space.s2) {
        preview(image: previewImage(image, dark: false), dark: false)
        preview(image: previewImage(image, dark: true), dark: true)
      }
    }
  }

  private func previewImage(_ fallback: NSImage, dark: Bool) -> NSImage {
    guard model.settings.menuBarLayout == .iconOnly else { return fallback }
    return TrioIconRenderer.image(
      reading: TrioReading(model: model), configuration: model.settings.trio, dark: dark)
  }

  private func preview(image: NSImage, dark: Bool) -> some View {
    GeometryReader { geometry in
      ScrollView(.horizontal) {
        HStack {
          Spacer(minLength: DS.Space.s2)
          Image(nsImage: MenuBarRenderer.preview(image, dark: dark))
          Spacer(minLength: DS.Space.s2)
        }
        .frame(minWidth: geometry.size.width)
        .frame(height: DS.Size.controlHeight + DS.Space.s2)
      }
      .scrollIndicators(.hidden)
    }
    .frame(height: DS.Size.controlHeight + DS.Space.s2)
    .background(
      dark ? Color(nsColor: NSColor(hex: 0x1F2937)) : Color(nsColor: NSColor(hex: 0xE5E7EB)),
      in: RoundedRectangle(cornerRadius: DS.Radius.md)
    )
    .accessibilityLabel(dark ? tr("深色菜单栏预览") : tr("浅色菜单栏预览"))
  }
}

// MARK: - 网络

struct NetworkSettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var settings = model.settings

    SettingsGroup(caption: tr("连接探测")) {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("定时探测网络"), subtitle: tr("网络详情打开时每秒 ping 一次，通了是绿格、不通是红格，显示最近 60 次")) {
          DSToggle(isOn: $settings.probeEnabled, label: tr("定时探测网络"))
        }
      }
      GroupRow {
        SettingRow(title: tr("探测目标"), subtitle: tr("国内网络建议选阿里云或腾讯；选路由器只检测本地连接")) {
          Picker(tr("探测目标"), selection: $settings.probeTarget) {
            ForEach(ProbeTarget.allCases) { target in
              Text(target.title).tag(target)
            }
          }
          .pickerStyle(.menu)
          .labelsHidden()
          .fixedSize()
        }
      }
      .disabled(!settings.probeEnabled)
      GroupRow {
        SettingRow(
          title: tr("后台低频探测"),
          subtitle: tr(
            "详情关闭时，菜单栏显示网络项期间每 \(NetworkController.backgroundProbeSeconds) 秒探测一次，打开详情就能看到最近的连接情况；关闭后只在打开详情时探测，更省电"
          )
        ) {
          DSToggle(isOn: $settings.probeInBackground, label: tr("后台低频探测"))
        }
      }
      .disabled(!settings.probeEnabled)
    }

    SettingsGroup(caption: tr("公网 IP")) {
      GroupRow(showsDivider: false) {
        SettingRow(
          title: tr("查询公网 IP"),
          subtitle: tr(
            "打开网络详情时向 Cloudflare（1.1.1.1）或 ipify 查询一次公网地址，10 分钟内不重复请求；归属地、ASN、网络类型与纯净度由这台 Mac 直接向 cleanip.io 查询，只发送公网地址"
          )
        ) {
          DSToggle(isOn: $settings.publicIPLookup, label: tr("查询公网 IP"))
        }
      }
    }

    InfoBanner(
      icon: "lock.shield", text: tr("修改 DNS 需要管理员权限：已安装辅助工具时直接修改，否则每次弹出系统授权框。"), tone: .neutral)
  }
}

// MARK: - 散热与防休眠

/// 放在“风扇”页底部
struct FanSafetySettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var settings = model.settings

    SettingsGroup(caption: tr("风扇设置")) {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("安全温度"), subtitle: tr("自定义转速时，CPU 达到该温度自动恢复系统控制")) {
          SegmentedControl(
            selection: $settings.fanSafetyTemperature,
            options: AppSettings.fanSafetyOptions.map { ($0, "\($0)°C") }
          )
          .frame(width: DS.Size.sidebarWidth + DS.Space.s12)
        }
      }
    }
  }
}

/// 放在“防休眠”页底部
struct LidBatterySettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var settings = model.settings

    SettingsGroup(caption: tr("低电量保护")) {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("低电量时停止防休眠")) {
          DSToggle(isOn: $settings.keepAwakeStopOnLowBattery, label: tr("低电量时停止防休眠"))
        }
      }
      GroupRow {
        SettingRow(title: tr("电量下限"), subtitle: tr("用于合盖运行保护和低电量停止防休眠")) {
          SegmentedControl(
            selection: $settings.lidModeBatteryFloor,
            options: AppSettings.batteryFloorOptions.map { ($0, "\($0)%") }
          )
          .frame(width: DS.Size.sidebarWidth + DS.Space.s12)
        }
      }
    }
  }
}

// MARK: - 辅助工具

struct HelperSettings: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    let helper = model.helper
    let unavailableReason: String? =
      if case .unavailable(let reason) = helper.status { reason } else { nil }

    SettingsGroup {
      GroupRow(showsDivider: false) {
        SettingRow(
          title: tr("XStats 辅助工具"), subtitle: tr("以系统权限运行的后台服务，只接受本应用的请求"), icon: "lock.shield"
        ) {
          StatusBadge(text: helper.status.title, tone: tone(helper.status))
        }
      }
      GroupRow {
        VStack(alignment: .leading, spacing: DS.Space.s2) {
          Text(tr("它只做这几件事")).dsFont(.sm, weight: .medium).foregroundStyle(DS.Palette.textPrimary)
          CapabilityLine(text: tr("设置风扇目标转速，或恢复系统自动控制"))
          CapabilityLine(text: tr("开启 / 关闭“合盖不睡眠”（等同 pmset disablesleep）"))
          CapabilityLine(text: tr("刷新 DNS 缓存、释放内存、为网络服务设置 DNS 服务器"))
          if model.settings.hostsEnabled {
            CapabilityLine(text: tr("管理 Hosts"))
          }
          CapabilityLine(text: tr("应用退出或断开连接时，自动恢复风扇与睡眠设置"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      GroupRow {
        HStack(spacing: DS.Space.s2) {
          switch helper.status {
          case .notInstalled:
            Button(tr("安装辅助工具")) { helper.install() }
              .buttonStyle(DSButtonStyle(kind: .primary))
          case .requiresApproval:
            Button(tr("打开登录项设置")) { helper.openLoginItemsSettings() }
              .buttonStyle(DSButtonStyle(kind: .primary))
            Button(tr("卸载")) { Task { await helper.uninstall() } }
              .buttonStyle(DSButtonStyle(kind: .secondary))
          case .enabled:
            Button(tr("卸载辅助工具")) { Task { await helper.uninstall() } }
              .buttonStyle(DSButtonStyle(kind: .secondary))
          case .unavailable:
            EmptyView()
          }
          Button(tr("刷新状态")) { helper.refreshStatus() }
            .buttonStyle(DSButtonStyle(kind: .ghost))
          Spacer()
        }
        .disabled(helper.isWorking || helper.isResolvingIdentity)
      }
    }

    // 不可用原因统一用错误提示展示，操作错误和签名说明不再重复同一原因。
    if let reason = unavailableReason {
      InfoBanner(icon: "exclamationmark.triangle.fill", text: reason, tone: .error)
    }
    if helper.canInstall,
      helper.isOutdated || (model.settings.hostsEnabled && helper.isReady && !helper.canWriteHosts)
    {
      InfoBanner(
        icon: "arrow.triangle.2.circlepath", text: HelperClient.outdatedMessage, tone: .warning
      ) {
        Button(tr("重新安装")) { Task { await helper.reinstall() } }
          .buttonStyle(DSButtonStyle(kind: .primary))
          .disabled(helper.isWorking)
      }
    }
    if let error = helper.lastError, error != unavailableReason {
      InfoBanner(icon: "exclamationmark.triangle.fill", text: error, tone: .error)
    }
    if helper.canInstall {
      InfoBanner(icon: "checkmark.seal", text: tr("已使用 Developer ID 签名"), tone: .success)
    } else if !helper.isResolvingIdentity, unavailableReason != HelperClient.signingMessage {
      InfoBanner(icon: "info.circle", text: HelperClient.signingMessage, tone: .neutral)
    }
  }

  private func tone(_ status: HelperClient.Status) -> Tone {
    switch status {
    case .enabled: .success
    case .requiresApproval: .warning
    case .notInstalled: .neutral
    case .unavailable: .error
    }
  }
}

private struct CapabilityLine: View {
  let text: String

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: DS.Space.s2) {
      Image(systemName: "checkmark")
        .font(.system(size: DS.TextSize.xs.rawValue, weight: .bold))
        .foregroundStyle(DS.Palette.success)
      Text(text).dsFont(.sm).foregroundStyle(DS.Palette.textSecondary)
    }
  }
}

// MARK: - 关于

struct AboutSettings: View {
  @State private var legalDocument: LegalDocument?

  private static let codeIcon =
    Bundle.module.url(forResource: "51code", withExtension: "png", subdirectory: "Logos")
    .flatMap { NSImage(contentsOf: $0) }

  var body: some View {
    let version =
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? tr("开发版")
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

    SettingsGroup {
      GroupRow(showsDivider: false) {
        HStack(spacing: DS.Space.s4) {
          AppGlyph(size: DS.Space.s12)
          VStack(alignment: .leading, spacing: DS.Space.s1) {
            Text("XStats").dsFont(.lg, weight: .semibold).foregroundStyle(DS.Palette.textPrimary)
            Text(verbatim: tr("版本 \(version)\(build.map { " (\($0))" } ?? "")"))
              .dsFont(.sm)
              .foregroundStyle(DS.Palette.textSecondary)
          }
          Spacer()
        }
      }
      GroupRow {
        Text(tr("开源的 macOS 原生系统监控工具箱，支持自定义菜单栏、AI 用量统计、应用管理、命令栏和启动台等，并集成 Mole。"))
          .dsFont(.sm)
          .foregroundStyle(DS.Palette.textSecondary)
          .multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }

    UpdateSettings()
    DiagnosticsSettings()

    SettingsGroup(caption: tr("更多应用")) {
      GroupRow(showsDivider: false) {
        HStack(spacing: DS.Space.s3) {
          if let icon = Self.codeIcon {
            Image(nsImage: icon)
              .resizable()
              .scaledToFit()
              .frame(width: DS.Space.s12, height: DS.Space.s12)
              .accessibilityHidden(true)
          }
          SettingRow(
            title: "51Code",
            subtitle: tr("轻量开源的 Git 桌面客户端，Sourcetree 的开源替代。")
          ) {
            Button {
              if let url = URL(string: "https://github.com/ysicing/51code") {
                NSWorkspace.shared.open(url)
              }
            } label: {
              Label(tr("了解更多"), systemImage: "arrow.up.right.square")
            }
            .buttonStyle(DSButtonStyle(kind: .secondary))
            .fixedSize()
            .accessibilityLabel(tr("查看 \(String("51Code"))"))
          }
        }
      }
    }

    SettingsGroup(caption: tr("法律与隐私")) {
      GroupRow(showsDivider: false) {
        SettingRow(title: tr("服务条款"), subtitle: tr("了解 XStats 的使用条件与责任边界")) {
          Button(tr("查看")) { legalDocument = .terms }
            .buttonStyle(DSButtonStyle(kind: .secondary))
            .accessibilityLabel(tr("查看服务条款"))
        }
      }
      GroupRow {
        SettingRow(title: tr("隐私政策"), subtitle: tr("了解本机数据、联网功能与信息处理方式")) {
          Button(tr("查看")) { legalDocument = .privacy }
            .buttonStyle(DSButtonStyle(kind: .secondary))
            .accessibilityLabel(tr("查看隐私政策"))
        }
      }
    }

    SettingsGroup(caption: tr("致谢")) {
      GroupRow {
        SettingRow(
          title: "gentpan/OpenStats",
          subtitle: tr("XStats 基于 OpenStats 开发，感谢原项目的开源贡献 · MIT License")
        ) {
          Button(tr("查看")) {
            if let url = URL(string: "https://github.com/gentpan/OpenStats") {
              NSWorkspace.shared.open(url)
            }
          }
          .buttonStyle(DSButtonStyle(kind: .secondary))
          .accessibilityLabel(tr("查看 \(String("gentpan/OpenStats"))"))
        }
      }
      GroupRow(showsDivider: false) {
        SettingRow(
          title: "exelban/stats", subtitle: tr("SMC 通信与 Apple Silicon 风扇解锁流程移植自该项目 · MIT License")
        ) {
          Button(tr("查看")) {
            if let url = URL(string: "https://github.com/exelban/stats") {
              NSWorkspace.shared.open(url)
            }
          }
          .buttonStyle(DSButtonStyle(kind: .secondary))
          .accessibilityLabel(tr("查看 \(String("exelban/stats"))"))
        }
      }
    }
    .sheet(item: $legalDocument) { document in
      LegalDocumentSheet(document: document)
    }
  }
}
