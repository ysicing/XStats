// Copyright (c) 2026 GiantAccel, LLC
// XStats modifications Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later AND MIT
// See LICENSE, LICENSING.md and LICENSES/OpenStats-MIT.txt.

import AIUsage
import Cleaner
import DockIcons
import FinderDocuments
import Foundation
import Localization
import Metrics
import Observation

public enum PortsPlacement: String, CaseIterable, Identifiable, Sendable {
  case sidebar, network, both

  public var id: String { rawValue }
  var includesSidebar: Bool { self != .network }
  var includesNetwork: Bool { self != .sidebar }

  var title: String {
    switch self {
    case .sidebar: tr("工具侧栏")
    case .network: tr("网络页面")
    case .both: tr("两处显示")
    }
  }
}

public enum MenuBarItem: String, CaseIterable, Identifiable, Sendable {
  case cpu, memory, network, gpu, disk, temperature, fan, battery, aiUsage, display, audio, hosts

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .cpu: "CPU"
    case .memory: tr("内存")
    case .network: tr("网络")
    case .gpu: "GPU"
    case .disk: tr("磁盘")
    case .temperature: tr("CPU 温度")
    case .fan: tr("风扇转速")
    case .battery: tr("电池")
    case .aiUsage: tr("AI")
    case .display: tr("显示器")
    case .audio: tr("音频")
    case .hosts: "Hosts"
    }
  }

  var subtitle: String {
    switch self {
    case .cpu: tr("总占用")
    case .memory: tr("已用内存占比")
    case .network: tr("上传与下载速度、IP 地址、DNS")
    case .gpu: tr("GPU 占用")
    case .disk: tr("启动磁盘已用占比")
    case .temperature: tr("CPU 核心最高温度")
    case .fan: tr("转速最高的风扇")
    case .battery: tr("电量与充电状态；没有电池的 Mac 显示蓝牙设备电量")
    case .aiUsage: tr("从 Magpie 读取 Token 用量与订阅额度")
    case .display: tr("显示器信息与支持的亮度、音量、对比度控制")
    case .audio: tr("系统音量、音频设备与应用音量")
    case .hosts: tr("切换 Hosts 环境")
    }
  }

  /// 菜单栏上方的小标签
  var menuBarLabel: String {
    switch self {
    case .cpu: "CPU"
    case .memory: "RAM"
    case .network: "NET"
    case .gpu: "GPU"
    case .disk: "SSD"
    case .temperature: "TMP"
    case .fan: "FAN"
    case .battery: "BAT"
    case .aiUsage: "AI"
    case .display: "DSP"
    case .audio: "SND"
    case .hosts: "Hosts"
    }
  }

  /// 详情弹窗标题
  var popoverTitle: String {
    switch self {
    case .cpu: "CPU"
    case .memory: tr("内存")
    case .network: tr("网络")
    case .gpu: "GPU"
    case .disk: tr("磁盘")
    case .temperature: tr("温度")
    case .fan: tr("风扇")
    case .battery: tr("电池")
    case .aiUsage: tr("AI")
    case .display: tr("显示器")
    case .audio: tr("音频")
    case .hosts: title
    }
  }

  /// 点击该项弹出的详情里可以显示的内容，按显示顺序排列
  var popoverSections: [PopoverSection] {
    switch self {
    case .cpu: [.cpuCores, .cpuHeatmap, .cpuClusters, .cpuLoadAverage, .cpuApps]
    case .memory: [.memoryWaterline, .memoryCompression, .memoryApps]
    case .network:
      [
        .networkHistory, .networkProbe, .networkInterface, .networkAddresses, .networkPurity,
        .networkDNS, .networkProcesses,
      ]
    case .gpu: [.gpuHistory, .gpuDetails]
    case .disk: [.diskActivity, .diskHealth, .diskProcesses]
    case .temperature: [.thermalSensors, .thermalPower]
    case .fan: [.thermalFans]
    case .battery:
      [
        .batteryPower, .batteryApps, .thermalSensors, .batteryHistory, .batteryHealth,
        .batteryBluetooth,
      ]
    case .aiUsage, .display, .audio, .hosts: []
    }
  }

  var symbol: String {
    switch self {
    case .cpu: "cpu"
    case .memory: "memorychip"
    case .network: "arrow.up.arrow.down"
    case .gpu: "square.3.layers.3d"
    case .disk: "internaldrive"
    case .temperature: "thermometer.medium"
    case .fan: "fan"
    case .battery: "battery.75"
    case .aiUsage: "sparkles"
    case .display: "display"
    case .audio: "speaker.wave.2"
    case .hosts: "list.bullet.rectangle"
    }
  }
}

/// 详情弹窗里可以单独隐藏的区块
public enum PopoverSection: String, CaseIterable, Identifiable, Sendable {
  case cpuHeatmap, cpuCores, cpuClusters, cpuLoadAverage, cpuApps
  case memoryWaterline, memoryCompression, memoryApps
  case networkHistory, networkProbe, networkInterface, networkAddresses, networkPurity, networkDNS,
    networkProcesses
  case gpuHistory, gpuDetails
  case diskActivity, diskHealth, diskProcesses
  case thermalSensors, thermalFans, thermalPower
  case batteryHistory, batteryPower, batteryApps, batteryHealth, batteryBluetooth

  public var id: String { rawValue }

  /// 弹窗保留关键摘要与应用排行，次要硬件细节可在设置里展开。
  /// 主窗口详情页仍展示完整内容；已保存的显示选择优先于这些默认值。
  static let hiddenByDefault: Set<PopoverSection> = [
    .cpuCores, .cpuClusters, .cpuLoadAverage, .diskHealth, .thermalPower,
  ]
  static let legacyHiddenByDefault = hiddenByDefault.union([.memoryCompression])

  var title: String {
    switch self {
    case .cpuHeatmap: tr("核心热力图")
    case .cpuCores: tr("各核心占用")
    case .cpuClusters: tr("核心分工")
    case .cpuLoadAverage: tr("排队程度")
    case .cpuApps, .memoryApps: tr("按应用汇总")
    case .networkProcesses: tr("高占用进程")
    case .memoryWaterline: tr("内存水位")
    case .memoryCompression: tr("压缩与交换")
    case .networkHistory: tr("流量历史")
    case .networkProbe: tr("连接探测")
    case .networkInterface: tr("接口")
    case .networkAddresses: tr("IP 地址")
    case .networkPurity: tr("IP 纯净度")
    case .networkDNS: "DNS"
    case .gpuHistory: tr("使用历史")
    case .gpuDetails: tr("显卡信息")
    case .diskActivity: tr("读写速度")
    case .diskHealth: tr("SSD 健康")
    case .diskProcesses: tr("读写最多的应用")
    case .thermalSensors: tr("温度")
    case .thermalFans: tr("风扇")
    case .thermalPower, .batteryPower: tr("功耗")
    case .batteryApps: tr("App 能耗")
    case .batteryHistory: tr("电量历史")
    case .batteryHealth: tr("电池健康")
    case .batteryBluetooth: tr("蓝牙设备")
    }
  }
}

/// 网络速度旁的可选出口地区显示。
public enum NetworkLocationStyle: String, CaseIterable, Identifiable, Sendable {
  case off, flag, text
  public var id: String { rawValue }

  var title: String {
    switch self {
    case .off: tr("不显示")
    case .flag: tr("国旗")
    case .text: tr("地区文字")
    }
  }
}

/// 菜单栏布局
public enum MenuBarLayout: String, Codable, CaseIterable, Identifiable, Sendable {
  /// 每个指标一个图标，点击弹出该项详情
  case separate
  /// 所有指标合成一个图标，点击弹出状态总览，可切到各项详情
  case combined
  /// 一个实时三合一图标；三个区域与弹出面板的项目分别配置。
  case iconOnly

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .separate: tr("每项独立")
    case .combined: tr("聚合模式")
    case .iconOnly: tr("仅图标")
    }
  }

  var subtitle: String {
    switch self {
    case .separate: tr("每个指标一个图标，点击弹出该项详情")
    case .combined: tr("所有指标合成一个图标，点击弹出状态总览，可切到各项详情")
    case .iconOnly: tr("自由搭配三合一图标，点击查看状态总览")
    }
  }
}

enum HostsMenuBarPlacement: String, CaseIterable {
  case independent
  case followMetrics

  var title: String {
    switch self {
    case .independent: tr("独立图标")
    case .followMetrics: tr("跟随指标布局")
    }
  }
}

/// 连接探测的目标
public enum ProbeTarget: String, CaseIterable, Identifiable, Sendable {
  case cloudflare, google, aliyun, tencent, gateway

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .cloudflare: tr("Cloudflare（1.1.1.1）")
    case .google: tr("Google（8.8.8.8）")
    case .aliyun: tr("阿里云（223.5.5.5）")
    case .tencent: tr("腾讯（119.29.29.29）")
    case .gateway: tr("路由器（网关）")
    }
  }

  /// 网关地址随网络变化，由调用方传入
  func address(router: String?) -> String? {
    switch self {
    case .cloudflare: "1.1.1.1"
    case .google: "8.8.8.8"
    case .aliyun: "223.5.5.5"
    case .tencent: "119.29.29.29"
    case .gateway: router
    }
  }
}

/// 菜单栏风格：整体选一种套用到所有指标，个别指标可以单独指定（AppSettings.styleOverrides）；风格内部的排版保持一致
public enum MenuBarStyle: String, CaseIterable, Identifiable, Sendable {
  case stacked, stackedCenter, inline, icon, ring, pie, history, line, meter, dot

  public var id: String { rawValue }

  /// 温度、风扇没有百分比；AI 额度没有历史采样，只提供当前剩余量的图形。
  /// 整体选择历史图时，AI 额度尚无历史序列，用圆环表达当前剩余量。
  func resolved(for item: MenuBarItem) -> MenuBarStyle {
    if item == .hosts && !Self.options(for: item).contains(self) { return .stackedCenter }
    return item == .aiUsage && (self == .history || self == .line) ? .ring : self
  }

  static func options(for item: MenuBarItem) -> [MenuBarStyle] {
    switch item {
    case .temperature, .fan, .display, .audio, .hosts: [.stacked, .stackedCenter, .inline, .icon]
    case .aiUsage: [.stacked, .stackedCenter, .inline, .icon, .ring, .pie, .meter, .dot]
    default: allCases
    }
  }

  var title: String {
    switch self {
    case .stacked: tr("双行文字")
    case .stackedCenter: tr("双行居中")
    case .inline: tr("单行文字")
    case .icon: tr("图标")
    case .ring: tr("圆环")
    case .pie: tr("饼图")
    case .history: tr("柱状历史")
    case .line: tr("折线历史")
    case .meter: tr("电量条")
    case .dot: tr("状态圆点")
    }
  }

  var detail: String {
    switch self {
    case .stacked: tr("小标签与数值分两行，靠右对齐，数值的右边不会跳")
    case .stackedCenter: tr("同双行文字，但两行各自居中；标签比数值宽时（风扇、温度）不会偏到一边")
    case .inline: tr("标签与数值同一行，最易读")
    case .icon: tr("用系统图标代替文字标签")
    case .ring: tr("圆环表示当前占用比例")
    case .pie: tr("饼图表示当前占用比例")
    case .history: tr("10 根柱子是最近 10 次采样（约 20 秒）的变化")
    case .line: tr("折线是最近 30 次采样（约 1 分钟）的走势")
    case .meter: tr("竖向电量条表示当前占用比例")
    case .dot: tr("开启高负载着色后，圆点提示占用偏高或电量偏低")
    }
  }
}

/// 占用率着色的灵敏度预设；剩余电量的阈值固定，不随预设变化。
public enum LoadSensitivity: String, CaseIterable, Identifiable, Sendable {
  case standard, sensitive

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .standard: tr("标准")
    case .sensitive: tr("灵敏")
    }
  }

  var detail: String {
    switch self {
    case .standard: tr("占用 ≥80% 为橙色，≥90% 为红色")
    case .sensitive: tr("占用 ≥60% 为橙色，≥85% 为红色")
    }
  }

  /// 占用率达到该比例为警示（橙色）、严重（红色）。
  var usageThresholds: (warning: Double, critical: Double) {
    switch self {
    case .standard: (0.8, 0.9)
    case .sensitive: (0.6, 0.85)
    }
  }
}

public enum NetworkMenuStyle: String, CaseIterable, Identifiable, Sendable {
  case dots, arrows, inline

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .dots: tr("双行圆点")
    case .arrows: tr("双行箭头")
    case .inline: tr("单行")
    }
  }
}

extension AppLanguage: Identifiable {
  public var id: String { rawValue }

  /// 语言名称用各自的文字写，不随界面语言翻译
  var title: String {
    self == .system ? tr("自动检测") : nativeName
  }
}

public enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
  case system, light, dark

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .system: tr("跟随系统")
    case .light: tr("浅色")
    case .dark: tr("深色")
    }
  }
}

/// 主窗口侧边栏的页面
public enum PanelTab: String, CaseIterable, Identifiable, Sendable {
  case overview, system, history, activity, aiUsage, cpu, gpu, memory, disk, network, thermal,
    battery,
    processes, ports, keepAwake, rest, wellness, cleaner, uninstaller, startupItems, audio,
    connections
  case settingsGeneral, settingsFeatures, settingsMenuBar, settingsNotifications, settingsAccount,
    settingsHelper, settingsAbout, settingsShortcuts, settingsAutomation, settingsSync

  public var id: String { rawValue }

  static let monitors: [PanelTab] = [
    .overview, .system, .history, .activity, .cpu, .gpu, .memory, .disk, .network, .battery,
    .thermal,
  ]
  // 按中文名称由短到长排列，所有语言沿用固定顺序，保持导航位置一致。
  static let tools: [PanelTab] = [
    .aiUsage, .audio, .processes, .ports, .rest, .wellness, .keepAwake, .cleaner, .uninstaller,
  ]
  static let settings: [PanelTab] = [
    .settingsGeneral, .settingsFeatures, .settingsMenuBar, .settingsShortcuts,
    .settingsAutomation, .settingsSync, .settingsNotifications, .settingsAbout,
  ]

  var isSettings: Bool { Self.settings.contains(self) || self == .settingsHelper }

  var sidebarTab: PanelTab {
    switch self {
    case .settingsHelper: .settingsGeneral
    case .connections: .network
    case .wellness: .rest
    default: self
    }
  }

  /// 页面顶栏的标题：设置页带上分组名
  var headerTitle: String { isSettings ? tr("设置 · \(title)") : title }

  var title: String {
    switch self {
    case .overview: tr("仪表盘")
    case .system: tr("本机信息")
    case .history: tr("历史")
    case .activity: tr("应用活动")
    case .aiUsage: tr("AI")
    case .cpu: "CPU"
    case .gpu: "GPU"
    case .memory: tr("内存")
    case .disk: tr("磁盘")
    case .network: tr("网络")
    case .thermal: tr("风扇")
    case .battery: tr("能耗")
    case .processes: tr("进程")
    case .ports: tr("端口")
    case .keepAwake: tr("防休眠")
    case .rest: tr("计时")
    case .wellness: tr("休息")
    case .cleaner: tr("清理优化")
    case .uninstaller, .startupItems: tr("应用服务")
    case .audio: tr("音频")
    case .connections: tr("网络监视器")
    case .settingsGeneral: tr("通用")
    case .settingsAutomation: tr("自动化")
    case .settingsShortcuts: tr("快捷键")
    case .settingsFeatures: tr("功能")
    case .settingsMenuBar: tr("菜单栏")
    case .settingsNotifications: tr("通知")
    case .settingsAccount: tr("设置同步")
    case .settingsSync: tr("同步")
    case .settingsHelper: tr("辅助工具")
    case .settingsAbout: tr("关于")
    }
  }

  var symbol: String {
    switch self {
    case .overview: "square.grid.2x2"
    case .system: "laptopcomputer"
    case .history: "clock.arrow.circlepath"
    case .activity: "chart.bar.xaxis"
    case .aiUsage: "sparkles"
    case .cpu: "cpu"
    case .gpu: "square.3.layers.3d"
    case .memory: "memorychip"
    case .disk: "internaldrive"
    case .network: "network"
    case .thermal: "fan"
    case .battery: "bolt"
    case .processes: "list.bullet.rectangle"
    case .ports: "point.3.connected.trianglepath.dotted"
    case .keepAwake: "cup.and.saucer"
    case .rest: "timer"
    case .wellness: "chair.lounge"
    case .cleaner: "eraser"
    case .uninstaller: "square.grid.2x2"
    case .startupItems: "power"
    case .audio: "speaker.wave.2"
    case .connections: "network.badge.shield.half.filled"
    case .settingsGeneral: "gearshape"
    case .settingsAutomation: "wand.and.stars"
    case .settingsShortcuts: "keyboard"
    case .settingsFeatures: "switch.2"
    case .settingsMenuBar: "menubar.rectangle"
    case .settingsNotifications: "bell.badge"
    case .settingsAccount: "arrow.triangle.2.circlepath"
    case .settingsSync: "cloud"
    case .settingsHelper: "lock.shield"
    case .settingsAbout: "info.circle"
    }
  }

  /// 页面对应的菜单栏项目，页面右上角可直接开关
  var menuBarItem: MenuBarItem? {
    switch self {
    case .system: .display
    case .audio: .audio
    case .cpu: .cpu
    case .gpu: .gpu
    case .memory: .memory
    case .network: .network
    case .disk: .disk
    case .thermal: .fan
    case .battery: .battery
    case .aiUsage: .aiUsage
    default: nil
    }
  }

  /// 页顶开关控制该页的菜单栏指标；能耗页分别控制电池与温度。
  var menuBarItems: [MenuBarItem] {
    switch self {
    case .battery: [.battery, .temperature]
    default: menuBarItem.map { [$0] } ?? []
    }
  }

  init(item: MenuBarItem) {
    switch item {
    case .cpu: self = .cpu
    case .gpu: self = .gpu
    case .memory: self = .memory
    case .network, .hosts: self = .network
    case .disk: self = .disk
    case .temperature: self = .battery
    case .fan: self = .thermal
    case .battery: self = .battery
    case .aiUsage: self = .aiUsage
    case .display: self = .system
    case .audio: self = .audio
    }
  }
}

/// 自动更新检查策略；手动检查始终可用。
public enum UpdateCheckSchedule: String, CaseIterable, Identifiable, Sendable {
  case quietRuntime, atLaunch, daily, weekly, monthly, never

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .quietRuntime: tr("运行时静默")
    case .atLaunch: tr("启动时")
    case .daily: tr("每日一次")
    case .weekly: tr("每周一次")
    case .monthly: tr("每月一次")
    case .never: tr("从不")
    }
  }

  var promptsForUpdates: Bool { self != .quietRuntime && self != .never }

  /// 返回交给 Sparkle 的下次检查间隔；从不和本次启动已检查过时不注册计时器。
  func sparkleInterval(lastChecked: Date?, now: Date, launchedAt: Date, retry: Bool = false)
    -> TimeInterval?
  {
    guard let next = nextCheckDate(lastChecked: lastChecked, launchedAt: launchedAt) else {
      return nil
    }
    return retry ? 60 * 60 : max(60 * 60, next.timeIntervalSince(now))
  }

  /// 开机网络未就绪时，启动检查在本次成功之前始终待办，由 Sparkle 每小时重试。
  func shouldCheck(lastChecked: Date?, now: Date, launchedAt: Date) -> Bool {
    guard let next = nextCheckDate(lastChecked: lastChecked, launchedAt: launchedAt) else {
      return false
    }
    return now >= next
  }

  /// 到期判断和 Sparkle 调度共用同一日期规则，避免自然月与启动策略产生两套语义。
  private func nextCheckDate(lastChecked: Date?, launchedAt: Date) -> Date? {
    switch self {
    case .never: return nil
    case .atLaunch: return lastChecked.map { $0 >= launchedAt } == true ? nil : .distantPast
    case .quietRuntime, .daily, .weekly, .monthly:
      guard let lastChecked else { return .distantPast }
      switch self {
      case .quietRuntime, .daily: return lastChecked.addingTimeInterval(24 * 60 * 60)
      case .weekly: return lastChecked.addingTimeInterval(7 * 24 * 60 * 60)
      case .monthly:
        return Calendar.current.date(byAdding: .month, value: 1, to: lastChecked) ?? lastChecked
      case .atLaunch, .never: return nil
      }
    }
  }
}

/// UserDefaults 持久化的偏好设置
@MainActor
@Observable
public final class AppSettings {
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored let releaseHighlightProgress: ReleaseHighlightProgress
  @ObservationIgnored weak var syncPreferences: SyncPreferences?
  var automationDefaults: UserDefaults { defaults }
  var audioDefaults: UserDefaults { defaults }
  var hostsDefaults: UserDefaults { defaults }
  var activityDefaults: UserDefaults { defaults }
  var activityFeatureEnabled: Bool {
    didSet {
      defaults.set(activityFeatureEnabled, forKey: "activity.enabled")
      if !activityFeatureEnabled, panelTab == .activity { panelTab = .settingsFeatures }
    }
  }
  var activityRetention: ActivityRetention {
    didSet { defaults.set(activityRetention.rawValue, forKey: "activity.retentionDays") }
  }
  private(set) var activityClassificationOverrides: [String: String] {
    didSet {
      defaults.set(activityClassificationOverrides, forKey: "activity.classificationOverrides")
    }
  }

  func setActivityClassification(_ classification: ActivityClassification?, for appID: String) {
    let key = appID.lowercased()
    guard activityClassificationOverrides[key] != classification?.rawValue else { return }
    activityClassificationOverrides[key] = classification?.rawValue
  }

  var menuBarFoldingDefaults: UserDefaults { defaults }
  var networkObservationDefaults: UserDefaults { defaults }
  var updateDefaults: UserDefaults { defaults }

  var bluetoothDevicePreferences: BluetoothDevicePreferences {
    didSet {
      defaults.set(
        try? JSONEncoder().encode(bluetoothDevicePreferences), forKey: "bluetooth.devicePreferences"
      )
    }
  }

  /// 日历独立于性能指标，即使指标合并也保留单独入口；旧用户默认关闭。
  public var calendarEnabled: Bool {
    didSet { defaults.set(calendarEnabled, forKey: Keys.calendarEnabled) }
  }
  public var calendarPreferences: CalendarPreferences {
    didSet {
      defaults.set(try? JSONEncoder().encode(calendarPreferences), forKey: Keys.calendarPreferences)
    }
  }
  // 后台读取及系统通知是本机授权，不能由导入或偏好同步打开。
  var calendarNotificationsEnabled: Bool {
    didSet { defaults.set(calendarNotificationsEnabled, forKey: Keys.calendarNotificationsEnabled) }
  }
  var calendarNotificationLeadTime: CalendarNotificationLeadTime {
    didSet {
      defaults.set(calendarNotificationLeadTime.rawValue, forKey: Keys.calendarNotificationLeadTime)
    }
  }
  var calendarNotificationSchedule: [String: Double] {
    get {
      defaults.dictionary(forKey: Keys.calendarNotificationSchedule) as? [String: Double] ?? [:]
    }
    set { defaults.set(newValue, forKey: Keys.calendarNotificationSchedule) }
  }
  /// nil 表示全部列表，空集合表示明确不显示任何列表；列表 ID 仅在本机有意义。
  var calendarEventSourceIDs: Set<String>? {
    didSet {
      defaults.set(
        calendarEventSourceIDs.map { Array($0).sorted() }, forKey: "calendarEventSourceIDs")
    }
  }
  var calendarReminderSourceIDs: Set<String>? {
    didSet {
      defaults.set(
        calendarReminderSourceIDs.map { Array($0).sorted() }, forKey: "calendarReminderSourceIDs")
    }
  }
  var clipboardHistoryEnabled: Bool {
    didSet { defaults.set(clipboardHistoryEnabled, forKey: Keys.clipboardHistoryEnabled) }
  }

  var imageUploadEnabled: Bool {
    didSet { defaults.set(imageUploadEnabled, forKey: Keys.imageUploadEnabled) }
  }

  /// 沿用已发布的计时设置键，护眼等提醒由 wellnessEnabled 单独控制。
  public var restEnabled: Bool {
    didSet {
      defaults.set(restEnabled, forKey: Keys.restEnabled)
      if !restEnabled && panelTab == .rest {
        panelTab = wellnessEnabled ? .wellness : .settingsFeatures
      }
      if restEnabled != oldValue { syncPreferences?.recordLocalChange(.restEnabled) }
    }
  }
  public var wellnessEnabled: Bool {
    didSet {
      defaults.set(wellnessEnabled, forKey: Keys.wellnessEnabled)
      if !wellnessEnabled && panelTab == .wellness {
        panelTab = restEnabled ? .rest : .settingsFeatures
      }
    }
  }
  var showsCombinedTimerAndBreaks: Bool { restEnabled && wellnessEnabled }

  var timerAndBreaksDestination: PanelTab? {
    if showsCombinedTimerAndBreaks {
      if panelTab.sidebarTab == .rest { return panelTab }
      return defaults.string(forKey: Keys.lastTimerAndBreaksTab) == PanelTab.wellness.rawValue
        ? .wellness : .rest
    }
    if restEnabled { return .rest }
    return wellnessEnabled ? .wellness : nil
  }

  var showsTimerInMenuBar: Bool {
    didSet { defaults.set(showsTimerInMenuBar, forKey: Keys.showsTimerInMenuBar) }
  }
  var showsWellnessInMenuBar: Bool {
    didSet { defaults.set(showsWellnessInMenuBar, forKey: Keys.showsWellnessInMenuBar) }
  }
  public var timerPreferences: TimerPreferences {
    didSet {
      defaults.set(
        try? JSONEncoder().encode(timerPreferences.normalized), forKey: "timerPreferences")
    }
  }
  public var restWorkMinutes: Int {
    didSet { defaults.set(restWorkMinutes, forKey: Keys.restWorkMinutes) }
  }
  public var restBreakMinutes: Int {
    didSet { defaults.set(restBreakMinutes, forKey: Keys.restBreakMinutes) }
  }
  public var restLongBreakMinutes: Int {
    didSet { defaults.set(restLongBreakMinutes, forKey: Keys.restLongBreakMinutes) }
  }
  /// 兼容旧版布尔偏好与备份；新界面以 restMode 为准。
  public var restCycleEnabled: Bool {
    get { restMode == .cycle }
    set { restMode = newValue ? .cycle : .single }
  }
  /// 界面只区分是否自动开始下一轮；已保存的工作时段模式仍按原有配置运行。
  public var restAutomaticallyStartsNextRound: Bool {
    get { restMode != .single }
    set {
      guard newValue != restAutomaticallyStartsNextRound else { return }
      restMode = newValue ? .cycle : .single
    }
  }
  public var restMode: RestRunMode {
    didSet {
      defaults.set(restMode.rawValue, forKey: Keys.restMode)
      defaults.set(restCycleEnabled, forKey: Keys.restCycleEnabled)
    }
  }
  public var restSound: RestSound {
    didSet {
      defaults.set(restSound.rawValue, forKey: Keys.restSound)
      if restSound != oldValue { syncPreferences?.recordLocalChange(.restSound) }
    }
  }
  /// 音频副本的本机元数据，不参与跨设备同步或 JSON 设置备份。
  var restCustomAudio: RestCustomAudio? {
    didSet {
      defaults.set(try? JSONEncoder().encode(restCustomAudio), forKey: Keys.restCustomAudio)
    }
  }
  var restCustomAudioURL: URL? { restCustomAudio?.url(in: RestCustomAudioStore.defaultDirectory) }
  public var restHUDStyle: RestHUDStyle {
    didSet { defaults.set(restHUDStyle.rawValue, forKey: Keys.restHUDStyle) }
  }
  public var wellnessPreferences: WellnessPreferences {
    didSet {
      defaults.set(
        try? JSONEncoder().encode(wellnessPreferences.normalized), forKey: Keys.wellnessPreferences)
    }
  }
  /// 隔离偏好（测试、截图）只使用内存活动库，不能污染用户的健康记录。
  var wellnessStorageURL: URL? {
    defaults === UserDefaults.standard ? WellnessActivityStore.defaultURL : nil
  }
  public var calendarFeatures: Set<CalendarFeature> {
    didSet {
      defaults.set(calendarFeatures.map(\.rawValue).sorted(), forKey: Keys.calendarFeatures)
    }
  }
  public var calendarFirstWeekday: Int {
    didSet { defaults.set(calendarFirstWeekday, forKey: Keys.calendarFirstWeekday) }
  }

  /// 功能开关控制采集，菜单栏偏好只控制展示；关闭模块不删除样式、历史或告警偏好。
  public var enabledMonitoringModules: Set<MonitoringModule> {
    didSet {
      guard enabledMonitoringModules != oldValue else { return }
      monitoringGeneration &+= 1
      for module in enabledMonitoringModules.symmetricDifference(oldValue) {
        moduleGenerations[module, default: 0] &+= 1
      }
      defaults.set(
        enabledMonitoringModules.map(\.rawValue).sorted(), forKey: "enabledMonitoringModules")
      menuBarItems = menuBarItems.filter { item in
        item == .battery
          || (item.monitoringModule.map { enabledMonitoringModules.contains($0) } ?? true)
      }
      historyRecordingGeneration += 1
    }
  }
  /// 快速关闭再开启也必须使关闭前的采样和网络查询失效，不能只比较最终布尔值。
  @ObservationIgnored private(set) var monitoringGeneration = 0
  @ObservationIgnored private var moduleGenerations: [MonitoringModule: Int] = [:]

  func moduleGeneration(_ module: MonitoringModule) -> Int { moduleGenerations[module, default: 0] }
  public var menuBarItems: Set<MenuBarItem> {
    didSet {
      defaults.set(menuBarItems.map(\.rawValue).sorted(), forKey: Keys.menuBarItems)
      // 新加入菜单栏的项目必须可用；移除项目只停止展示，不关闭功能。
      let added = menuBarItems.subtracting(oldValue)
      // 一次合并全部新增模块，避免逐项启用时过滤掉同一次新增的其它菜单项。
      enabledMonitoringModules.formUnion(
        added.filter { $0 != .battery }.compactMap(\.monitoringModule))
      if added.contains(.aiUsage) { aiUsageEnabled = true }
      if added.contains(.audio) { audioEnabled = true }
    }
  }
  /// 关闭时总览跟随菜单栏；保留独立选择，重新开启后恢复。
  public var customMenuBarPlacementEnabled: Bool {
    didSet {
      if customMenuBarPlacementEnabled,
        defaults.object(forKey: Keys.combinedOverviewItems) == nil
      {
        // 只是复制已有选择，不能触发 didSet 把已关闭的功能重新启用。
        seedingOverviewItems = true
        combinedOverviewItems = menuBarItems
        seedingOverviewItems = false
      }
      defaults.set(customMenuBarPlacementEnabled, forKey: Keys.customMenuBarPlacementEnabled)
    }
  }
  private var seedingOverviewItems = false
  /// 自定义聚合总览独立保存；隐藏读数不影响总览，关闭功能仍由模块开关控制。
  public var combinedOverviewItems: Set<MenuBarItem> {
    didSet {
      defaults.set(
        combinedOverviewItems.map(\.rawValue).sorted(), forKey: Keys.combinedOverviewItems)
      guard !seedingOverviewItems else { return }
      let added = combinedOverviewItems.subtracting(oldValue)
      enabledMonitoringModules.formUnion(
        added.filter { $0 != .battery }.compactMap(\.monitoringModule))
      if added.contains(.aiUsage) { aiUsageEnabled = true }
      if added.contains(.audio) { audioEnabled = true }
    }
  }
  /// 聚合模式顺序独立保存，暂未开启或硬件不可用的项目也保留位置。
  public private(set) var menuBarOrder: [MenuBarItem] {
    didSet { defaults.set(menuBarOrder.map(\.rawValue), forKey: Keys.menuBarOrder) }
  }
  public var menuBarStyle: MenuBarStyle {
    didSet { defaults.set(menuBarStyle.rawValue, forKey: Keys.menuBarStyle) }
  }
  /// 双行文字的数值位置；默认在下方，保留已有排版。
  public var menuBarValueOnTop: Bool {
    didSet { defaults.set(menuBarValueOnTop, forKey: Keys.menuBarValueOnTop) }
  }
  /// 网卡名称属于本机，不随偏好备份同步到其他设备。
  public var networkInterfaceName: String {
    didSet {
      guard networkInterfaceName != oldValue else { return }
      monitoringGeneration &+= 1
      defaults.set(networkInterfaceName, forKey: "networkInterfaceName")
    }
  }
  public var networkStyle: NetworkMenuStyle {
    didSet { defaults.set(networkStyle.rawValue, forKey: Keys.networkStyle) }
  }
  public var networkMenuColors: NetworkMenuColors {
    didSet {
      let normalized = networkMenuColors.normalized
      if networkMenuColors != normalized { networkMenuColors = normalized }
      defaults.set(try? JSONEncoder().encode(networkMenuColors), forKey: Keys.networkMenuColors)
    }
  }
  public var networkLocationStyle: NetworkLocationStyle {
    didSet { defaults.set(networkLocationStyle.rawValue, forKey: Keys.networkLocationStyle) }
  }
  /// 个别指标单独指定的风格；未指定的跟随 menuBarStyle
  public var styleOverrides: [MenuBarItem: MenuBarStyle] {
    didSet {
      defaults.set(
        Dictionary(
          uniqueKeysWithValues: styleOverrides.map { ($0.key.rawValue, $0.value.rawValue) }),
        forKey: Keys.styleOverrides)
    }
  }
  public var refreshSeconds: Int {
    didSet { defaults.set(refreshSeconds, forKey: Keys.refreshSeconds) }
  }
  /// AI 用量模块默认不启用，独立于系统指标的秒级采样。
  public var aiUsageEnabled: Bool {
    didSet {
      defaults.set(aiUsageEnabled, forKey: Keys.aiUsageEnabled)
      if !aiUsageEnabled { menuBarItems.remove(.aiUsage) }
      if !aiUsageEnabled && panelTab == .aiUsage { panelTab = .settingsFeatures }
    }
  }
  /// 网络连接仅在 macOS 15+ 开放；低版本保留偏好，但不展示或启动此模块。
  public var networkConnectionsEnabled: Bool {
    didSet {
      defaults.set(networkConnectionsEnabled, forKey: "networkConnectionsEnabled")
      if !canViewNetworkConnections && panelTab == .connections { panelTab = .settingsFeatures }
    }
  }
  var canViewNetworkConnections: Bool {
    NetworkMonitorSupport.isAvailable && networkConnectionsEnabled
  }

  /// 音频功能默认关闭；只有明确开启应用音量后才请求捕获权限。
  public var audioEnabled: Bool {
    didSet {
      defaults.set(audioEnabled, forKey: "audioEnabled")
      if !audioEnabled { menuBarItems.remove(.audio) }
      if !audioEnabled && panelTab == .audio { panelTab = .settingsFeatures }
    }
  }
  /// 独立进程管理器默认关闭；其他监控页仍可按需读取应用用量。
  public var processesEnabled: Bool {
    didSet {
      defaults.set(processesEnabled, forKey: Keys.processesEnabled)
      if !processesEnabled && panelTab == .processes { panelTab = .settingsFeatures }
    }
  }
  /// 端口查看默认关闭；只在打开端口页时读取本机 socket。
  public var portsEnabled: Bool {
    didSet {
      defaults.set(portsEnabled, forKey: Keys.portsEnabled)
      if !portsEnabled && panelTab == .ports { panelTab = .settingsFeatures }
    }
  }
  /// 入口位置与功能开关独立保存，关闭后保留位置选择。
  public var portsPlacement: PortsPlacement {
    didSet {
      defaults.set(portsPlacement.rawValue, forKey: Keys.portsPlacement)
      if !portsPlacement.includesSidebar && panelTab == .ports { panelTab = .network }
    }
  }
  var showsPortsInSidebar: Bool { portsEnabled && portsPlacement.includesSidebar }
  var showsPortsInNetwork: Bool { portsEnabled && portsPlacement.includesNetwork }
  /// 清理工具默认开启；扫描只在打开页面后按需执行，保留用户已保存的关闭设置。
  public var cleanerEnabled: Bool {
    didSet {
      defaults.set(cleanerEnabled, forKey: Keys.cleanerEnabled)
      if !cleanerEnabled && panelTab == .cleaner { panelTab = .settingsFeatures }
    }
  }
  /// 仅在本机公开 Hosts 入口；切换此偏好不会写入系统文件。
  var hostsEnabled: Bool {
    didSet { defaults.set(hostsEnabled, forKey: Keys.hostsEnabled) }
  }

  var hostsMenuBarPlacement: HostsMenuBarPlacement {
    didSet { defaults.set(hostsMenuBarPlacement.rawValue, forKey: Keys.hostsMenuBarPlacement) }
  }

  var usesIndependentHostsIcon: Bool {
    menuBarLayout == .iconOnly && hostsMenuBarPlacement == .independent
  }

  var showsHostsInMenuBar: Bool {
    isEnabled(.hosts) && (menuBarLayout != .iconOnly || usesIndependentHostsIcon)
  }

  var dashboardEnabled: Bool {
    didSet { defaults.set(dashboardEnabled, forKey: Keys.dashboardEnabled) }
  }
  var dashboardTailscaleEnabled: Bool {
    didSet { defaults.set(dashboardTailscaleEnabled, forKey: Keys.dashboardTailscaleEnabled) }
  }
  var dashboardPort: UInt16 {
    didSet { defaults.set(Int(dashboardPort), forKey: Keys.dashboardPort) }
  }
  public var finderDocumentsEnabled: Bool {
    didSet { defaults.set(finderDocumentsEnabled, forKey: "finderDocumentsEnabled") }
  }
  public var finderDocumentNamingMode: FinderDocumentNamingMode {
    didSet { defaults.set(finderDocumentNamingMode.rawValue, forKey: "finderDocumentNamingMode") }
  }
  public var finderDocumentFormats: Set<FinderDocumentKind> {
    didSet {
      defaults.set(
        finderDocumentFormats.map(\.rawValue).sorted(), forKey: "finderDocumentFormats")
    }
  }
  /// 实验性命令栏默认开启；仅在唤出时创建窗口和搜索索引。
  public var commandBarEnabled: Bool {
    didSet { defaults.set(commandBarEnabled, forKey: Keys.commandBarEnabled) }
  }
  public var launchpadEnabled: Bool {
    didSet { defaults.set(launchpadEnabled, forKey: Keys.launchpadEnabled) }
  }
  public var launchpadPinchFingers: Int {
    didSet { defaults.set(launchpadPinchFingers, forKey: Keys.launchpadPinchFingers) }
  }
  public var launchpadHotCorner: Int {
    didSet { defaults.set(launchpadHotCorner, forKey: Keys.launchpadHotCorner) }
  }
  /// 关闭 Token 统计后仍查询 Magpie 订阅额度；保留原偏好键。
  public var aiUsageShowsLocalUsage: Bool {
    didSet { defaults.set(aiUsageShowsLocalUsage, forKey: Keys.aiUsageShowsLocalUsage) }
  }
  public var aiQuotaShowsRemaining: Bool {
    didSet { defaults.set(aiQuotaShowsRemaining, forKey: Keys.aiQuotaShowsRemaining) }
  }
  /// 页面与弹窗共用最近选择；服务暂时缺席时仅回退展示，不覆盖用户选择。
  public var aiQuotaSelectedProvider: String {
    didSet { defaults.set(aiQuotaSelectedProvider, forKey: Keys.aiQuotaSelectedProvider) }
  }
  /// 最多选择四个菜单栏服务，不改变额度查询、本地用量来源或系统小组件。
  public var aiMenuBarProviders: Set<String> {
    didSet {
      let normalized = Self.normalizedAIMenuBarProviders(aiMenuBarProviders)
      // @Observable 会让属性内的赋值再次经过 setter；只在超限时写回，避免递归更新。
      if normalized != aiMenuBarProviders {
        aiMenuBarProviders = normalized
        return
      }
      defaults.set(aiMenuBarProviders.sorted(), forKey: Keys.aiMenuBarProviders)
    }
  }

  public private(set) var aiMenuBarProviderOrder: [String] {
    didSet { defaults.set(aiMenuBarProviderOrder, forKey: Keys.aiMenuBarProviderOrder) }
  }

  /// 完整序列保留隐藏服务的位置，显示和备份使用同一份顺序。
  var completeAIMenuBarProviderOrder: [String] {
    var seen: Set<String> = []
    let defaultOrder = ["claude", "codex", "grok", "gemini"]
    return
      (aiMenuBarProviderOrder + defaultOrder + AIServiceBrand.menuBarOrder
      + aiMenuBarProviders.sorted())
      .filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  /// 未排序时优先 Claude、Codex、Grok、Gemini；重新勾选时恢复完整序列中的位置。
  public var orderedAIMenuBarProviders: [String] {
    completeAIMenuBarProviderOrder.filter { aiMenuBarProviders.contains($0) }
  }

  @discardableResult
  public func setAIMenuBarProviderOrder(_ providers: [String]) -> Bool {
    guard providers.count == aiMenuBarProviders.count, Set(providers) == aiMenuBarProviders
    else { return false }
    var nextIndex = 0
    // 仅替换已选服务占用的槽位，取消勾选的服务不会因其他服务排序而丢失位置。
    let merged = completeAIMenuBarProviderOrder.map { provider in
      guard aiMenuBarProviders.contains(provider) else { return provider }
      defer { nextIndex += 1 }
      return providers[nextIndex]
    }
    if aiMenuBarProviderOrder != merged { aiMenuBarProviderOrder = merged }
    return true
  }

  /// 备份可包含未选服务；兼容旧备份只包含已选服务的形式，非法序列不覆盖当前顺序。
  func restoreAIMenuBarProviderOrder(_ providers: [String]) {
    guard Set(providers).count == providers.count,
      providers.allSatisfy({ !$0.isEmpty }),
      aiMenuBarProviders.isSubset(of: Set(providers))
    else { return }
    if aiMenuBarProviderOrder != providers { aiMenuBarProviderOrder = providers }
  }

  private static func normalizedAIMenuBarProviders(_ providers: Set<String>) -> Set<String> {
    guard providers.count > aiMenuBarProviderLimit else { return providers }
    // 旧版本允许超过上限；按固定品牌顺序、再按其他服务名收敛，避免 Set 遍历导致重启后组合变化。
    let ordered =
      AIServiceBrand.menuBarOrder.filter { providers.contains($0) }
      + providers.subtracting(AIServiceBrand.menuBarOrder).sorted()
    return Set(ordered.prefix(aiMenuBarProviderLimit))
  }
  /// 按服务保存首选账号身份；缺省时沿用 Magpie 返回顺序。
  public var aiPreferredAccounts: [String: String] {
    didSet { defaults.set(aiPreferredAccounts, forKey: Keys.aiPreferredAccounts) }
  }
  var magpieRemoteURL: URL? {
    didSet { defaults.set(magpieRemoteURL?.absoluteString, forKey: "magpieRemoteURL") }
  }
  private var remoteMagpieAccounts: [String: [String: String]] {
    didSet { defaults.set(remoteMagpieAccounts, forKey: "remoteMagpieAccounts") }
  }
  var magpiePreferredAccounts: [String: String] {
    get {
      guard let magpieRemoteURL else { return aiPreferredAccounts }
      return remoteMagpieAccounts[magpieRemoteURL.absoluteString] ?? [:]
    }
    set {
      if let magpieRemoteURL {
        remoteMagpieAccounts[magpieRemoteURL.absoluteString] = newValue.isEmpty ? nil : newValue
      } else {
        aiPreferredAccounts = newValue
      }
    }
  }
  public var aiWidgetShowsResetRing: Bool {
    didSet { defaults.set(aiWidgetShowsResetRing, forKey: Keys.aiWidgetShowsResetRing) }
  }
  public var aiUsageWesternUnits: Bool {
    didSet { defaults.set(aiUsageWesternUnits, forKey: Keys.aiUsageWesternUnits) }
  }
  public var aiUsageRefreshMinutes: Int {
    didSet { defaults.set(aiUsageRefreshMinutes, forKey: Keys.aiUsageRefreshMinutes) }
  }
  public var colorizeHighLoad: Bool {
    didSet { defaults.set(colorizeHighLoad, forKey: Keys.colorizeHighLoad) }
  }
  public var loadSensitivity: LoadSensitivity {
    didSet { defaults.set(loadSensitivity.rawValue, forKey: Keys.loadSensitivity) }
  }
  /// 键盘、鼠标、耳机等蓝牙设备电量低时，在菜单栏电池项旁提示
  public var bluetoothLowBatteryInMenuBar: Bool {
    didSet { defaults.set(bluetoothLowBatteryInMenuBar, forKey: Keys.bluetoothLowBatteryInMenuBar) }
  }
  public var useFahrenheit: Bool {
    didSet { defaults.set(useFahrenheit, forKey: Keys.useFahrenheit) }
  }
  public var keepAwakeStopOnUnplug: Bool {
    didSet { defaults.set(keepAwakeStopOnUnplug, forKey: Keys.keepAwakeStopOnUnplug) }
  }
  public var keepAwakeStopOnLowBattery: Bool {
    didSet { defaults.set(keepAwakeStopOnLowBattery, forKey: Keys.keepAwakeStopOnLowBattery) }
  }
  /// 合盖运行保护与可选的防休眠低电量停止共用下限，保留已有偏好键。
  public var lidModeBatteryFloor: Int {
    didSet { defaults.set(lidModeBatteryFloor, forKey: Keys.lidModeBatteryFloor) }
  }
  /// 自定义风扇模式下 CPU 达到该温度时恢复系统控制
  public var fanSafetyTemperature: Int {
    didSet { defaults.set(fanSafetyTemperature, forKey: Keys.fanSafetyTemperature) }
  }
  /// 应用服务始终可用，浏览分类仅保存在本机。
  public var appServicesSection: AppServicesSection {
    didSet {
      if appServicesSection == .clones && !appClonesEnabled { appServicesSection = .apps }
      defaults.set(appServicesSection.rawValue, forKey: "appServicesSection")
    }
  }
  var appServicesSections: [AppServicesSection] {
    AppServicesSection.allCases.filter { $0 != .clones || appClonesEnabled }
  }
  var appClonesEnabled: Bool {
    didSet {
      if appClonesEnabled && !hasAcknowledgedAppCloneRisk { appClonesEnabled = false }
      if !appClonesEnabled && appServicesSection == .clones { appServicesSection = .apps }
      defaults.set(appClonesEnabled, forKey: Keys.appClonesEnabled)
      if oldValue != appClonesEnabled, defaults === UserDefaults.standard {
        NotificationCenter.default.post(name: .launcherApplicationsChanged, object: nil)
      }
    }
  }
  var hasAcknowledgedAppCloneRisk: Bool {
    didSet { defaults.set(hasAcknowledgedAppCloneRisk, forKey: "appCloneRiskAcknowledged") }
  }
  nonisolated static func includesAppClones(in defaults: UserDefaults) -> Bool {
    defaults.bool(forKey: Keys.appClonesEnabled)
      && defaults.bool(forKey: "appCloneRiskAcknowledged")
  }
  public var panelTab: PanelTab {
    didSet {
      // 统一拦截旧路由与外部打开请求，关闭的音频与进程模块回到功能开关入口。
      if panelTab == .audio && !audioEnabled { panelTab = .settingsFeatures }
      if panelTab == .activity && !activityFeatureEnabled { panelTab = .settingsFeatures }
      if panelTab == .connections && !canViewNetworkConnections { panelTab = .settingsFeatures }
      if panelTab == .processes && !processesEnabled { panelTab = .settingsFeatures }
      if panelTab == .ports && !portsEnabled { panelTab = .settingsFeatures }
      if panelTab == .ports && !portsPlacement.includesSidebar { panelTab = .network }
      if (panelTab == .rest && !restEnabled) || (panelTab == .wellness && !wellnessEnabled) {
        panelTab = .settingsFeatures
      }
      if panelTab == .startupItems {
        appServicesSection = .startup
        panelTab = .uninstaller
      }
      if panelTab.sidebarTab == .rest {
        defaults.set(panelTab.rawValue, forKey: Keys.lastTimerAndBreaksTab)
      } else if oldValue.sidebarTab == .rest {
        // 从启动时恢复的页面离开时，也记住这个页面。
        defaults.set(oldValue.rawValue, forKey: Keys.lastTimerAndBreaksTab)
      }
      defaults.set(panelTab.rawValue, forKey: Keys.panelTab)
    }
  }
  public var appearance: AppearanceMode {
    didSet {
      defaults.set(appearance.rawValue, forKey: Keys.appearance)
      if appearance != oldValue { syncPreferences?.recordLocalChange(.appearance) }
    }
  }
  /// 网络测速里单个节点的时间与流量上限
  public var speedTestBudget: SpeedTestBudget {
    didSet { defaults.set(speedTestBudget.rawValue, forKey: Keys.speedTestBudget) }
  }
  /// VPN / 代理开启时测速走直连还是代理；默认直连以测本机宽带。
  public var speedTestRoute: SpeedRoute {
    didSet { defaults.set(speedTestRoute.rawValue, forKey: Keys.speedTestRoute) }
  }
  /// 主窗口开着时在程序坞与 ⌘Tab 中显示图标；默认关闭，和其他菜单栏工具一样只在菜单栏运行
  public var showDockIcon: Bool {
    didSet { defaults.set(showDockIcon, forKey: Keys.showDockIcon) }
  }
  private(set) var preferredDockIconStyle: DockIconStyle {
    didSet { defaults.set(preferredDockIconStyle.rawValue, forKey: DockIconStyle.preferenceKey) }
  }
  public var dockIconStyle: DockIconStyle {
    get {
      preferredDockIconStyle == .automatic && menuBarLayout != .iconOnly
        ? .standard : preferredDockIconStyle
    }
    set { preferredDockIconStyle = newValue }
  }
  /// 仅保留旧版系统图标偏好与备份兼容，不再用于修改应用包。
  public var applicationIconStyle: DockIconStyle {
    didSet { defaults.set(applicationIconStyle.rawValue, forKey: Keys.applicationIconStyle) }
  }
  /// 仅控制普通手动冷启动；登录启动、深链和再次打开应用沿用各自的入口行为。
  public var showMainWindowOnLaunch: Bool {
    didSet { defaults.set(showMainWindowOnLaunch, forKey: Keys.showMainWindowOnLaunch) }
  }
  // 本机菜单栏布局实验开关，不随设置文档同步到其他设备。
  public var menuBarFoldingEnabled: Bool {
    didSet { defaults.set(menuBarFoldingEnabled, forKey: Keys.menuBarFoldingEnabled) }
  }
  /// 仅记住本机手动选择；显示器变化或退出时临时展开不覆盖它。
  var menuBarFoldingCollapsed: Bool {
    didSet { defaults.set(menuBarFoldingCollapsed, forKey: Keys.menuBarFoldingCollapsed) }
  }

  public var menuBarItemSpacing: Int {
    didSet { defaults.set(menuBarItemSpacing, forKey: Keys.menuBarItemSpacing) }
  }
  public var menuBarLayout: MenuBarLayout {
    didSet {
      defaults.set(menuBarLayout.rawValue, forKey: Keys.menuBarLayout)
      // 同步只更新布局，监控模块的启用状态由本机决定。
      guard syncPreferences?.applyingRemote != true else { return }
      if menuBarLayout == .iconOnly { enableTrioSources(trio.sources) }
      if menuBarLayout != oldValue { syncPreferences?.recordLocalChange(.menuBarLayout) }
    }
  }
  /// 聚合模式可直接打开点击指标的独立详情；默认仍打开状态总览。
  public var combinedItemDetailsEnabled: Bool {
    didSet { defaults.set(combinedItemDetailsEnabled, forKey: Keys.combinedItemDetailsEnabled) }
  }
  @ObservationIgnored private let trioHasBattery: Bool
  @ObservationIgnored private var trioHasFans: Bool?
  private var trioConfiguration: TrioConfiguration
  public var trio: TrioConfiguration {
    get { trioConfiguration }
    set {
      var normalized = newValue.normalized
      if !trioHasBattery, normalized.outer == .battery { normalized.outer = .cpu }
      if trioHasFans == false, normalized.footer == .fan { normalized.footer = .audio }
      let previous = trioConfiguration
      trioConfiguration = normalized
      defaults.set(try? JSONEncoder().encode(normalized), forKey: "menuBarTrio")
      if menuBarLayout == .iconOnly {
        let added = normalized.sources.filter { !previous.sources.contains($0) }
        if !added.isEmpty { enableTrioSources(added) }
        if normalized.followsBluetoothAudio, !previous.followsBluetoothAudio {
          audioEnabled = true
        }
      }
    }
  }

  /// 硬件探测和常规采样共用此入口；未知状态不抹掉已保存的风扇选择。
  func updateTrioFanAvailability(_ count: Int?) {
    guard let count else { return }
    trioHasFans = count > 0
    if count == 0, trio.footer == .fan { trio = trio }
  }
  /// 关闭时使用默认内容与顺序，保留已保存的自定义选择。
  public var customPopoverContentEnabled: Bool {
    didSet { defaults.set(customPopoverContentEnabled, forKey: Keys.customPopoverContentEnabled) }
  }
  /// 用户在详情弹窗里隐藏的区块
  public var hiddenPopoverSections: Set<PopoverSection> {
    didSet {
      defaults.set(
        hiddenPopoverSections.map(\.rawValue).sorted(), forKey: Keys.hiddenPopoverSections)
    }
  }
  /// 按指标独立保存完整顺序，隐藏区块仍保留位置；主窗口不使用此排列。
  public private(set) var popoverSectionOrders: [MenuBarItem: [PopoverSection]] {
    didSet {
      defaults.set(
        Dictionary(
          uniqueKeysWithValues: popoverSectionOrders.map {
            ($0.key.rawValue, $0.value.map(\.rawValue))
          }), forKey: Keys.popoverSectionOrders)
    }
  }
  /// 无线详情的展开状态只保留在本机，与其他弹窗展开偏好一致。
  public var wifiDetailsExpanded: Bool {
    didSet { defaults.set(wifiDetailsExpanded, forKey: Keys.wifiDetailsExpanded) }
  }
  /// 弹窗里默认收起、被用户展开的区块（IP 纯净度、DNS）；只影响菜单栏弹窗，主窗口始终完整显示
  public var expandedPopoverSections: Set<PopoverSection> {
    didSet {
      defaults.set(
        expandedPopoverSections.map(\.rawValue).sorted(), forKey: Keys.expandedPopoverSections)
    }
  }
  public var probeEnabled: Bool {
    didSet { defaults.set(probeEnabled, forKey: Keys.probeEnabled) }
  }
  /// 网络详情关闭时，菜单栏显示网络项期间继续低频探测
  public var probeInBackground: Bool {
    didSet { defaults.set(probeInBackground, forKey: Keys.probeInBackground) }
  }
  public var probeTarget: ProbeTarget {
    didSet { defaults.set(probeTarget.rawValue, forKey: Keys.probeTarget) }
  }
  /// 打开网络详情时查询公网 IP（会访问 Cloudflare / ipify），归属地与纯净度由 cleanip.io 提供
  public var publicIPLookup: Bool {
    didSet { defaults.set(publicIPLookup, forKey: Keys.publicIPLookup) }
  }
  /// 自动检查发现新版本时发送系统通知，默认开启。
  public var notifyUpdates: Bool {
    didSet { defaults.set(notifyUpdates, forKey: Keys.notifyUpdates) }
  }
  /// 打开了系统通知的状况
  public var enabledAlerts: Set<AlertKind> {
    didSet { defaults.set(enabledAlerts.map(\.rawValue).sorted(), forKey: Keys.enabledAlerts) }
  }
  /// CPU 过热提醒的温度（摄氏度）
  public var alertCPUTemperature: Int {
    didSet { defaults.set(alertCPUTemperature, forKey: Keys.alertCPUTemperature) }
  }
  /// CPU 持续高负载提醒的总占用阈值（百分比）
  public var alertCPULoad: Int {
    didSet { defaults.set(alertCPULoad, forKey: Keys.alertCPULoad) }
  }
  /// 应用汇总与总览共用显示口径；采样值始终以单核满载为 100%。
  public var cpuSharePerCore: Bool {
    didSet { defaults.set(cpuSharePerCore, forKey: Keys.cpuSharePerCore) }
  }

  func processCPUText(_ value: Double) -> String {
    cpuSharePerCore ? Format.coreShare(value) : Format.machineShare(value)
  }

  var processCPUHint: String {
    cpuSharePerCore
      ? tr("以单核满载为 100%")
      : tr("占整机 CPU 的比例：\(Format.logicalCores) 个核心全部跑满为 100%")
  }

  func alternateCPUText(_ value: Double) -> String {
    cpuSharePerCore
      ? tr("占整机：\(Format.machineShare(value))")
      : tr("按单核满载为 100% 计：\(Format.coreShare(value))")
  }

  /// CPU 详情顶部走势图显示最近多少秒
  public var cpuChartSeconds: Int {
    didSet { defaults.set(cpuChartSeconds, forKey: Keys.cpuChartSeconds) }
  }
  /// 界面语言：界面文字立即切换；系统提供的名称（显示器、应用名）在下次启动时跟着切换
  public var language: AppLanguage {
    didSet {
      defaults.set(language.rawValue, forKey: Keys.language)
      language.applyToProcessLocale(defaults: defaults)
      L10n.configure(language)
    }
  }
  nonisolated public static let languageKey = "language"
  @ObservationIgnored var onHotKeysChange: ([HotKeyAction: HotKey]) -> Void = { _ in }
  /// 全局快捷键
  public var hotKeys: [HotKeyAction: HotKey] {
    didSet {
      let stored = Dictionary(uniqueKeysWithValues: hotKeys.map { ($0.key.rawValue, $0.value) })
      defaults.set(try? JSONEncoder().encode(stored), forKey: Keys.hotKeys)
      if hotKeys != oldValue { onHotKeysChange(hotKeys) }
    }
  }
  /// 每分钟把主要指标写入本机历史库
  public var historyEnabled: Bool {
    didSet {
      if historyEnabled != oldValue { historyRecordingGeneration += 1 }
      defaults.set(historyEnabled, forKey: Keys.historyEnabled)
    }
  }
  /// 开关快速关闭再开启时，之前启动的异步补录仍须失效。
  @ObservationIgnored private(set) var historyRecordingGeneration = 0
  /// 旧版布尔设置只用于兼容旧备份；新界面以检查策略为准。
  public var autoCheckUpdates: Bool {
    get { updateCheckSchedule != .never }
    set { updateCheckSchedule = newValue ? .daily : .never }
  }
  public var updateCheckSchedule: UpdateCheckSchedule {
    didSet {
      defaults.set(updateCheckSchedule.rawValue, forKey: Keys.updateCheckSchedule)
      defaults.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates)
    }
  }
  /// 可再生的缓存也先移到废纸篓（可恢复，但不会立即释放空间）
  public var cleanPrefersTrash: Bool {
    didSet { defaults.set(cleanPrefersTrash, forKey: Keys.cleanPrefersTrash) }
  }
  /// 本机目录保护，不随设置备份同步到其他 Mac。
  public var cleanExcludedPaths: [String] {
    didSet {
      defaults.set(
        CleanupExclusions.normalized(cleanExcludedPaths), forKey: Keys.cleanExcludedPaths)
    }
  }
  /// 仅本机记录实际确认过的应用规则，不随设置备份同步。
  var cleanObservedApplicationRuleIDs: Set<String> {
    didSet {
      defaults.set(
        cleanObservedApplicationRuleIDs.sorted(), forKey: Keys.cleanObservedApplicationRuleIDs)
    }
  }

  /// 清理页的规则选择；nil 表示用户从未调整过，使用规则默认值。空集合表示用户明确全部取消。
  public var cleanSelectedRuleIDs: Set<String>? {
    didSet {
      if let cleanSelectedRuleIDs {
        defaults.set(cleanSelectedRuleIDs.sorted(), forKey: Keys.cleanSelectedRuleIDs)
      } else {
        defaults.removeObject(forKey: Keys.cleanSelectedRuleIDs)
      }
    }
  }
  /// nil 使用动态默认目录；空数组表示用户明确移除了所有目录。仅在本机保存。
  public var projectPurgeConfiguredPaths: [String]? {
    didSet {
      if let projectPurgeConfiguredPaths {
        defaults.set(projectPurgeConfiguredPaths, forKey: Keys.projectPurgeConfiguredPaths)
      } else {
        defaults.removeObject(forKey: Keys.projectPurgeConfiguredPaths)
      }
    }
  }

  public static let menuBarSpacingOptions = [4, 6, 8, 12]
  public static let refreshOptions = [1, 2, 3, 5]
  public static let restWorkOptions = [20, 25, 30, 45, 60]
  public static let restBreakOptions = [3, 5, 10]
  public static let restLongBreakOptions = [10, 15, 20, 30]
  public static let aiMenuBarProviderLimit = 4
  public static let aiUsageRefreshOptions = [1, 3, 5, 10, 15, 30, 60]
  public static let batteryFloorOptions = [10, 20, 30, 40]
  public static let fanSafetyOptions = [85, 90, 95, 100]
  public static let alertTemperatureOptions = [85, 90, 95, 100]
  public static let alertLoadOptions = [70, 80, 90]
  public static let cpuChartOptions = [60, 180, 300]

  public init(
    defaults: UserDefaults = .standard, calendarLocale: Locale = .current,
    calendar: Calendar = .current
  ) {
    self.defaults = defaults
    releaseHighlightProgress = ReleaseHighlightProgress(
      defaults: defaults, existingInstall: defaults.data(forKey: "menuBarTrio") != nil)
    trioHasBattery = BatterySampler.sample() != nil
    var migratedTrioSources: [TrioSource] = []
    let savedTrio = defaults.data(forKey: "menuBarTrio").flatMap { data -> TrioConfiguration? in
      guard data.count <= 4096,
        let configuration = try? JSONDecoder().decode(TrioConfiguration.self, from: data)
      else { return nil }
      if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let footer = object["footer"] as? String
      {
        if TrioFooterSource(rawValue: footer) == nil { migratedTrioSources.append(.audio) }
      }
      return configuration
    }
    var initialTrio = (savedTrio ?? TrioConfiguration()).normalized
    if !trioHasBattery, initialTrio.outer == .battery { initialTrio.outer = .cpu }
    if let savedTrio {
      migratedTrioSources += initialTrio.sources.filter { !savedTrio.sources.contains($0) }
    }
    trioConfiguration = initialTrio
    if savedTrio == nil || initialTrio != savedTrio || !migratedTrioSources.isEmpty {
      defaults.set(try? JSONEncoder().encode(initialTrio), forKey: "menuBarTrio")
    }
    bluetoothDevicePreferences =
      defaults.data(forKey: "bluetooth.devicePreferences").flatMap {
        guard $0.count <= 32_768 else { return nil as BluetoothDevicePreferences? }
        return try? JSONDecoder().decode(BluetoothDevicePreferences.self, from: $0)
      } ?? BluetoothDevicePreferences()
    clipboardHistoryEnabled = defaults.bool(forKey: Keys.clipboardHistoryEnabled)
    imageUploadEnabled = defaults.bool(forKey: Keys.imageUploadEnabled)
    let isRestEnabled = defaults.bool(forKey: Keys.restEnabled)
    restEnabled = isRestEnabled
    showsTimerInMenuBar = defaults.object(forKey: Keys.showsTimerInMenuBar) as? Bool ?? true
    showsWellnessInMenuBar = defaults.bool(forKey: Keys.showsWellnessInMenuBar)
    timerPreferences =
      defaults.data(forKey: "timerPreferences")
      .flatMap { try? JSONDecoder().decode(TimerPreferences.self, from: $0) }?.normalized
      ?? TimerPreferences()
    restWorkMinutes =
      Self.restWorkOptions.contains(defaults.integer(forKey: Keys.restWorkMinutes))
      ? defaults.integer(forKey: Keys.restWorkMinutes) : 25
    restBreakMinutes =
      Self.restBreakOptions.contains(defaults.integer(forKey: Keys.restBreakMinutes))
      ? defaults.integer(forKey: Keys.restBreakMinutes) : 5
    restLongBreakMinutes =
      Self.restLongBreakOptions.contains(defaults.integer(forKey: Keys.restLongBreakMinutes))
      ? defaults.integer(forKey: Keys.restLongBreakMinutes) : 15
    restMode =
      defaults.string(forKey: Keys.restMode).flatMap(RestRunMode.init(rawValue:))
      ?? (defaults.bool(forKey: Keys.restCycleEnabled) ? .cycle : .single)
    restSound = defaults.string(forKey: Keys.restSound).flatMap(RestSound.init(rawValue:)) ?? .off
    restCustomAudio = defaults.data(forKey: Keys.restCustomAudio).flatMap {
      try? JSONDecoder().decode(RestCustomAudio.self, from: $0)
    }
    restHUDStyle =
      defaults.string(forKey: Keys.restHUDStyle).flatMap(RestHUDStyle.init(rawValue:)) ?? .countdown
    let savedWellnessPreferences =
      defaults.data(forKey: Keys.wellnessPreferences)
      .flatMap { try? JSONDecoder().decode(WellnessPreferences.self, from: $0) }?.normalized
      ?? WellnessPreferences()
    wellnessPreferences = savedWellnessPreferences
    let savedWellnessEnabled = defaults.object(forKey: Keys.wellnessEnabled) as? Bool
    let isWellnessEnabled =
      savedWellnessEnabled ?? (isRestEnabled && savedWellnessPreferences.breakEnabled)
    wellnessEnabled = isWellnessEnabled
    if savedWellnessEnabled == nil {
      defaults.set(isWellnessEnabled, forKey: Keys.wellnessEnabled)
    }
    // 旧版只在用户开关日历后写入该键；已有安装缺少保存值时沿用旧版默认，不按地区重新初始化。
    let isExistingCalendarInstall = defaults.object(forKey: Keys.calendarEnabled) != nil
    calendarEnabled = defaults.bool(forKey: Keys.calendarEnabled)
    calendarNotificationsEnabled = defaults.bool(forKey: Keys.calendarNotificationsEnabled)
    calendarNotificationLeadTime =
      (defaults.object(forKey: Keys.calendarNotificationLeadTime) as? Int)
      .flatMap(CalendarNotificationLeadTime.init(rawValue:)) ?? .tenMinutes
    let savedCalendarPreferences = defaults.data(forKey: Keys.calendarPreferences)
    calendarPreferences =
      savedCalendarPreferences
      .flatMap { try? JSONDecoder().decode(CalendarPreferences.self, from: $0) }
      ?? CalendarPreferences(
        locale: isExistingCalendarInstall ? Locale(identifier: "zh_CN") : calendarLocale)
    calendarEventSourceIDs = defaults.stringArray(forKey: "calendarEventSourceIDs").map { Set($0) }
    calendarReminderSourceIDs = defaults.stringArray(forKey: "calendarReminderSourceIDs").map {
      Set($0)
    }
    let savedCalendarFeatures = defaults.stringArray(forKey: Keys.calendarFeatures)
    calendarFeatures =
      savedCalendarFeatures
      .map(CalendarFeature.restored(from:))
      ?? (isExistingCalendarInstall
        ? CalendarFeature.mainlandChinaDefaults : CalendarFeature.defaults(for: calendarLocale))
    let savedCalendarFirstWeekday = (defaults.object(forKey: Keys.calendarFirstWeekday) as? Int)
      .flatMap { (1...7).contains($0) ? $0 : nil }
    calendarFirstWeekday =
      savedCalendarFirstWeekday ?? (isExistingCalendarInstall ? 2 : calendar.firstWeekday)
    // 须在读取模块和过滤菜单栏项之前迁移，否则旧版温度菜单项会因能耗关闭被过滤并在下次写回时丢失。
    Self.migrateEnergyModules(defaults)
    let items = defaults.stringArray(forKey: Keys.menuBarItems)?.compactMap(
      MenuBarItem.init(rawValue:))
    let modules = defaults.stringArray(forKey: "enabledMonitoringModules")
    let enabledModules =
      modules.map { Set($0.compactMap(MonitoringModule.init(rawValue:))) }
      ?? Set(MonitoringModule.allCases)
    enabledMonitoringModules = enabledModules
    let initialMenuBarItems = Set(items ?? [.cpu, .memory, .network]).filter { item in
      item == .battery || (item.monitoringModule.map { enabledModules.contains($0) } ?? true)
    }
    menuBarItems = initialMenuBarItems
    customMenuBarPlacementEnabled = defaults.bool(forKey: Keys.customMenuBarPlacementEnabled)
    combinedOverviewItems =
      defaults.stringArray(forKey: Keys.combinedOverviewItems)
      .map { Set($0.compactMap(MenuBarItem.init(rawValue:))) } ?? initialMenuBarItems
    menuBarOrder = Self.normalizedMenuBarOrder(
      defaults.stringArray(forKey: Keys.menuBarOrder)?.compactMap(MenuBarItem.init(rawValue:)) ?? []
    )
    menuBarStyle =
      defaults.string(forKey: Keys.menuBarStyle).flatMap(MenuBarStyle.init(rawValue:)) ?? .stacked
    menuBarValueOnTop = defaults.bool(forKey: Keys.menuBarValueOnTop)
    networkInterfaceName = defaults.string(forKey: "networkInterfaceName") ?? ""
    networkStyle =
      defaults.string(forKey: Keys.networkStyle).flatMap(NetworkMenuStyle.init(rawValue:)) ?? .dots
    networkMenuColors =
      defaults.data(forKey: Keys.networkMenuColors)
      .flatMap { try? JSONDecoder().decode(NetworkMenuColors.self, from: $0) }?.normalized
      ?? NetworkMenuColors()
    networkLocationStyle =
      defaults.string(forKey: Keys.networkLocationStyle).flatMap(
        NetworkLocationStyle.init(rawValue:)) ?? .off
    let storedOverrides =
      defaults.dictionary(forKey: Keys.styleOverrides) as? [String: String] ?? [:]
    styleOverrides = Dictionary(
      uniqueKeysWithValues: storedOverrides.compactMap { key, value in
        guard let item = MenuBarItem(rawValue: key), let style = MenuBarStyle(rawValue: value)
        else { return nil }
        return (item, style)
      })
    refreshSeconds =
      Self.refreshOptions.contains(defaults.integer(forKey: Keys.refreshSeconds))
      ? defaults.integer(forKey: Keys.refreshSeconds) : 2
    let isAIUsageEnabled = defaults.bool(forKey: Keys.aiUsageEnabled)
    aiUsageEnabled = isAIUsageEnabled
    let isAudioEnabled = defaults.bool(forKey: "audioEnabled")
    audioEnabled = isAudioEnabled
    let isNetworkConnectionsEnabled = defaults.bool(forKey: "networkConnectionsEnabled")
    networkConnectionsEnabled = isNetworkConnectionsEnabled
    let isCleanerEnabled = defaults.object(forKey: Keys.cleanerEnabled) as? Bool ?? true
    cleanerEnabled = isCleanerEnabled
    hostsEnabled = defaults.bool(forKey: Keys.hostsEnabled)
    hostsMenuBarPlacement =
      defaults.string(forKey: Keys.hostsMenuBarPlacement)
      .flatMap(HostsMenuBarPlacement.init(rawValue:)) ?? .independent
    dashboardEnabled = defaults.bool(forKey: Keys.dashboardEnabled)
    dashboardTailscaleEnabled = defaults.bool(forKey: Keys.dashboardTailscaleEnabled)
    let savedDashboardPort = UInt16(exactly: defaults.integer(forKey: Keys.dashboardPort))
    dashboardPort =
      savedDashboardPort.flatMap { DashboardController.browserBlockedPorts.contains($0) ? nil : $0 }
      ?? DashboardController.defaultPort
    finderDocumentsEnabled = defaults.bool(forKey: "finderDocumentsEnabled")
    finderDocumentNamingMode =
      defaults.string(forKey: "finderDocumentNamingMode")
      .flatMap(FinderDocumentNamingMode.init(rawValue:)) ?? .randomString
    finderDocumentFormats =
      defaults.stringArray(forKey: "finderDocumentFormats")
      .map { Set($0.compactMap(FinderDocumentKind.init(rawValue:))) }
      ?? Set(FinderDocumentKind.allCases)
    let isCommandBarEnabled = defaults.object(forKey: Keys.commandBarEnabled) as? Bool ?? true
    commandBarEnabled = isCommandBarEnabled
    let savedLaunchpadEnabled = defaults.object(forKey: Keys.launchpadEnabled) as? Bool
    launchpadEnabled = savedLaunchpadEnabled ?? isCommandBarEnabled
    if savedLaunchpadEnabled == nil {
      defaults.set(isCommandBarEnabled, forKey: Keys.launchpadEnabled)
    }
    let pinch = defaults.integer(forKey: Keys.launchpadPinchFingers)
    launchpadPinchFingers = [4, 5].contains(pinch) ? pinch : 0
    let corner = defaults.integer(forKey: Keys.launchpadHotCorner)
    launchpadHotCorner = (1...4).contains(corner) ? corner : 0
    let isProcessesEnabled = defaults.bool(forKey: Keys.processesEnabled)
    let isActivityFeatureEnabled =
      defaults.object(forKey: "activity.enabled") as? Bool
      ?? (defaults.bool(forKey: "activity.featureEnabled")
        && defaults.bool(forKey: "activity.recording"))
    activityFeatureEnabled = isActivityFeatureEnabled
    activityRetention =
      ActivityRetention(rawValue: defaults.integer(forKey: "activity.retentionDays")) ?? .forever
    activityClassificationOverrides =
      defaults.dictionary(forKey: "activity.classificationOverrides") as? [String: String] ?? [:]
    processesEnabled = isProcessesEnabled
    let isPortsEnabled = defaults.bool(forKey: Keys.portsEnabled)
    portsEnabled = isPortsEnabled
    let initialPortsPlacement =
      defaults.string(forKey: Keys.portsPlacement).flatMap(PortsPlacement.init(rawValue:))
      ?? .sidebar
    portsPlacement = initialPortsPlacement
    aiUsageShowsLocalUsage = defaults.object(forKey: Keys.aiUsageShowsLocalUsage) as? Bool ?? true
    aiQuotaShowsRemaining = defaults.object(forKey: Keys.aiQuotaShowsRemaining) as? Bool ?? true
    aiQuotaSelectedProvider = defaults.string(forKey: Keys.aiQuotaSelectedProvider) ?? ""
    let savedAIMenuBarProviders = defaults.stringArray(forKey: Keys.aiMenuBarProviders).map(
      Set.init)
    let initialAIMenuBarProviders = Self.normalizedAIMenuBarProviders(
      savedAIMenuBarProviders ?? Set(AIServiceBrand.defaultMenuBarProviders))
    aiMenuBarProviders = initialAIMenuBarProviders
    aiMenuBarProviderOrder = defaults.stringArray(forKey: Keys.aiMenuBarProviderOrder) ?? []
    // 无显式选择的旧安装也使用四个默认服务；保存空集合仍表示用户全部取消。
    defaults.set(initialAIMenuBarProviders.sorted(), forKey: Keys.aiMenuBarProviders)
    aiPreferredAccounts =
      defaults.dictionary(forKey: Keys.aiPreferredAccounts) as? [String: String] ?? [:]
    magpieRemoteURL = defaults.string(forKey: "magpieRemoteURL").flatMap(
      MagpieClient.remoteEndpoint)
    remoteMagpieAccounts =
      defaults.dictionary(forKey: "remoteMagpieAccounts") as? [String: [String: String]] ?? [:]
    aiWidgetShowsResetRing = defaults.bool(forKey: Keys.aiWidgetShowsResetRing)
    aiUsageWesternUnits = defaults.bool(forKey: Keys.aiUsageWesternUnits)
    aiUsageRefreshMinutes =
      Self.aiUsageRefreshOptions.contains(defaults.integer(forKey: Keys.aiUsageRefreshMinutes))
      ? defaults.integer(forKey: Keys.aiUsageRefreshMinutes) : 5
    colorizeHighLoad = defaults.bool(forKey: Keys.colorizeHighLoad)
    loadSensitivity =
      defaults.string(forKey: Keys.loadSensitivity).flatMap(LoadSensitivity.init(rawValue:))
      ?? .standard
    bluetoothLowBatteryInMenuBar =
      defaults.object(forKey: Keys.bluetoothLowBatteryInMenuBar) as? Bool ?? true
    useFahrenheit = defaults.bool(forKey: Keys.useFahrenheit)
    keepAwakeStopOnUnplug = defaults.bool(forKey: Keys.keepAwakeStopOnUnplug)
    keepAwakeStopOnLowBattery = defaults.bool(forKey: Keys.keepAwakeStopOnLowBattery)
    lidModeBatteryFloor =
      Self.batteryFloorOptions.contains(defaults.integer(forKey: Keys.lidModeBatteryFloor))
      ? defaults.integer(forKey: Keys.lidModeBatteryFloor) : 20
    fanSafetyTemperature =
      Self.fanSafetyOptions.contains(defaults.integer(forKey: Keys.fanSafetyTemperature))
      ? defaults.integer(forKey: Keys.fanSafetyTemperature) : 95
    let savedPanelTabValue = defaults.string(forKey: Keys.panelTab)
    let savedPanelTab = savedPanelTabValue.flatMap(PanelTab.init(rawValue:)) ?? .overview
    let savedSection =
      defaults.string(forKey: "appServicesSection")
      .flatMap(AppServicesSection.init(rawValue:)) ?? .apps
    let acknowledgedAppCloneRisk = defaults.bool(forKey: "appCloneRiskAcknowledged")
    let enablesAppClones = Self.includesAppClones(in: defaults)
    hasAcknowledgedAppCloneRisk = acknowledgedAppCloneRisk
    appClonesEnabled = enablesAppClones
    appServicesSection =
      if savedPanelTab == .startupItems {
        .startup
      } else if savedSection == .clones && !enablesAppClones { .apps } else { savedSection }
    // 旧版 AI 助手设置页已移除，升级后仍留在设置分组。
    if savedPanelTabValue == "settingsAI" || savedPanelTab == .settingsAccount {
      panelTab = .settingsGeneral
    } else if savedPanelTab == .ports && isPortsEnabled && !initialPortsPlacement.includesSidebar {
      panelTab = .network
    } else {
      panelTab =
        (savedPanelTab == .audio && !isAudioEnabled)
          || (savedPanelTab == .connections
            && (!isNetworkConnectionsEnabled || !NetworkMonitorSupport.isAvailable))
          || (savedPanelTab == .aiUsage && !isAIUsageEnabled)
          || (savedPanelTab == .rest && !isRestEnabled)
          || (savedPanelTab == .wellness && !isWellnessEnabled)
          || (savedPanelTab == .cleaner && !isCleanerEnabled)
          || (savedPanelTab == .processes && !isProcessesEnabled)
          || (savedPanelTab == .activity && !isActivityFeatureEnabled)
          || (savedPanelTab == .ports && !isPortsEnabled)
        ? .settingsFeatures : (savedPanelTab == .startupItems ? .uninstaller : savedPanelTab)
    }
    // 初始化不会触发 didSet，迁移后的路由也要落盘，否则下次启动会覆盖新选择的分类。
    if savedPanelTab == .startupItems {
      defaults.set(PanelTab.uninstaller.rawValue, forKey: Keys.panelTab)
      defaults.set(AppServicesSection.startup.rawValue, forKey: "appServicesSection")
    }
    appearance =
      defaults.string(forKey: Keys.appearance).flatMap(AppearanceMode.init(rawValue:)) ?? .system
    showDockIcon = defaults.bool(forKey: Keys.showDockIcon)
    let initialDockIconStyle = DockIconStyle.load(from: defaults, fallback: .automatic)
    preferredDockIconStyle = initialDockIconStyle
    let savedApplicationIcon = defaults.string(forKey: Keys.applicationIconStyle)
      .flatMap(DockIconStyle.init(rawValue:))
    let applicationIcon =
      savedApplicationIcon.flatMap { $0 == .automatic ? nil : $0 }
      ?? (initialDockIconStyle == .mascot ? DockIconStyle.mascot : .standard)
    applicationIconStyle = applicationIcon
    // 旧版共用 Dock 偏好；仅首次迁移，避免之后修改 Dock 再次改变系统图标。
    if savedApplicationIcon != applicationIcon {
      defaults.set(applicationIcon.rawValue, forKey: Keys.applicationIconStyle)
    }
    showMainWindowOnLaunch =
      defaults.object(forKey: Keys.showMainWindowOnLaunch) as? Bool ?? true
    speedTestBudget =
      defaults.string(forKey: Keys.speedTestBudget).flatMap(SpeedTestBudget.init(rawValue:))
      ?? .full
    speedTestRoute =
      defaults.string(forKey: Keys.speedTestRoute).flatMap(SpeedRoute.init(rawValue:)) ?? .direct
    cleanPrefersTrash = defaults.bool(forKey: Keys.cleanPrefersTrash)
    cleanExcludedPaths = CleanupExclusions.normalized(
      defaults.stringArray(forKey: Keys.cleanExcludedPaths) ?? [])
    cleanSelectedRuleIDs = defaults.stringArray(forKey: Keys.cleanSelectedRuleIDs).map(Set.init)
    cleanObservedApplicationRuleIDs = Set(
      defaults.stringArray(forKey: Keys.cleanObservedApplicationRuleIDs) ?? [])
    projectPurgeConfiguredPaths = defaults.stringArray(forKey: Keys.projectPurgeConfiguredPaths)
    let spacing = defaults.integer(forKey: Keys.menuBarItemSpacing)
    menuBarFoldingEnabled = defaults.bool(forKey: Keys.menuBarFoldingEnabled)
    menuBarFoldingCollapsed = defaults.bool(forKey: Keys.menuBarFoldingCollapsed)
    menuBarItemSpacing = Self.menuBarSpacingOptions.contains(spacing) ? spacing : 8
    let savedMenuBarLayout = defaults.string(forKey: Keys.menuBarLayout).flatMap(
      MenuBarLayout.init(rawValue:))
    // 旧版可能从未保存布局；沿用已有安装的独立模式，只给全新安装启用聚合模式。
    let initialMenuBarLayout =
      savedMenuBarLayout ?? (items != nil || savedAIMenuBarProviders != nil ? .separate : .combined)
    menuBarLayout = initialMenuBarLayout
    combinedItemDetailsEnabled = defaults.bool(forKey: Keys.combinedItemDetailsEnabled)
    if savedMenuBarLayout == nil {
      // 固化首次选择，避免下次启动时被本次写入的其他默认设置误判为旧版安装。
      defaults.set(initialMenuBarLayout.rawValue, forKey: Keys.menuBarLayout)
    }
    let savedPopoverOrders = Self.normalizedPopoverSectionOrders(
      defaults.dictionary(forKey: Keys.popoverSectionOrders) as? [String: [String]] ?? [:])
    popoverSectionOrders = savedPopoverOrders
    wifiDetailsExpanded = defaults.bool(forKey: Keys.wifiDetailsExpanded)
    expandedPopoverSections = Set(
      (defaults.stringArray(forKey: Keys.expandedPopoverSections) ?? []).compactMap(
        PopoverSection.init(rawValue:)))
    var savedHiddenSections =
      defaults.stringArray(forKey: Keys.hiddenPopoverSections)
      .map { Set($0.compactMap(PopoverSection.init(rawValue:))) } ?? PopoverSection.hiddenByDefault
    let savedCustomContent = defaults.object(forKey: Keys.customPopoverContentEnabled) as? Bool
    if savedCustomContent == nil, savedPopoverOrders.isEmpty,
      savedHiddenSections == PopoverSection.legacyHiddenByDefault
    {
      savedHiddenSections = PopoverSection.hiddenByDefault
      defaults.set(
        savedHiddenSections.map(\.rawValue).sorted(), forKey: Keys.hiddenPopoverSections)
    }
    hiddenPopoverSections = savedHiddenSections
    // 升级时保留已有自定义效果，并固化开关，避免关闭后被旧配置再次自动开启。
    let initialCustomContent =
      savedCustomContent
      ?? (!savedPopoverOrders.isEmpty || savedHiddenSections != PopoverSection.hiddenByDefault)
    customPopoverContentEnabled = initialCustomContent
    defaults.set(initialCustomContent, forKey: Keys.customPopoverContentEnabled)
    probeEnabled = defaults.object(forKey: Keys.probeEnabled) as? Bool ?? true
    probeInBackground = defaults.object(forKey: Keys.probeInBackground) as? Bool ?? true
    probeTarget =
      defaults.string(forKey: Keys.probeTarget).flatMap(ProbeTarget.init(rawValue:)) ?? .cloudflare
    publicIPLookup = defaults.object(forKey: Keys.publicIPLookup) as? Bool ?? true
    updateCheckSchedule =
      defaults.string(forKey: Keys.updateCheckSchedule)
      .flatMap(UpdateCheckSchedule.init(rawValue:))
      ?? ((defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? true) ? .daily : .never)
    historyEnabled = defaults.object(forKey: Keys.historyEnabled) as? Bool ?? true
    language =
      defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
    let storedHotKeys =
      defaults.data(forKey: Keys.hotKeys).flatMap {
        try? JSONDecoder().decode([String: HotKey].self, from: $0)
      } ?? [:]
    hotKeys = Dictionary(
      uniqueKeysWithValues: storedHotKeys.compactMap { key, value in
        HotKeyAction(rawValue: key).map { ($0, value) }
      })
    notifyUpdates = defaults.object(forKey: Keys.notifyUpdates) as? Bool ?? true
    enabledAlerts = Set(
      defaults.stringArray(forKey: Keys.enabledAlerts)?.compactMap(AlertKind.init(rawValue:)) ?? [])
    alertCPUTemperature =
      Self.alertTemperatureOptions.contains(defaults.integer(forKey: Keys.alertCPUTemperature))
      ? defaults.integer(forKey: Keys.alertCPUTemperature) : 95
    alertCPULoad =
      Self.alertLoadOptions.contains(defaults.integer(forKey: Keys.alertCPULoad))
      ? defaults.integer(forKey: Keys.alertCPULoad) : 80
    cpuSharePerCore = defaults.bool(forKey: Keys.cpuSharePerCore)
    cpuChartSeconds =
      Self.cpuChartOptions.contains(defaults.integer(forKey: Keys.cpuChartSeconds))
      ? defaults.integer(forKey: Keys.cpuChartSeconds) : 60
    // 仅在没有偏好时确定默认值；后续语言、地区变化及备份恢复不重置用户选择。
    if savedCalendarPreferences == nil {
      defaults.set(try? JSONEncoder().encode(calendarPreferences), forKey: Keys.calendarPreferences)
    }
    if savedCalendarFeatures == nil {
      defaults.set(calendarFeatures.map(\.rawValue).sorted(), forKey: Keys.calendarFeatures)
    }
    if menuBarLayout == .iconOnly {
      if savedTrio == nil { enableTrioSources(trio.sources) }
      // 只启用迁移后新加入的来源，保留其他模块明确关闭的状态。
      if !migratedTrioSources.isEmpty { enableTrioSources(migratedTrioSources) }
    }
    // 首次采用系统的周起始日并保存，之后系统设置变化不覆盖用户选择。
    if savedCalendarFirstWeekday == nil {
      defaults.set(calendarFirstWeekday, forKey: Keys.calendarFirstWeekday)
    }
  }

  /// 聚合采用自定义顺序；独立图标仍由 macOS 的 ⌘ 拖动排序。
  var orderedMenuBarItems: [MenuBarItem] {
    let order = menuBarLayout == .combined ? menuBarOrder : MenuBarItem.allCases
    return order.filter { item in
      menuBarItems.contains(item) && isModuleEnabled(for: item)
    }
  }

  var orderedOverviewItems: [MenuBarItem] {
    guard menuBarLayout == .combined, customMenuBarPlacementEnabled else {
      return orderedMenuBarItems
    }
    return menuBarOrder.filter { combinedOverviewItems.contains($0) && isModuleEnabled(for: $0) }
  }

  private static func normalizedMenuBarOrder(_ order: [MenuBarItem]) -> [MenuBarItem] {
    var seen: Set<MenuBarItem> = []
    return (order + MenuBarItem.allCases).filter { seen.insert($0).inserted }
  }

  func setMenuBarOrder(_ order: [MenuBarItem]) {
    let normalized = Self.normalizedMenuBarOrder(order)
    if menuBarOrder != normalized { menuBarOrder = normalized }
  }

  /// 跳过当前硬件不可用的项目，避免点一次移动却没有可见变化。
  func moveMenuBarItem(
    _ item: MenuBarItem, by offset: Int, among available: [MenuBarItem] = MenuBarItem.allCases
  ) {
    guard offset == -1 || offset == 1 else { return }
    let visible = menuBarOrder.filter { available.contains($0) }
    guard let index = visible.firstIndex(of: item), visible.indices.contains(index + offset),
      let source = menuBarOrder.firstIndex(of: item),
      let destination = menuBarOrder.firstIndex(of: visible[index + offset])
    else { return }
    var order = menuBarOrder
    order.swapAt(source, destination)
    setMenuBarOrder(order)
  }

  func isModuleEnabled(_ module: MonitoringModule) -> Bool {
    enabledMonitoringModules.contains(module)
  }

  /// v1.2.0 之后温度、功耗、温度菜单项和 CPU 温度告警从 thermal 移到 battery（能耗），thermal 只管风扇；
  /// 偏好沿用原标识，因此一次性按旧语义修正：
  /// - 旧版散热开、电池关：开启能耗，让温度相关功能延续；
  /// - 旧版散热关、电池开：旧版不生效的 CPU 温度告警保持关闭，不因迁移突然开始提醒。
  /// 没有保存模块集合时为默认全开，无需迁移；新安装同样只写标记。
  static func migrateEnergyModules(_ defaults: UserDefaults) {
    guard !defaults.bool(forKey: Keys.energyModulesMigrated) else { return }
    defer { defaults.set(true, forKey: Keys.energyModulesMigrated) }
    guard var modules = defaults.stringArray(forKey: "enabledMonitoringModules") else { return }
    let thermal = modules.contains(MonitoringModule.thermal.rawValue)
    let battery = modules.contains(MonitoringModule.battery.rawValue)
    if thermal && !battery {
      modules.append(MonitoringModule.battery.rawValue)
      defaults.set(modules.sorted(), forKey: "enabledMonitoringModules")
    } else if !thermal && battery, var alerts = defaults.stringArray(forKey: Keys.enabledAlerts),
      alerts.contains(AlertKind.cpuTemperature.rawValue)
    {
      alerts.removeAll { $0 == AlertKind.cpuTemperature.rawValue }
      defaults.set(alerts, forKey: Keys.enabledAlerts)
    }
  }

  func isModuleEnabled(for item: MenuBarItem) -> Bool {
    // 电池与显示器可只展示基础信息；Hosts 配置独立于任何监控模块。
    if item == .hosts { return hostsEnabled }
    if item == .display || item == .battery { return true }
    if let module = item.monitoringModule { return isModuleEnabled(module) }
    return item == .aiUsage ? aiUsageEnabled : audioEnabled
  }

  func setModuleEnabled(_ module: MonitoringModule, _ enabled: Bool) {
    if enabled {
      enabledMonitoringModules.insert(module)
    } else {
      enabledMonitoringModules.remove(module)
    }
  }

  /// 功能关闭时保留用户选择，但不运行提醒的监听、轮询或通知。
  var activeAlerts: Set<AlertKind> { enabledAlerts.filter { isModuleEnabled($0.monitoringModule) } }

  func isEnabled(_ item: MenuBarItem) -> Bool {
    menuBarItems.contains(item) && isModuleEnabled(for: item)
  }

  func style(for item: MenuBarItem) -> MenuBarStyle {
    (styleOverrides[item] ?? menuBarStyle).resolved(for: item)
  }

  /// nil 表示跟随整体风格
  func setStyleOverride(_ style: MenuBarStyle?, for item: MenuBarItem) {
    styleOverrides[item] = style
  }

  /// 渲染与采集需求共用生效后的可见性，避免关闭自定义后仍按隐藏配置采样。
  func isVisible(_ section: PopoverSection) -> Bool {
    let hidden =
      customPopoverContentEnabled ? hiddenPopoverSections : PopoverSection.hiddenByDefault
    return !hidden.contains(section)
  }

  /// 追加版本升级中新出现的区块，不改变用户已有顺序。
  func orderedPopoverSections(for item: MenuBarItem) -> [PopoverSection] {
    let saved = popoverSectionOrders[item] ?? []
    return saved + item.popoverSections.filter { !saved.contains($0) }
  }

  /// 只编辑设备支持的内容；不支持的区块仍保留原有顺序和显示偏好。
  func editablePopoverSections(
    for item: MenuBarItem, hasBattery: Bool, supportsFans: Bool
  ) -> [PopoverSection] {
    orderedPopoverSections(for: item).filter { section in
      switch section {
      case .batteryHistory, .batteryHealth: hasBattery
      case .thermalFans: supportsFans
      default: true
      }
    }
  }

  func popoverSections(for item: MenuBarItem, isDetailPage: Bool = false) -> [PopoverSection] {
    if isDetailPage { return item.popoverSections }
    let order =
      customPopoverContentEnabled ? orderedPopoverSections(for: item) : item.popoverSections
    return order.filter { isVisible($0) }
  }

  func movePopoverSection(
    _ section: PopoverSection, for item: MenuBarItem, by offset: Int,
    among sections: [PopoverSection]? = nil
  ) {
    var order = orderedPopoverSections(for: item)
    var editable = sections ?? order
    guard order.filter({ editable.contains($0) }) == editable,
      let source = editable.firstIndex(of: section)
    else { return }
    let (destination, overflow) = source.addingReportingOverflow(offset)
    guard !overflow, editable.indices.contains(destination), source != destination else { return }
    let indices = order.indices.filter { editable.contains(order[$0]) }
    editable.remove(at: source)
    editable.insert(section, at: destination)
    // 只替换可编辑的位置，避免移动越过设备不支持的区块时出现空操作。
    for (index, replacement) in zip(indices, editable) { order[index] = replacement }
    popoverSectionOrders[item] = order
  }

  func resetPopoverSectionOrder(for item: MenuBarItem) {
    popoverSectionOrders[item] = nil
  }

  func setPopoverSectionOrders(_ stored: [String: [String]]) {
    let normalized = Self.normalizedPopoverSectionOrders(stored)
    if popoverSectionOrders != normalized { popoverSectionOrders = normalized }
  }

  private static func normalizedPopoverSectionOrders(
    _ stored: [String: [String]]
  ) -> [MenuBarItem: [PopoverSection]] {
    var result: [MenuBarItem: [PopoverSection]] = [:]
    for item in MenuBarItem.allCases {
      guard let saved = stored[item.rawValue], !item.popoverSections.isEmpty else { continue }
      let allowed = Set(item.popoverSections)
      var seen = Set<PopoverSection>()
      let order = saved.compactMap(PopoverSection.init(rawValue:)).filter {
        allowed.contains($0) && seen.insert($0).inserted
      }
      if !order.isEmpty { result[item] = order }
    }
    return result
  }

  func isExpanded(_ section: PopoverSection) -> Bool { expandedPopoverSections.contains(section) }

  func setExpanded(_ section: PopoverSection, _ expanded: Bool) {
    if expanded {
      expandedPopoverSections.insert(section)
    } else {
      expandedPopoverSections.remove(section)
    }
  }

  func setVisible(_ section: PopoverSection, _ visible: Bool) {
    if visible {
      hiddenPopoverSections.remove(section)
    } else {
      hiddenPopoverSections.insert(section)
    }
  }

  func setEnabled(_ item: MenuBarItem, _ enabled: Bool) {
    if enabled {
      if item != .battery, let module = item.monitoringModule { setModuleEnabled(module, true) }
      if item == .aiUsage { aiUsageEnabled = true }
      if item == .audio { audioEnabled = true }
      menuBarItems.insert(item)
    } else {
      menuBarItems.remove(item)
    }
  }

  func setOverviewEnabled(_ item: MenuBarItem, _ enabled: Bool) {
    if enabled {
      // 已保留的选择也须能重新启用已关闭的功能。
      if item != .battery, let module = item.monitoringModule { setModuleEnabled(module, true) }
      if item == .aiUsage { aiUsageEnabled = true }
      if item == .audio { audioEnabled = true }
      combinedOverviewItems.insert(item)
    } else {
      combinedOverviewItems.remove(item)
    }
  }

  private enum Keys {
    static let clipboardHistoryEnabled = "clipboardHistory.enabled"
    static let imageUploadEnabled = "imageUpload.enabled"
    static let restEnabled = "restEnabled"
    static let wellnessEnabled = "wellnessEnabled"
    static let lastTimerAndBreaksTab = "lastTimerAndBreaksTab"
    static let showsTimerInMenuBar = "showsTimerInMenuBar"
    static let showsWellnessInMenuBar = "showsWellnessInMenuBar"
    static let wellnessPreferences = "wellnessPreferences"
    static let restWorkMinutes = "restWorkMinutes"
    static let restBreakMinutes = "restBreakMinutes"
    static let restLongBreakMinutes = "restLongBreakMinutes"
    static let restCycleEnabled = "restCycleEnabled"
    static let restMode = "restMode"
    static let restSound = "restSound"
    static let restCustomAudio = "restCustomAudio"
    static let restHUDStyle = "restHUDStyle"
    static let calendarEnabled = "calendarEnabled"
    static let calendarPreferences = "calendarPreferences"
    static let calendarNotificationsEnabled = "calendarNotificationsEnabled"
    static let calendarNotificationLeadTime = "calendarNotificationLeadTime"
    static let calendarNotificationSchedule = "calendarNotificationSchedule"
    static let calendarFeatures = "calendarFeatures"
    static let calendarFirstWeekday = "calendarFirstWeekday"
    static let menuBarItems = "menuBarItems"
    static let customMenuBarPlacementEnabled = "customMenuBarPlacementEnabled"
    static let combinedOverviewItems = "combinedOverviewItems"
    static let menuBarOrder = "menuBarOrder"
    static let menuBarStyle = "menuBarStyle"
    static let menuBarValueOnTop = "menuBarValueOnTop"
    static let networkStyle = "networkStyle"
    static let networkMenuColors = "networkMenuColors"
    static let networkLocationStyle = "networkLocationStyle"
    static let styleOverrides = "styleOverrides"
    static let refreshSeconds = "refreshSeconds"
    static let aiUsageEnabled = "aiUsageEnabled"
    static let cleanerEnabled = "cleanerEnabled"
    static let hostsEnabled = "hostsEnabled"
    static let hostsMenuBarPlacement = "hostsMenuBarPlacement"
    static let dashboardEnabled = "dashboardEnabled"
    static let dashboardTailscaleEnabled = "dashboardTailscaleEnabled"
    static let dashboardPort = "dashboardPort"
    static let commandBarEnabled = "commandBarEnabled"
    static let appClonesEnabled = "appClonesEnabled"
    static let launchpadEnabled = "launchpadEnabled"
    static let launchpadPinchFingers = "launchpadPinchFingers"
    static let launchpadHotCorner = "launchpadHotCorner"
    static let processesEnabled = "processesEnabled"
    static let portsEnabled = "portsEnabled"
    static let portsPlacement = "portsPlacement"
    static let aiUsageShowsLocalUsage = "aiUsageShowsLocalUsage"
    static let aiQuotaShowsRemaining = "aiQuotaShowsRemaining"
    static let aiQuotaSelectedProvider = "aiQuotaSelectedProvider"
    static let aiMenuBarProviders = "aiMenuBarProviders"
    static let aiMenuBarProviderOrder = "aiMenuBarProviderOrder"
    static let aiPreferredAccounts = "aiPreferredAccounts"
    static let aiWidgetShowsResetRing = "aiWidgetShowsResetRing"
    static let aiUsageWesternUnits = "aiUsageWesternUnits"
    static let aiUsageRefreshMinutes = "aiUsageRefreshMinutes"
    static let colorizeHighLoad = "colorizeHighLoad"
    static let loadSensitivity = "loadSensitivity"
    static let bluetoothLowBatteryInMenuBar = "bluetoothLowBatteryInMenuBar"
    static let useFahrenheit = "useFahrenheit"
    static let keepAwakeStopOnUnplug = "keepAwakeStopOnUnplug"
    static let keepAwakeStopOnLowBattery = "keepAwakeStopOnLowBattery"
    static let lidModeBatteryFloor = "lidModeBatteryFloor"
    static let fanSafetyTemperature = "fanSafetyTemperature"
    static let panelTab = "panelTab"
    static let appearance = "appearance"
    static let showDockIcon = "showDockIcon"
    static let applicationIconStyle = "applicationIconStyle"
    static let showMainWindowOnLaunch = "showMainWindowOnLaunch"
    static let speedTestBudget = "speedTestBudget"
    static let speedTestRoute = "speedTestRoute"
    static let cleanPrefersTrash = "cleanPrefersTrash"
    static let cleanExcludedPaths = "cleanExcludedPaths"
    static let cleanSelectedRuleIDs = "cleanSelectedRuleIDs"
    static let cleanObservedApplicationRuleIDs = "cleanObservedApplicationRuleIDs"
    static let projectPurgeConfiguredPaths = "projectPurgeConfiguredPaths"
    static let menuBarFoldingEnabled = "menuBarFoldingEnabled"
    static let menuBarFoldingCollapsed = "menuBarFoldingCollapsed"
    static let menuBarItemSpacing = "menuBarItemSpacing"
    static let menuBarLayout = "menuBarLayout"
    static let combinedItemDetailsEnabled = "combinedItemDetailsEnabled"
    static let customPopoverContentEnabled = "customPopoverContentEnabled"
    static let hiddenPopoverSections = "hiddenPopoverSections"
    static let popoverSectionOrders = "popoverSectionOrders"
    static let wifiDetailsExpanded = "wifiDetailsExpanded"
    static let expandedPopoverSections = "expandedPopoverSections"
    static let probeEnabled = "probeEnabled"
    static let probeInBackground = "probeInBackground"
    static let probeTarget = "probeTarget"
    static let publicIPLookup = "publicIPLookup"
    static let autoCheckUpdates = "autoCheckUpdates"
    static let updateCheckSchedule = "updateCheckSchedule"
    static let historyEnabled = "historyEnabled"
    static let hotKeys = "hotKeys"
    static let language = "language"
    static let enabledAlerts = "enabledAlerts"
    static let energyModulesMigrated = "energyModulesMigrated"
    static let notifyUpdates = "notifyUpdates"
    static let alertCPUTemperature = "alertCPUTemperature"
    static let alertCPULoad = "alertCPULoad"
    static let cpuSharePerCore = "cpuSharePerCore"
    static let cpuChartSeconds = "cpuChartSeconds"
  }
}
