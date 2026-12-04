// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
import UserNotifications
@testable import XStatsUI

@MainActor
struct CalendarNotificationTests {
  let now = Date(timeIntervalSince1970: 1_795_000_000)

  @Test func schedulesOnlyUpcomingTimedEventsWithoutExistingAlarms() {
    let events = [
      item("already started", offset: -1),
      item("too late for advance alert", offset: 9 * 60),
      item("starts on time", offset: 30 * 60),
      item("all day", offset: 30 * 60, allDay: true),
      item("already covered", offset: 30 * 60, hasAlarms: true),
      item("reminder", offset: 30 * 60, reminder: true),
      item("later today", offset: 3600),
    ]
    let requests = CalendarNotificationPlan.requests(
      for: events, now: now, leadTime: .tenMinutes, alreadyScheduled: [:])
    #expect(requests.map(\.content.title) == ["starts on time", "later today"])
    #expect(
      requests.compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.dateComponents.date }
        == [now.addingTimeInterval(20 * 60), now.addingTimeInterval(50 * 60)])
  }

  @Test func reconcilesPendingNotificationsOnEditCancelAndDisable() {
    let first = item("first", offset: 30 * 60)
    let second = item("second", offset: 60 * 60)
    let before = CalendarNotificationPlan.requests(
      for: [first, second], now: now, leadTime: .tenMinutes, alreadyScheduled: [:])
    let unrelated = UNNotificationRequest(
      identifier: "XStats.countdown", content: UNMutableNotificationContent(), trigger: nil)
    let unchanged = CalendarNotificationPlan.changes(pending: before, desired: before)
    #expect(unchanged.remove.isEmpty && unchanged.add.isEmpty)

    let after = CalendarNotificationPlan.requests(
      for: [first], now: now, leadTime: .fiveMinutes, alreadyScheduled: [:])
    let edited = CalendarNotificationPlan.changes(pending: before + [unrelated], desired: after)
    #expect(
      Set(edited.remove) == Set(before.map(\.identifier)).subtracting(after.map(\.identifier)))
    #expect(edited.add.map(\.identifier) == after.map(\.identifier))

    let disabled = CalendarNotificationPlan.changes(pending: before + [unrelated], desired: [])
    #expect(Set(disabled.remove) == Set(before.map(\.identifier)))
    #expect(disabled.add.isEmpty)
  }

  @Test func increasingLeadTimeKeepsAnExistingFutureAlert() throws {
    let event = item("same occurrence", offset: 10 * 60)
    let pending = CalendarNotificationPlan.requests(
      for: [event], now: now, leadTime: .fiveMinutes, alreadyScheduled: [:])
    let original = try #require(pending.first)
    let fire = try #require(CalendarNotificationPlan.fireDate(original))
    let schedule = [original.identifier: fire.timeIntervalSince1970]
    let desired = CalendarNotificationPlan.requests(
      for: [event], now: now, leadTime: .thirtyMinutes, alreadyScheduled: schedule, pending: pending
    )
    #expect(desired.first === original)
    let changes = CalendarNotificationPlan.changes(pending: pending, desired: desired)
    #expect(changes.remove.isEmpty && changes.add.isEmpty)
    let missing = CalendarNotificationPlan.requests(
      for: [event], now: now, leadTime: .thirtyMinutes, alreadyScheduled: schedule)
    #expect(missing.isEmpty)
  }

  @Test func changingLeadTimeDoesNotRepeatAnAlertThatHasAlreadyFired() throws {
    let event = item("same occurrence", offset: 35 * 60)
    let original = try #require(
      CalendarNotificationPlan.requests(
        for: [event], now: now, leadTime: .thirtyMinutes, alreadyScheduled: [:]
      ).first)
    let fire = try #require(
      (original.trigger as? UNCalendarNotificationTrigger)?.dateComponents.date)
    let refreshed = CalendarNotificationPlan.requests(
      for: [event], now: fire.addingTimeInterval(1), leadTime: .fiveMinutes,
      alreadyScheduled: [original.identifier: fire.timeIntervalSince1970])
    #expect(refreshed.isEmpty)
  }

  @Test func optInIsLocalAndDefaultsToTenMinutes() throws {
    let name = "CalendarNotificationTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    #expect(!settings.calendarNotificationsEnabled)
    #expect(settings.calendarNotificationLeadTime == .tenMinutes)
    settings.calendarNotificationsEnabled = true
    settings.calendarNotificationLeadTime = .fifteenMinutes
    let restored = AppSettings(defaults: defaults)
    #expect(restored.calendarNotificationsEnabled)
    #expect(restored.calendarNotificationLeadTime == .fifteenMinutes)
    let data = try JSONEncoder().encode(settings.exportDocument())
    #expect(!String(decoding: data, as: UTF8.self).contains("calendarNotification"))
  }

  @Test func disablingDuringSubmissionRetractsItWithoutReadingAgain() async throws {
    let name = "CalendarNotificationTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    settings.calendarEnabled = true
    settings.calendarNotificationsEnabled = true
    settings.calendarEventSourceIDs = ["selected"]
    let center = StubCalendarNotificationCenter()
    var readCount = 0
    let controller = CalendarNotificationController(settings: settings, center: { center }) {
      start, _, ids in
      readCount += 1
      #expect(ids == ["selected"])
      return [30, 60].map { offset in
        let date = start.addingTimeInterval(Double(offset) * 60)
        return .init(
          id: String(offset), title: "", source: "", start: date, end: date, isAllDay: false,
          isReminder: false)
      }
    }
    center.onSubmit = {
      settings.calendarNotificationsEnabled = false
      await Task.yield()
    }
    controller.start()
    defer { controller.stop() }
    for _ in 0..<150 {
      if center.removed { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(center.submissions == 1)
    #expect(center.removed && center.requests.isEmpty)
    #expect(readCount == 1)
  }

  private func item(
    _ title: String, offset: TimeInterval, allDay: Bool = false, hasAlarms: Bool = false,
    reminder: Bool = false
  ) -> CalendarAgendaItem {
    let start = now.addingTimeInterval(offset)
    return CalendarAgendaItem(
      id: title, title: title, source: "Calendar", start: start,
      end: start.addingTimeInterval(45 * 60), isAllDay: allDay, isReminder: reminder,
      hasAlarms: hasAlarms)
  }
}

@MainActor
private final class StubCalendarNotificationCenter: CalendarNotificationCenter {
  var requests: [UNNotificationRequest] = []
  var submissions = 0
  var removed = false
  var onSubmit: (() async -> Void)?

  func pendingNotificationRequests() async -> [UNNotificationRequest] { requests }
  func allowsCalendarNotifications() async -> Bool { true }

  func add(_ request: UNNotificationRequest) async throws {
    submissions += 1
    await onSubmit?()
    requests.append(request)
  }

  func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
    removed = true
    requests.removeAll { identifiers.contains($0.identifier) }
  }
}
