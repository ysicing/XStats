// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Localization

/// 保留原护眼配置；新提醒使用独立命名空间，旧饮水键不会恢复已移除的偏好。
public struct WellnessPreferences: Codable, Equatable, Sendable {
  public var breakEnabled = false
  public var breakIntervalMinutes = 30
  public var breakSeconds = 60
  public var background: WellnessBackground = .solid
  public var reminderDisplay: WellnessReminderDisplay = .center
  public var reminderCompanion: WellnessReminderCompanion = .handDrawn
  public var entranceMotion: WellnessEntranceMotion = .rotation
  public var blinkMotion: WellnessBlinkMotion = .rotation
  public var menuProgressEnabled = false
  public var autoStartBreak = false
  public var pauseForFullScreen = true
  public var excludedBundleIDs: [String] = []

  private struct ReminderPreference: Codable, Equatable, Sendable {
    var enabled: Bool
    var intervalMinutes: Int
  }
  private var additionalReminders: [String: ReminderPreference] = [:]

  public init() {}
  static let breakIntervals = [15, 20, 30, 45, 60, 90]
  static let breakDurations = [20, 30, 60, 120, 180]

  private enum CodingKeys: String, CodingKey {
    case breakEnabled, breakIntervalMinutes, breakSeconds
    case additionalReminders, autoStartBreak, pauseForFullScreen
    case excludedBundleIDs, menuProgressEnabled, background, reminderDisplay, entranceMotion
    case blinkMotion, reminderCompanion
  }

  public init(from decoder: any Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    breakEnabled = try values.decodeIfPresent(Bool.self, forKey: .breakEnabled) ?? false
    breakIntervalMinutes = try values.decodeIfPresent(Int.self, forKey: .breakIntervalMinutes) ?? 30
    breakSeconds = try values.decodeIfPresent(Int.self, forKey: .breakSeconds) ?? 60
    additionalReminders =
      try values.decodeIfPresent([String: ReminderPreference].self, forKey: .additionalReminders)
      ?? [:]
    background =
      (try? values.decode(String.self, forKey: .background))
      .flatMap(WellnessBackground.init(rawValue:)) ?? .solid
    reminderDisplay =
      (try? values.decode(WellnessReminderDisplay.self, forKey: .reminderDisplay)) ?? .center
    reminderCompanion =
      (try? values.decode(WellnessReminderCompanion.self, forKey: .reminderCompanion)) ?? .handDrawn
    entranceMotion =
      (try? values.decode(WellnessEntranceMotion.self, forKey: .entranceMotion))
      ?? .rotation
    blinkMotion = (try? values.decode(WellnessBlinkMotion.self, forKey: .blinkMotion)) ?? .rotation
    menuProgressEnabled =
      try values.decodeIfPresent(Bool.self, forKey: .menuProgressEnabled) ?? false
    autoStartBreak = try values.decodeIfPresent(Bool.self, forKey: .autoStartBreak) ?? false
    pauseForFullScreen = try values.decodeIfPresent(Bool.self, forKey: .pauseForFullScreen) ?? true
    excludedBundleIDs = try values.decodeIfPresent([String].self, forKey: .excludedBundleIDs) ?? []
  }

  public func isEnabled(_ kind: HealthReminderKind) -> Bool {
    if kind == .rest { return breakEnabled }
    return additionalReminders[kind.rawValue]?.enabled ?? false
  }

  public mutating func setEnabled(_ enabled: Bool, for kind: HealthReminderKind) {
    if kind == .rest {
      breakEnabled = enabled
    } else {
      additionalReminders[kind.rawValue] = ReminderPreference(
        enabled: enabled, intervalMinutes: intervalMinutes(for: kind))
    }
  }

  public func intervalMinutes(for kind: HealthReminderKind) -> Int {
    if kind == .rest {
      return Self.breakIntervals.contains(breakIntervalMinutes)
        ? breakIntervalMinutes : kind.defaultIntervalMinutes
    }
    let minutes = additionalReminders[kind.rawValue]?.intervalMinutes ?? kind.defaultIntervalMinutes
    return (1...1440).contains(minutes) ? minutes : kind.defaultIntervalMinutes
  }

  public mutating func setIntervalMinutes(_ minutes: Int, for kind: HealthReminderKind) {
    if kind == .rest {
      breakIntervalMinutes =
        Self.breakIntervals.contains(minutes)
        ? minutes : kind.defaultIntervalMinutes
    } else {
      additionalReminders[kind.rawValue] = ReminderPreference(
        enabled: isEnabled(kind),
        intervalMinutes: (1...1440).contains(minutes) ? minutes : kind.defaultIntervalMinutes)
    }
  }

  var normalized: Self {
    var value = self
    value.breakIntervalMinutes = intervalMinutes(for: .rest)
    if !Self.breakDurations.contains(value.breakSeconds) { value.breakSeconds = 60 }
    for kind in HealthReminderKind.allCases where additionalReminders[kind.rawValue] != nil {
      value.setIntervalMinutes(intervalMinutes(for: kind), for: kind)
    }
    return value
  }
}

public enum WellnessReminderDisplay: String, CaseIterable, Codable, Sendable {
  case center, edge

  var title: String {
    switch self {
    case .center: tr("居中")
    case .edge: tr("屏边")
    }
  }
}

public enum WellnessReminderCompanion: String, CaseIterable, Codable, Sendable {
  case handDrawn, banjin, baliang

  var title: String {
    switch self {
    case .handDrawn: tr("手绘")
    case .banjin: tr("半斤")
    case .baliang: tr("八两")
    }
  }
}

public enum WellnessEntranceMotion: String, CaseIterable, Codable, Sendable {
  case rotation, dash, hop, peek

  var title: String {
    switch self {
    case .rotation: tr("轮换")
    case .dash: tr("小跑")
    case .hop: tr("轻跃")
    case .peek: tr("探头")
    }
  }

  var next: Self {
    switch self {
    case .rotation, .peek: .dash
    case .dash: .hop
    case .hop: .peek
    }
  }
}

public enum WellnessBlinkMotion: String, CaseIterable, Codable, Sendable {
  case rotation, pop, peek, sway

  var title: String {
    switch self {
    case .rotation: tr("轮换")
    case .pop: tr("跳一下")
    case .peek: tr("慢慢探头")
    case .sway: tr("轻轻摇头")
    }
  }

  var next: Self {
    switch self {
    case .rotation, .sway: .pop
    case .pop: .peek
    case .peek: .sway
    }
  }
}

public enum WellnessBackground: String, CaseIterable, Codable, Sendable {
  case solid, mountain, ocean, rotation

  var title: String {
    switch self {
    case .solid: tr("静色")
    case .mountain: tr("深山")
    case .ocean: tr("远海")
    case .rotation: tr("轮播")
    }
  }
}

struct WellnessScreenBreakPresentation: Equatable {
  let background: WellnessBackground
  let prompt: Prompt

  enum Prompt: Equatable {
    case lookAway, blink, relaxEyes
    case standAndLook, walk, loosenShoulders

    static let eye: [Self] = [.lookAway, .blink, .relaxEyes]
    static let stand: [Self] = [.standAndLook, .walk, .loosenShoulders]

    var title: String {
      switch self {
      case .lookAway: tr("看看远处")
      case .blink: tr("轻轻眨几下眼")
      case .relaxEyes: tr("让眼睛放松一下")
      case .standAndLook: tr("站起来，看看远处")
      case .walk: tr("起身走几步")
      case .loosenShoulders: tr("活动一下肩颈")
      }
    }

    var companionAction: HealthReminderKind {
      switch self {
      case .lookAway: .rest
      case .blink, .relaxEyes: .blink
      case .standAndLook, .walk, .loosenShoulders: .stand
      }
    }
  }
}

public enum HealthReminderKind: String, CaseIterable, Identifiable, Sendable {
  case rest, stand, water, blink, pelvic

  public var id: Self { self }

  public var title: String {
    switch self {
    case .rest: tr("护眼休息")
    case .stand: tr("站立")
    case .water: tr("喝水")
    case .blink: tr("眨眼")
    case .pelvic: tr("盆底练习")
    }
  }

  public var symbol: String {
    switch self {
    case .rest: "eye"
    case .stand: "figure.stand"
    case .water: "drop"
    case .blink: "eye.slash"
    case .pelvic: "figure.mind.and.body"
    }
  }

  fileprivate var defaultIntervalMinutes: Int {
    switch self {
    case .rest: 30
    case .stand: 60
    case .water: 40
    case .blink: 10
    case .pelvic: 120
    }
  }

  var isScreenBreak: Bool { self == .rest || self == .stand }

  var panelDuration: TimeInterval {
    switch self {
    case .blink: 3.4
    case .water: 12
    case .rest, .stand, .pelvic: 10
    }
  }
}

enum PelvicExercise {
  enum Phase: CaseIterable { case prepare, contract, relax }

  struct Step: Equatable {
    let phase: Phase
    let round: Int?
    let duration: TimeInterval
    let secondsRemaining: TimeInterval
  }

  static let rounds = 5
  private static let preparation: TimeInterval = 3
  private static let contraction: TimeInterval = 3
  private static let relaxation: TimeInterval = 6
  private static let cycle = contraction + relaxation
  static let duration = preparation + Double(rounds) * cycle

  static func step(remaining: TimeInterval) -> Step? {
    guard remaining.isFinite, remaining > 0 else { return nil }
    let elapsed = max(0, duration - remaining)
    if elapsed < preparation {
      return Step(
        phase: .prepare, round: nil, duration: preparation, secondsRemaining: preparation - elapsed)
    }
    let exerciseElapsed = elapsed - preparation
    let round = min(rounds, Int(exerciseElapsed / cycle) + 1)
    let position = exerciseElapsed - Double(round - 1) * cycle
    if position < contraction {
      return Step(
        phase: .contract, round: round, duration: contraction,
        secondsRemaining: contraction - position)
    }
    return Step(
      phase: .relax, round: round, duration: relaxation, secondsRemaining: cycle - position)
  }
}

/// 共用一个截止唤醒。已经展示的批次与等待到期的类型独立结算。
struct HealthReminderSchedule {
  static let mergeWindow: TimeInterval = 300
  private static let screenMergeWindow: TimeInterval = 30
  private static let priority: [HealthReminderKind] = [.stand, .rest, .water, .pelvic, .blink]

  private(set) var pending: Set<HealthReminderKind> = []
  private var deadlines: [HealthReminderKind: TimeInterval] = [:]
  private var suspendedRemaining: [HealthReminderKind: TimeInterval]?
  private var intervals: [HealthReminderKind: TimeInterval] = [:]
  private var nextPresentationAt: TimeInterval = 0
  private var lastScreenPresentationAt: TimeInterval?

  mutating func configure(preferences: WellnessPreferences, enabled: Bool, at now: TimeInterval) {
    let updated: [HealthReminderKind: TimeInterval] =
      enabled
      ? Dictionary(
        uniqueKeysWithValues: HealthReminderKind.allCases.filter { preferences.isEnabled($0) }.map {
          ($0, Double(preferences.intervalMinutes(for: $0)) * 60)
        }) : [:]
    for kind in HealthReminderKind.allCases where intervals[kind] != updated[kind] {
      pending.remove(kind)
      deadlines[kind] = updated[kind].map { now + $0 }
      if suspendedRemaining != nil {
        suspendedRemaining?[kind] = updated[kind]
        deadlines[kind] = nil
      }
    }
    intervals = updated
    if intervals.isEmpty {
      nextPresentationAt = 0
      lastScreenPresentationAt = nil
    }
  }

  func nextWake(focusBreakAt: TimeInterval? = nil) -> TimeInterval? {
    nextReminder(focusBreakAt: focusBreakAt)?.deadline
  }

  func nextReminder(focusBreakAt: TimeInterval? = nil)
    -> (kind: HealthReminderKind, deadline: TimeInterval)?
  {
    Self.priority.compactMap { kind in
      deadline(for: kind, focusBreakAt: focusBreakAt).map { (kind, $0) }
    }.min { $0.1 < $1.1 }
  }

  func deadline(for kind: HealthReminderKind, focusBreakAt: TimeInterval? = nil) -> TimeInterval? {
    coordinatedDeadline(for: kind, focusBreakAt: focusBreakAt).map {
      max($0, nextPresentationAt)
    }
  }

  func isDueOrPending(_ kind: HealthReminderKind, at now: TimeInterval) -> Bool {
    pending.contains(kind) || deadlines[kind].map { $0 <= now } == true
  }

  mutating func due(at now: TimeInterval, focusBreakAt: TimeInterval? = nil) -> Set<
    HealthReminderKind
  > {
    if let blink = deadlines[.blink], blink <= now {
      let followsScreenBreak =
        lastScreenPresentationAt.map { blink <= $0 + Self.screenMergeWindow } == true
      let precedesScreenBreak = [HealthReminderKind.rest, .stand].contains { kind in
        coordinatedDeadline(for: kind, focusBreakAt: focusBreakAt).map {
          $0 <= now + Self.screenMergeWindow
        } == true
      }
      if followsScreenBreak || precedesScreenBreak { skipDueBlink(at: now) }
    }
    guard
      let first = Self.priority.first(where: {
        deadline(for: $0, focusBreakAt: focusBreakAt).map { $0 <= now } == true
      })
    else { return [] }

    var batch: Set<HealthReminderKind> = [first]
    if let paired = pairedScreenBreak(for: first) { batch.insert(paired) }
    closePending(except: batch, at: now)
    pending = batch
    for kind in batch {
      // 提示可能自行收起；开始、延期或确认会重新设置下一轮截止点。
      deadlines[kind] = intervals[kind].map { now + $0 }
    }
    // 给面板超时操作留出余量，避免下一条提醒抢先替换仍可操作的提示。
    nextPresentationAt = now + max(6, first.panelDuration + 2)
    if first.isScreenBreak { lastScreenPresentationAt = now }
    return batch
  }

  mutating func mergeForBreak(at now: TimeInterval) -> Set<HealthReminderKind> {
    closePending(except: [.rest, .stand], at: now)
    let upcoming = Set(
      deadlines.compactMap { kind, deadline in
        kind.isScreenBreak && deadline <= now + Self.mergeWindow ? kind : nil
      })
    for kind in upcoming { deadlines[kind] = nil }
    pending.formUnion(upcoming)
    return pending
  }

  mutating func acknowledge(_ kind: HealthReminderKind, at now: TimeInterval) {
    pending.remove(kind)
    if suspendedRemaining != nil {
      suspendedRemaining?[kind] = intervals[kind]
    } else {
      deadlines[kind] = intervals[kind].map { now + $0 }
    }
  }

  mutating func postpone(_ kind: HealthReminderKind, at now: TimeInterval) {
    pending.remove(kind)
    guard intervals[kind] != nil else { return }
    if suspendedRemaining != nil {
      suspendedRemaining?[kind] = 600
    } else {
      deadlines[kind] = now + 600
    }
  }

  mutating func closePending(except keeping: Set<HealthReminderKind> = [], at now: TimeInterval) {
    for kind in pending.subtracting(keeping) {
      if deadlines[kind] == nil {
        acknowledge(kind, at: now)
      } else {
        pending.remove(kind)
      }
    }
  }

  mutating func requeuePending(at now: TimeInterval) {
    for kind in pending { deadlines[kind] = now }
    pending.removeAll()
  }

  mutating func skipDueBlink(at now: TimeInterval) {
    if deadlines[.blink].map({ $0 <= now }) == true {
      acknowledge(.blink, at: now)
    }
  }

  mutating func reset(at now: TimeInterval) {
    pending.removeAll()
    nextPresentationAt = 0
    lastScreenPresentationAt = nil
    if suspendedRemaining != nil {
      suspendedRemaining = intervals
    } else {
      deadlines = intervals.mapValues { now + $0 }
    }
  }

  mutating func suspend(at now: TimeInterval) {
    guard suspendedRemaining == nil else { return }
    suspendedRemaining = deadlines.mapValues { max(0, $0 - now) }
    // 未确认的旧提示不在解锁时连发，重新给予一次完整间隔。
    for kind in pending { suspendedRemaining?[kind] = intervals[kind] }
    deadlines.removeAll()
    pending.removeAll()
    nextPresentationAt = 0
    lastScreenPresentationAt = nil
  }

  mutating func resume(at now: TimeInterval) {
    guard let remaining = suspendedRemaining else { return }
    deadlines = remaining.mapValues { now + $0 }
    suspendedRemaining = nil
  }

  private func pairedScreenBreak(for kind: HealthReminderKind) -> HealthReminderKind? {
    guard kind.isScreenBreak, let deadline = deadlines[kind] else { return nil }
    let other: HealthReminderKind = kind == .rest ? .stand : .rest
    guard let otherDeadline = deadlines[other],
      abs(deadline - otherDeadline) <= Self.screenMergeWindow
    else { return nil }
    return other
  }

  private func coordinatedDeadline(for kind: HealthReminderKind, focusBreakAt: TimeInterval?)
    -> TimeInterval?
  {
    guard var due = deadlines[kind] else { return nil }
    if kind == .water {
      let upcomingBreak = [HealthReminderKind.rest, .stand].compactMap {
        coordinatedDeadline(for: $0, focusBreakAt: focusBreakAt)
      }.filter { $0 >= due && $0 - due <= Self.screenMergeWindow }.min()
      return upcomingBreak ?? due
    }
    guard kind.isScreenBreak else { return due }
    if let other = pairedScreenBreak(for: kind), let otherDeadline = deadlines[other] {
      due = min(due, otherDeadline)
    }
    if let focusBreakAt, focusBreakAt >= due, focusBreakAt - due <= Self.mergeWindow {
      return focusBreakAt
    }
    return due
  }
}

enum WellnessActivityKind: String, Codable, Sendable { case focus, rest }

struct WellnessActivity: Equatable, Sendable, Identifiable {
  var id: UUID = UUID()
  let kind: WellnessActivityKind
  let startedAt: Date
  let endedAt: Date
  var completed: Bool
  var duration: TimeInterval { max(0, endedAt.timeIntervalSince(startedAt)) }
}

struct WellnessDaySummary: Equatable, Sendable, Identifiable {
  let date: Date
  var focusSeconds: TimeInterval = 0
  var restSeconds: TimeInterval = 0
  var focusCount = 0
  var id: Date { date }
}

struct WellnessSummary: Equatable, Sendable {
  let days: [WellnessDaySummary]
  let todayActivities: [WellnessActivity]
  var today: WellnessDaySummary? { days.last }

  static func make(activities: [WellnessActivity], at now: Date, calendar: Calendar = .current)
    -> Self
  {
    let today = calendar.startOfDay(for: now)
    let dates = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - 6, to: today) }
    var days = dates.map { WellnessDaySummary(date: $0) }
    for activity in activities {
      for index in days.indices {
        guard let end = calendar.date(byAdding: .day, value: 1, to: days[index].date) else {
          continue
        }
        let seconds = max(
          0, min(activity.endedAt, end).timeIntervalSince(max(activity.startedAt, days[index].date))
        )
        switch activity.kind {
        case .focus:
          days[index].focusSeconds += seconds
          if activity.completed && activity.endedAt >= days[index].date && activity.endedAt < end {
            days[index].focusCount += 1
          }
        case .rest: days[index].restSeconds += seconds

        }
      }
    }
    return Self(
      days: days, todayActivities: activities.filter { $0.endedAt >= today && $0.startedAt <= now })
  }
}

/// 按阶段变化记一条，秒级刷新不落盘；完成截止点以旧阶段 deadline 为准。
struct RestActivityTracker {
  private struct Segment {
    let phase: RestPhase
    let started: UInt64
    let date: Date
    let deadline: UInt64
  }
  private var segment: Segment?

  mutating func update(phase: RestPhase, running: Bool, deadline: UInt64, now: UInt64, date: Date)
    -> WellnessActivity?
  {
    if let current = segment, running && current.phase == phase && current.deadline == deadline {
      return nil
    }
    let completed = finish(at: now)
    if running { segment = Segment(phase: phase, started: now, date: date, deadline: deadline) }
    return completed
  }

  mutating func finish(at now: UInt64) -> WellnessActivity? {
    guard let current = segment else { return nil }
    segment = nil
    let end = min(now, current.deadline)
    guard end > current.started else { return nil }
    let elapsed = Double(end - current.started) / 1_000_000_000
    return WellnessActivity(
      kind: current.phase == .work ? .focus : .rest,
      startedAt: current.date, endedAt: current.date.addingTimeInterval(elapsed),
      completed: now >= current.deadline)
  }
}
