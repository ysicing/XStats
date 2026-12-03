// SPDX-License-Identifier: AGPL-3.0-or-later

import Cleaner
import Localization

/// 应用服务的基础分类；数据按页面需求读取，沿用 launchd 权限边界。
public enum AppServicesSection: String, CaseIterable, Sendable {
  case apps, aiTools, homebrew, startup, services, clones

  var title: String {
    switch self {
    case .apps: tr("应用")
    case .aiTools: tr("AI 工具")
    case .homebrew: "Homebrew"
    case .startup: tr("启动项")
    case .services: tr("服务")
    case .clones: tr("应用分身")
    }
  }

  var managesApplications: Bool { self == .apps || self == .homebrew }

  var launchScopes: [LaunchItem.Scope] {
    switch self {
    case .startup: [.user, .allUsers, .system]
    case .apps, .aiTools, .homebrew, .services, .clones: []
    }
  }

  var searchPrompt: String {
    switch self {
    case .apps: tr("搜索应用")
    case .aiTools: tr("搜索 AI 工具")
    case .homebrew: tr("搜索软件包")
    case .startup: tr("搜索启动项")
    case .services: tr("搜索服务")
    case .clones: tr("搜索应用分身")
    }
  }
}
