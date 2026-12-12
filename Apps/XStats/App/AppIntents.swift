// SPDX-License-Identifier: AGPL-3.0-or-later

import AppControl
import AppIntents
import Foundation
import Localization
import Metrics

// 系统在编译期提取意图、参数和枚举，无法执行 tr()。AppIntents.strings 与应用翻译表同源。
enum SnapshotMetric: String, AppEnum {
  case cpu, memory, disk, battery, network

  static var typeDisplayRepresentation: TypeDisplayRepresentation {
    .init(name: LocalizedStringResource("指标", table: "AppIntents"))
  }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [
      .cpu: .init(title: "CPU"),
      .memory: .init(title: LocalizedStringResource("内存", table: "AppIntents")),
      .disk: .init(title: LocalizedStringResource("磁盘", table: "AppIntents")),
      .battery: .init(title: LocalizedStringResource("电池", table: "AppIntents")),
      .network: .init(title: LocalizedStringResource("网络", table: "AppIntents")),
    ]
  }

  // 仅在快捷指令运行时采集所选项。CPU 和网速需要两次读数，不启动后台监控。
  func summary() async throws -> String {
    let fraction: Double?
    switch self {
    case .cpu:
      var sampler = CPUSampler()
      _ = sampler.sample()
      try await Task.sleep(for: .milliseconds(500))
      fraction = sampler.sample()?.total
    case .memory: fraction = MemorySampler().sample()?.usedFraction
    case .disk: fraction = DiskSampler.sample()?.usedFraction
    case .battery: fraction = BatterySampler.sample()?.level
    case .network:
      var sampler = NetworkSampler()
      let first = sampler.sample()
      try await Task.sleep(for: .milliseconds(500))
      guard let rate = sampler.sample(), let name = rate.interfaceName, name == first?.interfaceName
      else {
        return tr("暂无数据")
      }
      let down = Format.bytes(rate.downloadBytesPerSecond)
      let up = Format.bytes(rate.uploadBytesPerSecond)
      return tr("下载 \(down)/s，上传 \(up)/s")
    }
    guard let fraction, let title = Self.caseDisplayRepresentations[self]?.title else {
      return tr("暂无数据")
    }
    let percent = fraction.formatted(.percent.precision(.fractionLength(1)).locale(L10n.locale))
    return "\(String(localized: title)) \(percent)"
  }
}

struct GetMetricSnapshotIntent: AppIntent {
  static var title: LocalizedStringResource {
    LocalizedStringResource("获取系统指标", table: "AppIntents")
  }
  static var description: IntentDescription? {
    .init(LocalizedStringResource("读取所选指标的当前值。", table: "AppIntents"))
  }
  static var openAppWhenRun: Bool { false }

  @Parameter(title: LocalizedStringResource("指标", table: "AppIntents"), default: .cpu)
  var metric: SnapshotMetric

  func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
    let summary = try await metric.summary()
    return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
  }
}

enum AwakeDuration: Int, AppEnum {
  case minutes15 = 15
  case hour1 = 60
  case hours2 = 120
  case hours4 = 240
  case unlimited = 0
  static var typeDisplayRepresentation: TypeDisplayRepresentation {
    .init(name: LocalizedStringResource("时长", table: "AppIntents"))
  }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [
      .minutes15: .init(title: LocalizedStringResource("15 分钟", table: "AppIntents")),
      .hour1: .init(title: LocalizedStringResource("1 小时", table: "AppIntents")),
      .hours2: .init(title: LocalizedStringResource("2 小时", table: "AppIntents")),
      .hours4: .init(title: LocalizedStringResource("4 小时", table: "AppIntents")),
      .unlimited: .init(title: LocalizedStringResource("不限", table: "AppIntents")),
    ]
  }
}

struct ToggleKeepAwakeIntent: AppIntent {
  static var title: LocalizedStringResource {
    LocalizedStringResource("切换防休眠", table: "AppIntents")
  }
  static var description: IntentDescription? {
    .init(LocalizedStringResource("按指定时长开启防休眠，已开启时则关闭。", table: "AppIntents"))
  }

  @Parameter(title: LocalizedStringResource("时长", table: "AppIntents"), default: .hour1)
  var duration: AwakeDuration

  func perform() async throws -> some IntentResult {
    try await ControlInbox.send(.toggleKeepAwake(minutes: duration.rawValue))
    return .result()
  }
}

enum RestCommand: String, AppEnum {
  case startPause, reset, skip
  static var typeDisplayRepresentation: TypeDisplayRepresentation {
    .init(name: LocalizedStringResource("动作", table: "AppIntents"))
  }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [
      .startPause: .init(title: LocalizedStringResource("开始或暂停", table: "AppIntents")),
      .reset: .init(title: LocalizedStringResource("重置", table: "AppIntents")),
      .skip: .init(title: LocalizedStringResource("跳过", table: "AppIntents")),
    ]
  }
}

struct ControlRestIntent: AppIntent {
  static var title: LocalizedStringResource {
    LocalizedStringResource("控制番茄钟", table: "AppIntents")
  }
  static var description: IntentDescription? {
    .init(LocalizedStringResource("开始、暂停、重置或跳过当前阶段。", table: "AppIntents"))
  }

  @Parameter(title: LocalizedStringResource("动作", table: "AppIntents"), default: .startPause)
  var action: RestCommand

  func perform() async throws -> some IntentResult {
    switch action {
    case .startPause: try await ControlInbox.send(.startPause)
    case .reset: try await ControlInbox.send(.reset)
    case .skip: try await ControlInbox.send(.skip)
    }
    return .result()
  }
}

enum XStatsPage: String, AppEnum {
  case overview, system, history, activity, cpu, gpu, memory, disk, network, thermal, battery
  case processes, ports, audio, connections, rest, wellness, cleaner, uninstaller
  case aiUsage = "ai-usage"
  case keepAwake = "keep-awake"
  case startupItems = "startup-items"
  case general = "settings/general"
  case shortcuts = "settings/shortcuts"
  case automation = "settings/automation"
  case features = "settings/features"
  case menuBar = "settings/menu-bar"
  case sync = "settings/sync"
  case notifications = "settings/notifications"
  case helper = "settings/helper"
  case about = "settings/about"

  static var typeDisplayRepresentation: TypeDisplayRepresentation {
    .init(name: LocalizedStringResource("页面", table: "AppIntents"))
  }
  static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
    [
      .overview: .init(title: LocalizedStringResource("仪表盘", table: "AppIntents")),
      .system: .init(title: LocalizedStringResource("本机信息", table: "AppIntents")),
      .history: .init(title: LocalizedStringResource("历史", table: "AppIntents")),
      .activity: .init(title: LocalizedStringResource("应用活动", table: "AppIntents")),
      .cpu: .init(title: LocalizedStringResource("CPU", table: "AppIntents")),
      .gpu: .init(title: LocalizedStringResource("GPU", table: "AppIntents")),
      .memory: .init(title: LocalizedStringResource("内存", table: "AppIntents")),
      .disk: .init(title: LocalizedStringResource("磁盘", table: "AppIntents")),
      .network: .init(title: LocalizedStringResource("网络", table: "AppIntents")),
      .thermal: .init(title: LocalizedStringResource("风扇", table: "AppIntents")),
      .battery: .init(title: LocalizedStringResource("能耗", table: "AppIntents")),
      .processes: .init(title: LocalizedStringResource("进程", table: "AppIntents")),
      .ports: .init(title: LocalizedStringResource("端口", table: "AppIntents")),
      .audio: .init(title: LocalizedStringResource("音频", table: "AppIntents")),
      .connections: .init(title: LocalizedStringResource("网络监视器", table: "AppIntents")),
      .rest: .init(title: LocalizedStringResource("计时", table: "AppIntents")),
      .wellness: .init(title: LocalizedStringResource("休息", table: "AppIntents")),
      .cleaner: .init(title: LocalizedStringResource("清理优化", table: "AppIntents")),
      .uninstaller: .init(title: LocalizedStringResource("应用服务", table: "AppIntents")),
      .aiUsage: .init(title: LocalizedStringResource("AI", table: "AppIntents")),
      .keepAwake: .init(title: LocalizedStringResource("防休眠", table: "AppIntents")),
      .startupItems: .init(title: LocalizedStringResource("启动项", table: "AppIntents")),
      .general: .init(title: LocalizedStringResource("通用", table: "AppIntents")),
      .shortcuts: .init(title: LocalizedStringResource("快捷键", table: "AppIntents")),
      .automation: .init(title: LocalizedStringResource("自动化", table: "AppIntents")),
      .features: .init(title: LocalizedStringResource("功能", table: "AppIntents")),
      .menuBar: .init(title: LocalizedStringResource("菜单栏", table: "AppIntents")),
      .sync: .init(title: LocalizedStringResource("同步", table: "AppIntents")),
      .notifications: .init(title: LocalizedStringResource("通知", table: "AppIntents")),
      .helper: .init(title: LocalizedStringResource("辅助工具", table: "AppIntents")),
      .about: .init(title: LocalizedStringResource("关于", table: "AppIntents")),
    ]
  }
}

struct OpenPageIntent: AppIntent {
  static var title: LocalizedStringResource { LocalizedStringResource("打开页面", table: "AppIntents") }
  static var description: IntentDescription? {
    .init(LocalizedStringResource("在 XStats 主窗口打开所选页面。", table: "AppIntents"))
  }
  static var openAppWhenRun: Bool { true }

  @Parameter(title: LocalizedStringResource("页面", table: "AppIntents"), default: .overview)
  var page: XStatsPage

  func perform() async throws -> some IntentResult {
    try await ControlInbox.send(.openPage(page.rawValue))
    return .result()
  }
}

struct XStatsShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: GetMetricSnapshotIntent(), phrases: ["用 \(.applicationName) 获取系统指标"],
      shortTitle: LocalizedStringResource("获取系统指标", table: "AppIntents"), systemImageName: "cpu")
    AppShortcut(
      intent: ToggleKeepAwakeIntent(), phrases: ["用 \(.applicationName) 切换防休眠"],
      shortTitle: LocalizedStringResource("切换防休眠", table: "AppIntents"), systemImageName: "moon.zzz"
    )
    AppShortcut(
      intent: ControlRestIntent(), phrases: ["用 \(.applicationName) 控制番茄钟"],
      shortTitle: LocalizedStringResource("控制番茄钟", table: "AppIntents"), systemImageName: "timer")
    AppShortcut(
      intent: OpenPageIntent(), phrases: ["打开 \(.applicationName) 页面"],
      shortTitle: LocalizedStringResource("打开页面", table: "AppIntents"),
      systemImageName: "rectangle.on.rectangle")
  }
}
