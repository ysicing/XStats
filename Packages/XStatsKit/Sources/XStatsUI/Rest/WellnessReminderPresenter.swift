// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit

/// 面板只接受当前批次的操作，预览中的跟练走手动开始流程。
@MainActor final class WellnessReminderPresenter: NSObject {
  private struct Reminder {
    let id = UUID()
    let kinds: Set<HealthReminderKind>
    let placement: WellnessReminderDisplay
    let displayID: UInt32
    let autoStarts: Bool
  }

  private let wellness: WellnessController
  private let windows: RestWindowController
  private let refreshContext: () -> Void
  private lazy var panel = RestReminderPanel()
  private var reminder: Reminder?
  private var previewAppearance:
    (id: UUID, placement: WellnessReminderDisplay, companion: WellnessReminderCompanion)?
  private var nextEntrance: WellnessEntranceMotion = .dash
  private var nextBlink: WellnessBlinkMotion = .pop

  init(
    wellness: WellnessController, windows: RestWindowController,
    refreshContext: @escaping () -> Void
  ) {
    self.wellness = wellness
    self.windows = windows
    self.refreshContext = refreshContext
    super.init()
    wellness.onReminder = { [weak self] kinds in self?.present(kinds) }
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

  func reconcile() {
    let preferences = wellness.settings.wellnessPreferences
    if let previewAppearance,
      !wellness.settings.wellnessEnabled
        || previewAppearance.placement != preferences.reminderDisplay
        || previewAppearance.companion != preferences.reminderCompanion
    {
      dismissPreview()
    }
    guard canPresent else {
      dismissReminder()
      if wellness.isSystemPaused || windows.hasActiveRest { dismissPreview() }
      return
    }
    if let reminder, !isCurrent(reminder) { expire(reminder) }
  }

  func preview(kind: HealthReminderKind) {
    guard wellness.settings.wellnessEnabled, !wellness.isSystemPaused, !windows.hasActiveRest,
      reminder == nil
    else { return }
    dismissPreview()
    let preferences = wellness.settings.wellnessPreferences
    let pointer = NSEvent.mouseLocation
    guard let screen = NSScreen.restTriggerScreen(at: pointer), let displayID = screen.restDisplayID
    else { return }
    let previewID = UUID()
    let content = RestReminderContent(
      kind: kind, combinesBreaks: false,
      autoStarts: false, language: wellness.settings.language,
      start: { [weak self] in
        guard let self, self.previewAppearance?.id == previewID else { return }
        self.dismissPreview()
        if kind == .pelvic, !self.windows.hasActiveRest {
          self.windows.startReminder(on: displayID) { self.wellness.startBreak(.pelvic) }
        }
      },
      postpone: { [weak self] in self?.dismissPreview() },
      motion: companionMotion(for: kind, preferences: preferences),
      companion: preferences.reminderCompanion,
      placement: preferences.reminderDisplay)
    if panel.present(
      content, on: screen, pointer: pointer,
      onExpire: { [weak self] in self?.dismissPreview() })
    {
      previewAppearance = (previewID, preferences.reminderDisplay, preferences.reminderCompanion)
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
    if let reminder { expire(reminder) }
    dismissPreview()
  }

  private func present(_ kinds: Set<HealthReminderKind>) {
    refreshContext()
    guard canPresent, wellness.settings.wellnessEnabled,
      kinds == wellness.pending,
      let kind = HealthReminderKind.allCases.first(where: kinds.contains)
    else { return }
    let preferences = wellness.settings.wellnessPreferences
    guard kinds.allSatisfy({ preferences.isEnabled($0) }) else { return }
    dismissReminder()
    dismissPreview()
    let pointer = NSEvent.mouseLocation
    guard let screen = NSScreen.restTriggerScreen(at: pointer), let displayID = screen.restDisplayID
    else {
      wellness.expireReminder(kinds)
      return
    }
    let autoStarts = preferences.autoStartBreak && kinds.allSatisfy(\.isScreenBreak)
    let reminder = Reminder(
      kinds: kinds, placement: preferences.reminderDisplay, displayID: displayID,
      autoStarts: autoStarts)
    self.reminder = reminder
    let combinesBreaks = kinds.contains(.rest) && kinds.contains(.stand)
    let presentedKind = combinesBreaks ? .stand : kind
    let content = RestReminderContent(
      kind: presentedKind, combinesBreaks: combinesBreaks, autoStarts: autoStarts,
      language: wellness.settings.language,
      start: { [weak self] in self?.accept(reminder) },
      postpone: { [weak self] in self?.postpone(reminder) },
      motion: companionMotion(for: presentedKind, preferences: preferences),
      companion: preferences.reminderCompanion,
      placement: reminder.placement)
    if !panel.present(
      content, on: screen, pointer: pointer,
      onExpire: { [weak self] in
        guard let self, self.reminder?.id == reminder.id else { return }
        if autoStarts { self.refreshContext() }
        if autoStarts && self.isCurrent(reminder) {
          self.accept(reminder)
        } else {
          self.expire(reminder)
        }
      })
    {
      expire(reminder)
    }
  }

  private func companionMotion(
    for kind: HealthReminderKind, preferences: WellnessPreferences
  ) -> RestReminderContent.Motion {
    if kind == .blink {
      guard preferences.blinkMotion == .rotation else { return .blink(preferences.blinkMotion) }
      let motion = nextBlink
      nextBlink = motion.next
      return .blink(motion)
    }
    let motion = preferences.entranceMotion == .rotation ? nextEntrance : preferences.entranceMotion
    if preferences.entranceMotion == .rotation {
      nextEntrance = motion.next
    }
    return kind == .water ? .drink(motion) : .entrance(motion)
  }

  private func isCurrent(_ reminder: Reminder) -> Bool {
    let preferences = wellness.settings.wellnessPreferences
    return self.reminder?.id == reminder.id && canPresent && wellness.settings.wellnessEnabled
      && reminder.kinds.isSubset(of: wellness.pending)
      && reminder.kinds.allSatisfy { preferences.isEnabled($0) }
      && reminder.placement == preferences.reminderDisplay
      && reminder.autoStarts
        == (preferences.autoStartBreak && reminder.kinds.allSatisfy(\.isScreenBreak))
      && NSScreen.screens.contains { $0.restDisplayID == reminder.displayID }
  }

  private func accept(_ reminder: Reminder) {
    guard isCurrent(reminder) else { return }
    dismissReminder()
    if reminder.kinds == [.water] {
      wellness.acceptReminder(reminder.kinds)
    } else {
      windows.startReminder(on: reminder.displayID) { wellness.acceptReminder(reminder.kinds) }
    }
  }

  private func postpone(_ reminder: Reminder) {
    guard isCurrent(reminder),
      let kind = HealthReminderKind.allCases.first(where: reminder.kinds.contains)
    else { return }
    dismissReminder()
    wellness.postpone(kind)
  }

  private func expire(_ reminder: Reminder) {
    guard self.reminder?.id == reminder.id else { return }
    dismissReminder()
    wellness.expireReminder(reminder.kinds)
  }

  private func dismissReminder() {
    guard reminder != nil else { return }
    reminder = nil
    panel.dismiss()
  }

  private func dismissPreview() {
    guard previewAppearance != nil else { return }
    previewAppearance = nil
    panel.dismiss()
  }
}
