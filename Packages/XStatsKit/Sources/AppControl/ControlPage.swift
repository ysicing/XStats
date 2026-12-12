// SPDX-License-Identifier: AGPL-3.0-or-later

/// CLI 与深链共用固定路由，避免 CLI 链接整个 UI 模块。
public enum ControlPage: String, CaseIterable, Sendable {
  case overview
  case system
  case history
  case aiUsage = "ai-usage"
  case activity
  case cpu
  case gpu
  case memory
  case disk
  case network
  case thermal
  case battery
  case processes
  case ports
  case audio
  case connections
  case keepAwake = "keep-awake"
  case rest
  case wellness
  case cleaner
  case uninstaller
  case startupItems = "startup-items"
  case settings
  case settingsGeneral = "settings/general"
  case settingsAutomation = "settings/automation"
  case settingsShortcuts = "settings/shortcuts"
  case settingsFeatures = "settings/features"
  case settingsMenuBar = "settings/menu-bar"
  case settingsSync = "settings/sync"
  case settingsNotifications = "settings/notifications"
  case settingsHelper = "settings/helper"
  case settingsAbout = "settings/about"
}
