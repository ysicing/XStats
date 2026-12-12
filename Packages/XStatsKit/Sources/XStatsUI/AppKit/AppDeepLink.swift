// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later
import AppControl
import Foundation

/// 启动器可用的固定路由；协议名称独立于偏好设置枚举，不接受任意命令或文件路径。
enum AppDeepLink: Equatable, Sendable {
  enum RestAction: String, Sendable { case start, pause, toggle, reset, skip, hud }
  enum KeepAwakeAction: String, Sendable { case start, stop, toggle }
  case open(PanelTab?)
  case panel(MenuBarItem?)
  case calendar, speedTest, egress
  case rest(RestAction)
  case keepAwake(KeepAwakeAction)
  case finderCreate(UUID)
  case finderUpload(UUID)

  static let pages: [String: PanelTab] = Dictionary(
    uniqueKeysWithValues: ControlPage.allCases.map { route in
      let page: PanelTab =
        switch route {
        case .overview: .overview
        case .system: .system
        case .history: .history
        case .aiUsage: .aiUsage
        case .activity: .activity
        case .cpu: .cpu
        case .gpu: .gpu
        case .memory: .memory
        case .disk: .disk
        case .network: .network
        case .thermal: .thermal
        case .battery: .battery
        case .processes: .processes
        case .ports: .ports
        case .audio: .audio
        case .connections: .connections
        case .keepAwake: .keepAwake
        case .rest: .rest
        case .wellness: .wellness
        case .cleaner: .cleaner
        case .uninstaller: .uninstaller
        case .startupItems: .startupItems
        case .settings: .settingsGeneral
        case .settingsGeneral: .settingsGeneral
        case .settingsAutomation: .settingsAutomation
        case .settingsShortcuts: .settingsShortcuts
        case .settingsFeatures: .settingsFeatures
        case .settingsMenuBar: .settingsMenuBar
        case .settingsSync: .settingsSync
        case .settingsNotifications: .settingsNotifications
        case .settingsHelper: .settingsHelper
        case .settingsAbout: .settingsAbout
        }
      return (route.rawValue, page)
    })
  static let panels: [String: MenuBarItem] = [
    "cpu": .cpu, "gpu": .gpu, "memory": .memory, "network": .network, "disk": .disk,
    "temperature": .temperature, "fan": .fan, "battery": .battery,
    "ai-usage": .aiUsage, "display": .display, "audio": .audio, "hosts": .hosts,
  ]

  init?(url: URL) {
    guard url.absoluteString.utf8.count <= 2048,
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.scheme?.lowercased() == "xstats",
      parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil,
      parts.fragment == nil,
      !parts.percentEncodedPath.contains("%"), let host = parts.host?.lowercased()
    else { return nil }
    let path = parts.path.hasPrefix("/") ? String(parts.path.dropFirst()) : parts.path
    switch host {
    case "open":
      if path.isEmpty {
        self = .open(nil)
      } else if let page = Self.pages[path] {
        self = .open(page)
      } else if path == "calendar" {
        self = .calendar
      } else if path == "speed-test" {
        self = .speedTest
      } else if path == "egress" {
        self = .egress
      } else {
        return nil
      }
    case "panel":
      if path == "overview" {
        self = .panel(nil)
      } else if let item = Self.panels[path] {
        self = .panel(item)
      } else {
        return nil
      }
    case "rest":
      guard let action = RestAction(rawValue: path) else { return nil }
      self = .rest(action)
    case "keep-awake":
      guard let action = KeepAwakeAction(rawValue: path) else { return nil }
      self = .keepAwake(action)
    case "finder-create":
      guard let identifier = UUID(uuidString: path) else { return nil }
      self = .finderCreate(identifier)
    case "finder-upload":
      guard let identifier = UUID(uuidString: path) else { return nil }
      self = .finderUpload(identifier)
    default: return nil
    }
  }

  @MainActor static func openPage(_ requested: PanelTab?, in model: AppModel) {
    let destination = requested.map { page($0, settings: model.settings) }
    if destination == .settingsFeatures,
      requested == .rest || requested == .wellness || requested == .activity
    {
      model.featureSettingsTab = .optional
    }
    model.openMainWindow(destination)
  }

  @MainActor static func page(_ requested: PanelTab, settings: AppSettings) -> PanelTab {
    switch requested {
    case .rest where !settings.restEnabled,
      .wellness where !settings.wellnessEnabled,
      .activity where !settings.activityFeatureEnabled,
      .audio where !settings.audioEnabled,
      .connections where !settings.canViewNetworkConnections,
      .processes where !settings.processesEnabled, .ports where !settings.portsEnabled,
      .cleaner where !settings.cleanerEnabled,
      .aiUsage where !settings.aiUsageEnabled:
      return .settingsFeatures
    case .ports where !settings.portsPlacement.includesSidebar:
      return .network
    case .startupItems:
      settings.appServicesSection = .startup
      return .uninstaller
    default: return requested
    }
  }
}
