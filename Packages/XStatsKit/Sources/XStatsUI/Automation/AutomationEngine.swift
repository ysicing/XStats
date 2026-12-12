// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation

/// 只接收真正采集过的事件。缺测的轮次不计为断开，明确的未知值则打断持续期。
struct AutomationEngine {
  enum Event {
    case cpu(Double?)
    case power(Bool?)
    case wifi(String?)
    case displays(Int)
    case clock
  }

  private struct State {
    var condition: AutomationRule.Condition
    var since: Date?
    var fired = false
    var lastFiredAt: Date?
    var baseline: Int?
    var candidate: Int?
    var deadline: Date?
  }
  private var states: [UUID: State] = [:]
  var calendar = Calendar.autoupdatingCurrent
  private var scheduledTimeZone: String?

  var nextDeadline: Date? { states.values.compactMap(\.deadline).min() }

  func deadline(for id: UUID) -> Date? { states[id]?.deadline }

  mutating func configure(_ rules: [AutomationRule], now: Date, displayCount: Int? = nil) {
    // 暂停时保留原到期点用于补判，但跨时区恢复时须重新定位当地时间。
    let zone = calendar.timeZone.identifier
    let changedZone = scheduledTimeZone != zone
    scheduledTimeZone = zone
    var active: [UUID: State] = [:]
    for rule in rules where rule.isEnabled {
      var state = states[rule.id] ?? State(condition: rule.condition)
      if state.condition != rule.condition { state = State(condition: rule.condition) }
      state.lastFiredAt = rule.lastFiredAt ?? state.lastFiredAt
      switch rule.condition {
      case .dailyTime:
        if changedZone || state.deadline == nil { state.deadline = nextTime(rule, after: now) }
      case .displayCountChanged:
        if state.baseline == nil, let displayCount, displayCount > 0 {
          state.baseline = displayCount
        }
      default: break
      }
      active[rule.id] = state
    }
    states = active
  }

  mutating func invalidate(_ id: UUID) {
    states[id] = nil
  }

  mutating func suspend() {
    // 时间规则保留原到期点，恢复时只补判一次。其他条件不能跨越不可观测时段。
    states = states.filter {
      if case .dailyTime = $0.value.condition { return true }
      return false
    }
  }

  mutating func resetDisplays(to count: Int) {
    for id in states.keys where states[id]?.condition == .displayCountChanged {
      states[id] = State(
        condition: .displayCountChanged, lastFiredAt: states[id]?.lastFiredAt,
        baseline: count > 0 ? count : nil)
    }
  }

  mutating func evaluate(_ event: Event, rules: [AutomationRule], now: Date) -> [AutomationRule] {
    var fired: [AutomationRule] = []
    for rule in rules where rule.isEnabled {
      guard var state = states[rule.id], state.condition == rule.condition else { continue }
      let ready: Bool
      let debounce = TimeInterval(rule.debounceSeconds)
      let cooldownEnd = (state.lastFiredAt ?? .distantPast)
        .addingTimeInterval(TimeInterval(rule.minimumIntervalSeconds))
      switch (rule.condition, event) {
      case (.dailyTime, .clock):
        guard let due = state.deadline, due <= now else { continue }
        state.deadline = nextTime(rule, after: now)
        ready = now >= cooldownEnd
      case (.displayCountChanged, .displays(let count)):
        guard count > 0 else { continue }
        if state.baseline == nil { state.baseline = count }
        if count == state.baseline {
          state.candidate = nil
          state.deadline = nil
        } else if state.candidate != count {
          state.candidate = count
          state.deadline = max(now.addingTimeInterval(debounce), cooldownEnd)
        }
        ready = false
      case (.displayCountChanged, .clock):
        guard let due = state.deadline, due <= now, let count = state.candidate else { continue }
        state.baseline = count
        state.candidate = nil
        state.deadline = nil
        ready = true
      default:
        guard let matched = Self.matches(rule.condition, event) else { continue }
        if !matched {
          state.since = nil
          state.fired = false
        } else if state.since == nil || (state.since ?? now) > now {
          state.since = now
        }
        ready =
          matched && !state.fired && now >= cooldownEnd
          && now.timeIntervalSince(state.since ?? now) >= debounce
        if ready { state.fired = true }
      }
      if ready {
        state.lastFiredAt = now
        fired.append(rule)
      }
      states[rule.id] = state
    }
    return fired
  }

  private static func matches(_ condition: AutomationRule.Condition, _ event: Event) -> Bool? {
    switch (condition, event) {
    case (.cpuThreshold(let comparison, let percent), .cpu(let value)):
      guard let value else { return false }
      return comparison == .above ? value > Double(percent) : value < Double(percent)
    case (.powerPlugged(let plugged), .power(let value)):
      return value == plugged
    case (.wifiSSID(let target), .wifi(let value)):
      guard let value else { return false }
      return normalize(value) == normalize(target)
    default: return nil
    }
  }

  private static func normalize(_ ssid: String) -> String {
    ssid.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
  }

  private func nextTime(_ rule: AutomationRule, after now: Date) -> Date? {
    guard case .dailyTime(let hour, let minute, let weekday) = rule.condition else { return nil }
    let components = DateComponents(hour: hour, minute: minute, second: 0, weekday: weekday)
    // 每次按当地日历重新定位，避免固定 24 小时间隔在夏令时切换后漂移。
    return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)?
      .addingTimeInterval(TimeInterval(rule.debounceSeconds))
  }
}
