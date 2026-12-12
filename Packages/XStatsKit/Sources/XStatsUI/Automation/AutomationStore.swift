// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Observation
import OSLog

struct AutomationRule: Identifiable, Codable, Equatable, Sendable {
  enum Comparison: String, Codable, Sendable { case above, below }
  enum Rest: String, Codable, Sendable { case startPause, reset, skip }
  enum Condition: Codable, Equatable, Sendable {
    case cpuThreshold(Comparison, percent: Int)
    case powerPlugged(Bool)
    case wifiSSID(String)
    case displayCountChanged
    case dailyTime(hour: Int, minute: Int, weekday: Int?)
  }
  enum Action: Codable, Equatable, Sendable {
    case setKeepAwake(Bool)
    case keepAwakeFor(minutes: Int)
    case rest(Rest)
    case activateHosts(UUID)
    case openPage(String)
    case setMenuBarLayout(MenuBarLayout)
    case notify(title: String, body: String)
  }

  static let durations = [15, 60, 120, 240]
  var id = UUID()
  var name = ""
  var isEnabled = true
  var condition: Condition = .cpuThreshold(.above, percent: 80)
  var action: Action = .openPage("overview")
  var debounceSeconds = 10
  var minimumIntervalSeconds = 300
  var lastFiredAt: Date?

  var isValid: Bool {
    guard Self.validText(name, limit: 40), (10...600).contains(debounceSeconds),
      (60...86400).contains(minimumIntervalSeconds)
    else { return false }
    switch condition {
    case .cpuThreshold(_, let percent):
      guard (5...100).contains(percent) else { return false }
    case .wifiSSID(let ssid):
      guard Self.validText(ssid, limit: 32), ssid.utf8.count <= 32 else { return false }
    case .dailyTime(let hour, let minute, let weekday):
      guard (0...23).contains(hour), (0...59).contains(minute),
        weekday.map({ (1...7).contains($0) }) ?? true
      else { return false }
    case .powerPlugged, .displayCountChanged: break
    }
    switch action {
    case .keepAwakeFor(let minutes): return Self.durations.contains(minutes)
    case .openPage(let route): return AppDeepLink.pages[route] != nil
    case .notify(let title, let body):
      return Self.validText(title, limit: 60) && Self.validText(body, limit: 200)
    case .setKeepAwake, .rest, .activateHosts, .setMenuBarLayout: return true
    }
  }

  private static func validText(_ value: String, limit: Int) -> Bool {
    value.utf8.count <= limit * 8 && value.count <= limit
      && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && value.rangeOfCharacter(from: .controlCharacters) == nil
  }
}

@MainActor @Observable
final class AutomationStore {
  private struct Document: Codable {
    let version: Int
    let rules: [AutomationRule]
  }

  static let limit = 20
  static let key = "automation.rules.v1"
  private static let log = Logger(subsystem: "work.12306.xstats.app", category: "Automation")
  private let defaults: UserDefaults
  private(set) var rules: [AutomationRule] = []
  @ObservationIgnored var onChange: ((UUID) -> Void)?

  init(defaults: UserDefaults) {
    self.defaults = defaults
    guard defaults.object(forKey: Self.key) != nil else { return }
    guard let data = defaults.data(forKey: Self.key), data.count <= 256 * 1024,
      let document = try? JSONDecoder().decode(Document.self, from: data),
      document.version == 1, document.rules.count <= Self.limit,
      Set(document.rules.map(\.id)).count == document.rules.count,
      document.rules.allSatisfy(\.isValid)
    else {
      Self.log.error("自动化规则数据无效或版本不支持，已停用")
      return
    }
    rules = document.rules
  }

  func triggerStatus(nextDueAt: (UUID) -> Date?) -> [TriggerStatusSnapshot] {
    rules.map { rule in
      // MCP 只公开类型，避免把 SSID、通知正文和 Hosts 配置等参数发给客户端。
      let condition =
        switch rule.condition {
        case .cpuThreshold: "cpuThreshold"
        case .powerPlugged: "powerPlugged"
        case .wifiSSID: "wifiSSID"
        case .displayCountChanged: "displayCountChanged"
        case .dailyTime: "dailyTime"
        }
      let action =
        switch rule.action {
        case .setKeepAwake: "setKeepAwake"
        case .keepAwakeFor: "keepAwakeFor"
        case .rest: "rest"
        case .activateHosts: "activateHosts"
        case .openPage: "openPage"
        case .setMenuBarLayout: "setMenuBarLayout"
        case .notify: "notify"
        }
      return TriggerStatusSnapshot(
        id: rule.id, name: rule.name, enabled: rule.isEnabled, condition: condition, action: action,
        lastFiredAt: rule.lastFiredAt, nextDueAt: rule.isEnabled ? nextDueAt(rule.id) : nil)
    }
  }

  @discardableResult
  func save(_ rule: AutomationRule) -> Bool {
    guard rule.isValid else { return false }
    var updated = rules
    if let index = updated.firstIndex(where: { $0.id == rule.id }) {
      // 编辑期间可能已经触发，不能用旧草稿覆盖新的冷却时间。
      let fired = updated[index].lastFiredAt
      updated[index] = rule
      updated[index].lastFiredAt = fired
    } else {
      guard rules.count < Self.limit else { return false }
      updated.append(rule)
    }
    return persist(updated, changed: rule.id)
  }

  func delete(_ id: UUID) {
    _ = persist(rules.filter { $0.id != id }, changed: id)
  }

  func record(_ fired: [AutomationRule], at now: Date) {
    guard !fired.isEmpty else { return }
    var updated = rules
    for rule in fired {
      guard let index = updated.firstIndex(where: { $0.id == rule.id }) else { continue }
      updated[index].lastFiredAt = now
      Self.log.notice("自动化触发 id=\(rule.id.uuidString, privacy: .public)")
    }
    // 同一批只写一次，不重建观察者或清空其他条件的持续时间。
    _ = persist(updated, changed: nil)
  }

  func test(_ rule: AutomationRule) {
    Self.log.notice("自动化测试，不执行动作 id=\(rule.id.uuidString, privacy: .public)")
  }

  private func persist(_ updated: [AutomationRule], changed: UUID?) -> Bool {
    if updated == rules { return true }
    guard let data = try? JSONEncoder().encode(Document(version: 1, rules: updated)),
      data.count <= 256 * 1024
    else {
      Self.log.error("自动化规则保存失败")
      return false
    }
    defaults.set(data, forKey: Self.key)
    rules = updated
    if let changed { onChange?(changed) }
    return true
  }
}
