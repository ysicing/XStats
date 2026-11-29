// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import UserNotifications

/// 真实提醒共用一个呈现批次，系统通知和屏边面板都只接受该批次的操作。
@MainActor final class WellnessNotifications: NSObject {
  private enum Destination {
    case system
    case edge(displayID: UInt32, autoStarts: Bool)
  }

  private struct Reminder {
    let id = UUID().uuidString
    let kinds: Set<HealthReminderKind>
    let destination: Destination
  }

  private static let requestID = "XStats.wellness"
  private let wellness: WellnessController
  private let windows: RestWindowController
  private let context: RestReminderContext
  private let open: () -> Void
  private let center = UNUserNotificationCenter.current()
  private var panel: RestReminderPanel?
  private var reminder: Reminder?
  private var isPreviewing = false
  private var categoryTask: Task<Void, Never>?
  private var deliveryTask: Task<Void, Never>?
  private var categoryLanguage: AppLanguage?

  init(
    wellness: WellnessController, windows: RestWindowController, context: RestReminderContext,
    open: @escaping () -> Void
  ) {
    self.wellness = wellness
    self.windows = windows
    self.context = context
    self.open = open
    super.init()
    removeSystemNotification()
    wellness.onReminder = { [weak self] kinds in self?.post(kinds) }
    wellness.onDismissReminder = { [weak self] in self?.dismissReminder() }
    let notifications = NotificationCenter.default
    notifications.addObserver(
      self, selector: #selector(previewRequested(_:)), name: .restReminderPreview, object: nil)
    notifications.addObserver(
      self, selector: #selector(screenParametersChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }

  private var canPresent: Bool {
    !wellness.remindersPaused && !windows.hasActiveRest
  }

  private var usesSystemNotifications: Bool {
    let preferences = wellness.settings.wellnessPreferences
    return wellness.settings.restEnabled && !preferences.edgeEnabled
      && HealthReminderKind.allCases.contains { preferences.isEnabled($0) }
  }

  func sync() {
    reconcile()
    guard usesSystemNotifications else {
      categoryTask?.cancel()
      categoryTask = nil
      categoryLanguage = nil
      return
    }
    let language = wellness.settings.language
    guard categoryLanguage != language else { return }
    let shouldRequestPermission = categoryLanguage == nil
    categoryLanguage = language
    categoryTask?.cancel()
    categoryTask = Task { [weak self] in
      guard let self else { return }
      let categories = await self.center.notificationCategories()
      guard !Task.isCancelled, self.usesSystemNotifications else { return }
      let later = UNNotificationAction(identifier: "later", title: tr("稍后 10 分钟"))
      var wellnessCategories = [
        ("rest", tr("开始护眼休息")),
        ("break", tr("开始休息")),
        ("pelvic", tr("开始跟练")),
      ].map { category, title in
        UNNotificationCategory(
          identifier: "XStats.wellness.\(category)",
          actions: [
            UNNotificationAction(identifier: "rest", title: title, options: [.foreground]), later,
          ], intentIdentifiers: [])
      }
      wellnessCategories.append(
        UNNotificationCategory(
          identifier: "XStats.wellness.water",
          actions: [UNNotificationAction(identifier: "water", title: tr("喝过了"))],
          intentIdentifiers: []))
      self.center.setNotificationCategories(
        Set(categories.filter { !$0.identifier.hasPrefix("XStats.wellness.") })
          .union(wellnessCategories))
      guard shouldRequestPermission else { return }
      let settings = await self.center.notificationSettings()
      guard !Task.isCancelled, self.usesSystemNotifications,
        settings.authorizationStatus == .notDetermined
      else { return }
      _ = try? await self.center.requestAuthorization(options: [.alert, .sound])
    }
  }

  func reconcile() {
    guard canPresent else {
      dismissReminder()
      if wellness.isSystemPaused || windows.hasActiveRest { dismissPreview() }
      return
    }
    if let reminder, !isCurrent(reminder) { expire(reminder) }
  }

  func handle(action: String, nonce: String) {
    guard let reminder, reminder.id == nonce, case .system = reminder.destination,
      isCurrent(reminder)
    else { return }
    switch action {
    case "rest": start(reminder)
    case "later": postpone(reminder)
    case "water" where reminder.kinds == [.water]:
      confirmWater(reminder)
    case UNNotificationDefaultActionIdentifier:
      if reminder.kinds == [.water] || reminder.kinds == [.blink] {
        expire(reminder)
      } else {
        dismissReminder()
        open()
      }
    default: break
    }
  }

  func preview(kind: HealthReminderKind) {
    guard !wellness.isSystemPaused, !windows.hasActiveRest else { return }
    if case .edge? = reminder?.destination { return }
    let pointer = NSEvent.mouseLocation
    guard let screen = NSScreen.restTriggerScreen(at: pointer) else { return }
    let content = RestReminderContent(
      kind: kind, combinesBreaks: false,
      showsCompanion: wellness.settings.wellnessPreferences.companionEnabled,
      autoStarts: false, language: wellness.settings.language,
      start: { [weak self] in self?.dismissPreview() },
      postpone: { [weak self] in self?.dismissPreview() })
    isPreviewing = reminderPanel().present(content, on: screen, pointer: pointer) { [weak self] in
      self?.dismissPreview()
    }
  }

  func dismiss() {
    dismissReminder()
    dismissPreview()
  }

  @objc private func previewRequested(_ notification: Notification) {
    guard let kind = notification.object as? HealthReminderKind else { return }
    preview(kind: kind)
  }

  @objc private func screenParametersChanged() {
    if let reminder, case .edge = reminder.destination { expire(reminder) }
    dismissPreview()
  }

  private func post(_ kinds: Set<HealthReminderKind>) {
    context.sync()
    guard canPresent, wellness.settings.restEnabled,
      kinds == wellness.pending,
      let kind = HealthReminderKind.allCases.first(where: kinds.contains)
    else { return }
    let preferences = wellness.settings.wellnessPreferences
    guard kinds.allSatisfy({ preferences.isEnabled($0) }) else { return }
    dismissReminder()
    guard preferences.edgeEnabled else {
      let reminder = Reminder(kinds: kinds, destination: .system)
      self.reminder = reminder
      postSystem(reminder, primary: kind)
      return
    }
    dismissPreview()
    let pointer = NSEvent.mouseLocation
    guard let screen = NSScreen.restTriggerScreen(at: pointer), let displayID = screen.restDisplayID
    else {
      wellness.expireReminder(kinds)
      return
    }
    let autoStarts = preferences.autoStartBreak && kinds.allSatisfy(\.isScreenBreak)
    let reminder = Reminder(
      kinds: kinds, destination: .edge(displayID: displayID, autoStarts: autoStarts))
    self.reminder = reminder
    let combinesBreaks = kinds.contains(.rest) && kinds.contains(.stand)
    let content = RestReminderContent(
      kind: combinesBreaks ? .stand : kind, combinesBreaks: combinesBreaks,
      showsCompanion: preferences.companionEnabled, autoStarts: autoStarts,
      language: wellness.settings.language,
      start: { [weak self] in
        if kind == .water {
          self?.confirmWater(reminder)
        } else {
          self?.start(reminder)
        }
      },
      postpone: { [weak self] in self?.postpone(reminder) })
    if !reminderPanel().present(
      content, on: screen, pointer: pointer,
      onExpire: { [weak self] in
        guard let self, self.reminder?.id == reminder.id else { return }
        if autoStarts { self.context.sync() }
        if autoStarts && self.isCurrent(reminder) {
          self.start(reminder)
        } else {
          self.expire(reminder)
        }
      })
    {
      expire(reminder)
    }
  }

  private func postSystem(_ reminder: Reminder, primary: HealthReminderKind) {
    let content = UNMutableNotificationContent()
    if reminder.kinds == [.rest] {
      content.title = tr("计时")
      content.body = tr("看看远处，活动一下肩颈。")
      content.categoryIdentifier = "XStats.wellness.rest"
    } else {
      content.title = primary.title
      if primary.isScreenBreak {
        if reminder.kinds.contains(.rest) { content.body = tr("站起来，看看远处") }
        content.categoryIdentifier = "XStats.wellness.break"
      } else if primary == .pelvic {
        content.categoryIdentifier = "XStats.wellness.pelvic"
      } else if primary == .water {
        content.categoryIdentifier = "XStats.wellness.water"
      }
    }
    content.userInfo = [
      "wellness_id": reminder.id
    ]
    // 同一通知 ID 串行提交，避免旧请求清理时误删新请求。
    let previous = deliveryTask
    let categories = categoryTask
    deliveryTask = Task { [weak self] in
      await previous?.value
      await categories?.value
      guard let self, self.isCurrent(reminder) else { return }
      let settings = await self.center.notificationSettings()
      guard self.isCurrent(reminder) else { return }
      guard
        settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
      else {
        self.expire(reminder)
        return
      }
      do {
        try await self.center.add(
          UNNotificationRequest(identifier: Self.requestID, content: content, trigger: nil))
      } catch {
        self.expire(reminder)
        return
      }
      if !self.isCurrent(reminder) { self.removeSystemNotification() }
    }
  }

  private func isCurrent(_ reminder: Reminder) -> Bool {
    let preferences = wellness.settings.wellnessPreferences
    guard self.reminder?.id == reminder.id, canPresent, wellness.settings.restEnabled,
      reminder.kinds.isSubset(of: wellness.pending),
      reminder.kinds.allSatisfy({ preferences.isEnabled($0) })
    else { return false }
    switch reminder.destination {
    case .system:
      return !preferences.edgeEnabled
    case .edge(let displayID, let autoStarts):
      return preferences.edgeEnabled
        && autoStarts == (preferences.autoStartBreak && reminder.kinds.allSatisfy(\.isScreenBreak))
        && NSScreen.screens.contains { $0.restDisplayID == displayID }
    }
  }

  private func start(_ reminder: Reminder) {
    guard isCurrent(reminder) else { return }
    dismissReminder()
    switch reminder.destination {
    case .system:
      wellness.acceptReminder(reminder.kinds)
    case .edge(let displayID, _):
      windows.startReminder(on: displayID) { wellness.acceptReminder(reminder.kinds) }
    }
  }

  private func postpone(_ reminder: Reminder) {
    guard isCurrent(reminder),
      let kind = HealthReminderKind.allCases.first(where: reminder.kinds.contains)
    else { return }
    dismissReminder()
    wellness.postpone(kind)
  }

  private func confirmWater(_ reminder: Reminder) {
    guard isCurrent(reminder) else { return }
    dismissReminder()
    wellness.acceptReminder([.water])
  }

  private func expire(_ reminder: Reminder) {
    guard self.reminder?.id == reminder.id else { return }
    dismissReminder()
    wellness.expireReminder(reminder.kinds)
  }

  private func reminderPanel() -> RestReminderPanel {
    if let panel { return panel }
    let panel = RestReminderPanel()
    self.panel = panel
    return panel
  }

  private func dismissReminder() {
    guard let reminder else { return }
    self.reminder = nil
    switch reminder.destination {
    case .system: removeSystemNotification()
    case .edge: panel?.dismiss()
    }
  }

  private func dismissPreview() {
    guard isPreviewing else { return }
    isPreviewing = false
    panel?.dismiss()
  }

  private func removeSystemNotification() {
    center.removePendingNotificationRequests(withIdentifiers: [Self.requestID])
    center.removeDeliveredNotifications(withIdentifiers: [Self.requestID])
  }
}
