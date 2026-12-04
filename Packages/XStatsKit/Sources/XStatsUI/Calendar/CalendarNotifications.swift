// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CryptoKit
import EventKit
import Localization
import Observation
import OSLog
import UserNotifications

enum CalendarNotificationLeadTime: Int, CaseIterable {
  case atStart = 0
  case fiveMinutes = 5
  case tenMinutes = 10
  case fifteenMinutes = 15
  case thirtyMinutes = 30

  var title: String {
    if self == .atStart { return tr("开始时") }
    return tr("提前 \(rawValue.formatted(.number.locale(L10n.locale))) 分钟")
  }
}

enum CalendarNotificationPlan {
  static let prefix = "xstats.calendar."
  static let maximumRequests = 48
  static let lookAhead: TimeInterval = 7 * 24 * 60 * 60
  static let historyWindow: TimeInterval =
    Double(CalendarNotificationLeadTime.thirtyMinutes.rawValue) * 60

  static func requests(
    for items: [CalendarAgendaItem], now: Date, leadTime: CalendarNotificationLeadTime,
    alreadyScheduled: [String: Double], pending: [UNNotificationRequest] = []
  ) -> [UNNotificationRequest] {
    let lead = Double(leadTime.rawValue) * 60
    let end = now.addingTimeInterval(lookAhead)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    var requests: [UNNotificationRequest] = []
    var seen: Set<String> = []
    let pendingByID = Dictionary(uniqueKeysWithValues: pending.map { ($0.identifier, $0) })
    // 同一提前量下，按开始时间排序即为通知顺序，优先保留最近发生的日程。
    for item in items.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
      guard !item.isAllDay, !item.isReminder, !item.hasAlarms, item.start > now, item.start < end
      else { continue }
      let fire = item.start.addingTimeInterval(-lead)
      let digest = SHA256.hash(data: Data(item.id.utf8))
      let id = prefix + Data(digest).base64EncodedString()
      if let previous = alreadyScheduled[id], previous <= now.timeIntervalSince1970 { continue }
      if fire <= now {
        // 提前量调大后可能已错过新的时刻，沿用仍待发的原请求。
        if let request = pendingByID[id], let previous = fireDate(request), previous > now,
          seen.insert(id).inserted
        {
          requests.append(request)
          if requests.count == maximumRequests { break }
        }
        continue
      }
      guard seen.insert(id).inserted else { continue }
      let content = UNMutableNotificationContent()
      content.title = item.title.isEmpty ? tr("无标题") : String(item.title.prefix(256))
      content.body = item.start.formatted(
        .dateTime.month().day().hour().minute().locale(L10n.locale))
      content.sound = .default

      // 使用绝对时刻排程，切换时区或夏令时回拨不改变实际触发时刻。
      var components = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second], from: fire)
      components.calendar = calendar
      components.timeZone = calendar.timeZone
      requests.append(
        UNNotificationRequest(
          identifier: id, content: content,
          trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false)))
      if requests.count == maximumRequests { break }
    }
    return requests
  }

  static func fireDate(_ request: UNNotificationRequest) -> Date? {
    (request.trigger as? UNCalendarNotificationTrigger)?.dateComponents.date
  }

  static func changes(
    pending: [UNNotificationRequest], desired: [UNNotificationRequest]
  ) -> (remove: [String], add: [UNNotificationRequest]) {
    let desiredByID = Dictionary(uniqueKeysWithValues: desired.map { ($0.identifier, $0) })
    var kept: Set<String> = []
    let remove = pending.compactMap { request -> String? in
      guard request.identifier.hasPrefix(prefix) else { return nil }
      guard let planned = desiredByID[request.identifier] else { return request.identifier }
      if fireDate(request) == fireDate(planned),
        request.content.title == planned.content.title, request.content.body == planned.content.body
      {
        kept.insert(request.identifier)
      }
      // 通知中心可用同一标识直接替换。先异步撤销可能误删紧接着提交的新请求。
      return nil
    }
    return (remove, desired.filter { !kept.contains($0.identifier) })
  }
}

@MainActor
protocol CalendarNotificationCenter {
  func pendingNotificationRequests() async -> [UNNotificationRequest]
  func allowsCalendarNotifications() async -> Bool
  func add(_ request: UNNotificationRequest) async throws
  func removePendingNotificationRequests(withIdentifiers identifiers: [String])
}

extension UNUserNotificationCenter: CalendarNotificationCenter {
  func allowsCalendarNotifications() async -> Bool {
    let status = await notificationSettings().authorizationStatus
    return status == .authorized || status == .provisional
  }
}

@MainActor
final class CalendarNotificationController {
  private struct Configuration: Equatable {
    let leadTime: CalendarNotificationLeadTime
    let sourceIDs: Set<String>?
    let language: AppLanguage
  }

  private let settings: AppSettings
  private let center: () -> (any CalendarNotificationCenter)?
  private let readEvents: (Date, Date, Set<String>?) async -> [CalendarAgendaItem]
  private var running = false
  private var configuration: Configuration?
  private var revision = 0
  private var refreshTask: Task<Void, Never>?
  private var observers: [(NotificationCenter, NSObjectProtocol)] = []

  init(
    settings: AppSettings, center: @escaping () -> (any CalendarNotificationCenter)?,
    readEvents: @escaping (Date, Date, Set<String>?) async -> [CalendarAgendaItem]
  ) {
    self.settings = settings
    self.center = center
    self.readEvents = readEvents
  }

  func start() {
    guard !running else { return }
    running = true
    observeSettings(initial: true)
  }

  func stop() {
    running = false
    refreshTask?.cancel()
    stopObservingCalendar()
    configuration = nil
  }

  func refresh() {
    guard running else { return }
    revision &+= 1
    guard refreshTask == nil else { return }
    refreshTask = Task { [weak self] in
      // iCloud 一次同步可能接连发出多次变更。合并后串行对账，避免旧请求在关闭开关后写回。
      try? await Task.sleep(for: .milliseconds(250))
      guard let self else { return }
      defer { refreshTask = nil }
      while running && !Task.isCancelled {
        let current = revision
        await reconcile(revision: current)
        if current == revision { break }
      }
    }
  }

  private func observeSettings(initial: Bool = false) {
    guard running else { return }
    let next = withObservationTracking {
      currentConfiguration
    } onChange: { [weak self] in
      Task { @MainActor [weak self] in self?.observeSettings() }
    }
    guard initial || next != configuration else { return }
    if configuration == nil, next != nil {
      observeCalendar()
    } else if configuration != nil, next == nil {
      stopObservingCalendar()
    }
    configuration = next
    refresh()
  }

  private var currentConfiguration: Configuration? {
    guard settings.calendarEnabled, settings.calendarNotificationsEnabled else { return nil }
    return Configuration(
      leadTime: settings.calendarNotificationLeadTime, sourceIDs: settings.calendarEventSourceIDs,
      language: settings.language)
  }

  private func observeCalendar() {
    let center = NotificationCenter.default
    let workspace = NSWorkspace.shared.notificationCenter
    for (source, name) in [
      (center, .EKEventStoreChanged), (center, .NSCalendarDayChanged),
      (center, .NSSystemTimeZoneDidChange), (center, NSApplication.didBecomeActiveNotification),
      (workspace, NSWorkspace.didWakeNotification),
    ] {
      let registration = source.addObserver(forName: name, object: nil, queue: .main) {
        [weak self] _ in
        MainActor.assumeIsolated { self?.refresh() }
      }
      observers.append((source, registration))
    }
  }

  private func stopObservingCalendar() {
    for (center, registration) in observers { center.removeObserver(registration) }
    observers.removeAll()
  }

  private func reconcile(revision expected: Int) async {
    guard let center = center() else { return }
    let active = configuration
    let pending = await center.pendingNotificationRequests()
    guard isCurrent(expected) else { return }
    var items: [CalendarAgendaItem] = []
    if let active {
      let allowed = await center.allowsCalendarNotifications()
      guard isCurrent(expected) else { return }
      if allowed {
        let start = Date()
        items = await readEvents(
          start, start.addingTimeInterval(CalendarNotificationPlan.lookAhead), active.sourceIDs)
      }
    }
    guard isCurrent(expected) else { return }
    let now = Date()
    let cutoff = now.timeIntervalSince1970 - CalendarNotificationPlan.historyWindow
    let original = settings.calendarNotificationSchedule
    let calendarPending = pending.filter {
      $0.identifier.hasPrefix(CalendarNotificationPlan.prefix)
    }
    let pendingIDs = Set(calendarPending.map(\.identifier))
    var schedule = original.filter {
      pendingIDs.contains($0.key) || ($0.value >= cutoff && $0.value <= now.timeIntervalSince1970)
    }
    var failedCount = 0
    // 只记录不含个人文本的标识和触发时间，即使用户已清除横幅，修改提前量也不会重复提醒。
    defer {
      if schedule != original { settings.calendarNotificationSchedule = schedule }
      if failedCount > 0 {
        Log.app.error("无法排程日程通知，失败数 \(failedCount, privacy: .public)")
      }
    }
    for request in calendarPending {
      if let fire = CalendarNotificationPlan.fireDate(request) {
        schedule[request.identifier] = fire.timeIntervalSince1970
      }
    }
    let desired =
      active.map {
        CalendarNotificationPlan.requests(
          for: items, now: now, leadTime: $0.leadTime, alreadyScheduled: schedule,
          pending: calendarPending)
      } ?? []
    let changes = CalendarNotificationPlan.changes(pending: calendarPending, desired: desired)
    if !changes.remove.isEmpty {
      center.removePendingNotificationRequests(withIdentifiers: changes.remove)
      for id in changes.remove where (schedule[id] ?? .infinity) > now.timeIntervalSince1970 {
        schedule.removeValue(forKey: id)
      }
    }
    for request in changes.add {
      guard isCurrent(expected) else { return }
      guard let fire = CalendarNotificationPlan.fireDate(request), fire > Date() else { continue }
      do {
        try await center.add(request)
        schedule[request.identifier] = fire.timeIntervalSince1970
      } catch {
        failedCount += 1
      }
    }
  }

  private func isCurrent(_ expected: Int) -> Bool {
    running && !Task.isCancelled && expected == revision && configuration == currentConfiguration
  }
}
