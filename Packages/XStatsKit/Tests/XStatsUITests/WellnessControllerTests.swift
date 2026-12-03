// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import XStatsUI

@MainActor struct WellnessControllerTests {
  @MainActor private final class Clock { var seconds: TimeInterval = 0 }
  private func fixture(
    timers: Bool = false,
    _ body: (AppSettings, RestController, WellnessController, Clock) async throws -> Void
  ) async throws {
    let name = "WellnessControllerTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    settings.restEnabled = true
    settings.wellnessEnabled = true
    settings.wellnessPreferences.breakEnabled = true
    let clock = Clock()
    let base = Date(timeIntervalSince1970: 1_800_057_600)
    let rest = RestController(
      settings: settings, localDefaults: defaults, sharedDefaults: nil,
      clock: { UInt64(clock.seconds * 1e9) }, date: { base.addingTimeInterval(clock.seconds) })
    let wellness = WellnessController(
      rest: rest, settings: settings, store: WellnessActivityStore(url: nil),
      clock: { clock.seconds }, date: { base.addingTimeInterval(clock.seconds) },
      schedulesTimers: timers)
    rest.sync()
    wellness.sync()
    try await body(settings, rest, wellness, clock)
    rest.stop()
    await wellness.prepareForTermination()
  }

  @Test func screenBreaksRotatePicturesAndKeepIndependentPrompts() async throws {
    try await fixture { settings, _, wellness, clock in
      settings.wellnessPreferences.background = .rotation
      wellness.startBreak(.eye)
      let first = try #require(wellness.screenBreakPresentation)
      #expect(first.background == .mountain && first.prompt == .lookAway)

      clock.seconds += 2
      settings.wellnessPreferences.background = .solid
      wellness.sync()
      wellness.startBreak(.stand)
      #expect(wellness.screenBreakPresentation == first)
      #expect(wellness.screenBreakElapsed == 2)
      wellness.finishEyeRest(completed: false)
      #expect(wellness.screenBreakPresentation == nil && wellness.screenBreakElapsed == nil)

      settings.wellnessPreferences.background = .rotation
      wellness.startBreak(.short)
      #expect(wellness.isEyeRestActive && wellness.screenBreakPresentation == nil)
      wellness.finishEyeRest(completed: false)

      wellness.startBreak(.stand)
      #expect(wellness.screenBreakPresentation?.background == .ocean)
      #expect(wellness.screenBreakPresentation?.prompt == .standAndLook)
      wellness.finishEyeRest(completed: false)

      wellness.startBreak(.eye)
      #expect(wellness.screenBreakPresentation?.background == .mountain)
      #expect(wellness.screenBreakPresentation?.prompt == .blink)
      wellness.finishEyeRest(completed: false)

      wellness.startBreak(.stand)
      #expect(wellness.screenBreakPresentation?.background == .ocean)
      #expect(wellness.screenBreakPresentation?.prompt == .walk)
    }
  }

  @Test func idleMenuProgressSharesDeadlineAndDropsItsWakeWhenHidden() async throws {
    try await fixture { _, _, wellness, clock in
      wellness.setMenuProgressVisible(true)
      #expect(wellness.menuProgressQuarter == 0 && wellness.nextWake == 450)
      clock.seconds = 450
      wellness.refresh()
      #expect(wellness.menuProgressQuarter == 1 && wellness.nextWake == 900)
      wellness.setMenuProgressVisible(false)
      #expect(wellness.menuProgressQuarter == nil && wellness.nextWake == 1800)
    }
  }

  @Test(arguments: WellnessReminderDisplay.allCases)
  func scheduledWaterReplacesBlinkPreviewInSamePanel(_ placement: WellnessReminderDisplay)
    async throws
  {
    try await fixture { settings, rest, wellness, clock in
      _ = NSApplication.shared
      settings.restEnabled = false
      rest.sync()
      #expect(!settings.showsWellnessInMenuBar)
      settings.wellnessPreferences.reminderDisplay = placement
      settings.wellnessPreferences.setEnabled(true, for: .water)
      settings.wellnessPreferences.setIntervalMinutes(1, for: .water)
      wellness.sync()
      let windows = RestWindowController(rest: rest, wellness: wellness)
      let presenter = WellnessReminderPresenter(
        wellness: wellness, windows: windows, refreshContext: {})
      defer {
        presenter.dismiss()
        windows.stop()
      }
      presenter.preview(kind: .blink)
      let panel = try #require(
        NSApp.windows.compactMap { $0 as? RestReminderPanel }.first { $0.isVisible })
      let screen = try #require(panel.screen)
      #expect((abs(panel.frame.midX - screen.visibleFrame.midX) < 1) == (placement == .center))
      #expect(panel.ignoresMouseEvents && !panel.isKeyWindow && wellness.pending.isEmpty)

      settings.wellnessPreferences.reminderCompanion = .banjin
      presenter.reconcile()
      #expect(!panel.isVisible && panel.contentView == nil && wellness.pending.isEmpty)
      presenter.preview(kind: .blink)
      #expect(panel.isVisible && panel.ignoresMouseEvents)

      clock.seconds = 60
      wellness.refresh()
      #expect(wellness.pending == [.water] && panel.isVisible)
      presenter.preview(kind: .blink)
      for _ in 0..<60 where panel.ignoresMouseEvents {
        try await Task.sleep(for: .milliseconds(25))
      }
      #expect(!panel.ignoresMouseEvents)
      wellness.acceptReminder([.water])
      #expect(wellness.pending.isEmpty && !panel.isVisible && panel.contentView == nil)
      #expect(!wellness.isEyeRestActive && wellness.nextWake == 120)
    }
  }

  @Test(
    arguments: [WellnessReminderCompanion.handDrawn, .banjin, .baliang])
  func pelvicReminderPreviewStartsExerciseFromItsPrimaryAction(
    _ companion: WellnessReminderCompanion
  ) async throws {
    try await fixture { settings, rest, wellness, clock in
      _ = NSApplication.shared
      settings.wellnessPreferences.reminderCompanion = companion
      let windows = RestWindowController(rest: rest, wellness: wellness)
      let presenter = WellnessReminderPresenter(
        wellness: wellness, windows: windows, refreshContext: {})
      wellness.onStateChange = { windows.ensureRestVisible() }
      defer {
        wellness.onStateChange = nil
        presenter.dismiss()
        windows.stop()
      }

      NotificationCenter.default.post(
        name: .restReminderPreview, object: HealthReminderKind.pelvic)
      let preview = try #require(
        NSApp.windows.compactMap { $0 as? RestReminderPanel }.first { $0.isVisible })
      #expect(wellness.pending.isEmpty && !wellness.isEyeRestActive)

      var content: RestReminderContent?
      let clockDeadline = ContinuousClock.now + .seconds(5)
      while ContinuousClock.now < clockDeadline {
        if !preview.ignoresMouseEvents,
          let host = preview.contentView
            as? ReminderHostingView<ModifiedContent<RestReminderContent, _FrameLayout>>
        {
          content = host.rootView.content
          break
        }
        try await Task.sleep(for: .milliseconds(25))
      }
      let displayID = try #require(preview.screen?.restDisplayID)
      let reminder = try #require(content)
      #expect(reminder.kind == .pelvic && reminder.companion == companion)
      reminder.start()

      let exercise = try #require(
        NSApp.windows.first {
          $0.identifier == NSUserInterfaceItemIdentifier("XStatsPelvicExercise") && $0.isVisible
        })
      #expect(!preview.isVisible && preview.contentView == nil)
      #expect(exercise.screen?.restDisplayID == displayID && windows.restOverlayCount == 1)
      #expect(wellness.pelvicStep?.phase == .prepare && wellness.pending.isEmpty)
      clock.seconds = 3
      wellness.refresh()
      #expect(wellness.pelvicStep?.phase == .contract)
      wellness.finishEyeRest(completed: false)
      #expect(!exercise.isVisible && windows.restOverlayCount == 0)
      reminder.start()
      #expect(!wellness.isEyeRestActive && windows.restOverlayCount == 0)
    }
  }

  @Test func disablingWellnessLetsPomodoroEnterAndFinishItsBreak() async throws {
    try await fixture(timers: true) { settings, rest, wellness, clock in
      _ = NSApplication.shared
      settings.restMode = .cycle
      rest.setRunning(true)
      let focusDeadline = try #require(rest.deadline)
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }

      settings.wellnessEnabled = false
      wellness.sync()
      wellness.startShortRest()
      #expect(!wellness.isEyeRestActive && !wellness.hasDeadlineTimer)
      #expect(rest.deadline == focusDeadline && rest.isRunning)

      clock.seconds = Double(focusDeadline) / 1e9 + 1
      rest.sync()
      windows.ensureRestVisible()
      #expect(rest.phase == .rest && rest.isRunning)
      #expect(windows.restOverlayCount == NSScreen.screens.count)

      let breakDeadline = try #require(rest.deadline)
      clock.seconds = Double(breakDeadline) / 1e9 + 1
      rest.sync()
      windows.ensureRestVisible()
      #expect(rest.phase == .work && rest.isRunning)
      #expect(windows.restOverlayCount == 0)
    }
  }

  @Test func disablingTimerPreservesAnActiveWellnessBreakAndItsEndTime() async throws {
    try await fixture(timers: true) { settings, rest, wellness, clock in
      rest.skip()
      try #require(rest.phase == .rest && rest.isRunning)
      wellness.startShortRest()
      let breakDeadline = try #require(wellness.nextWake)
      #expect(wellness.isEyeRestActive && !wellness.hasDisplayTimer)

      clock.seconds = 12
      settings.restEnabled = false
      rest.sync()
      #expect(wellness.isEyeRestActive && wellness.hasDisplayTimer)
      #expect(wellness.nextWake == breakDeadline)
      #expect(wellness.eyeRestSecondsRemaining == breakDeadline - 12)

      clock.seconds = breakDeadline
      wellness.refresh()
      #expect(!wellness.isEyeRestActive && !wellness.hasDisplayTimer)
      await wellness.flush()
      #expect(wellness.summary.today?.restSeconds == breakDeadline)
    }
  }

  @Test func cancellingTimerConflictKeepsResumeFocusAfterEyeBreak() async throws {
    try await fixture { settings, rest, wellness, clock in
      let timer = TimerController(rest: rest, settings: settings, clock: { clock.seconds })
      defer { timer.stop() }
      rest.startPause()
      clock.seconds += 10
      wellness.startShortRest()
      wellness.finishEyeRest(completed: false)
      #expect(wellness.canContinueFocus)
      timer.startPauseCountdown()
      wellness.continueFocus()
      #expect(timer.pendingStart == .pomodoro)
      timer.cancelSwitch()
      #expect(wellness.canContinueFocus)
      #expect(rest.isRunning == false)
      wellness.continueFocus()
      timer.confirmSwitch()
      #expect(rest.isRunning)
      #expect(wellness.canContinueFocus == false)
    }
  }

  @Test func eyeReminderWorksWithoutPomodoroAndCompletedEyeRestResetsIt() async throws {
    try await fixture { _, rest, wellness, clock in
      #expect(!rest.isRunning)
      clock.seconds = 1800
      wellness.refresh()
      #expect(wellness.pending == [.rest])
      wellness.startShortRest()
      clock.seconds += 60
      wellness.refresh()
      await wellness.flush()
      #expect(!wellness.isEyeRestActive && wellness.pending.isEmpty)
      #expect(wellness.summary.today?.restSeconds == 60)
      #expect(wellness.nextWake == clock.seconds + 1800)
    }
  }

  @Test func mergedReminderStartsOneBreakAndDefersWaterUntilItEnds() async throws {
    try await fixture { settings, _, wellness, clock in
      settings.wellnessPreferences.breakSeconds = 20
      for kind in [HealthReminderKind.stand, .water, .blink] {
        settings.wellnessPreferences.setEnabled(true, for: kind)
        settings.wellnessPreferences.setIntervalMinutes(30, for: kind)
      }
      wellness.sync()
      var deliveries: [Set<HealthReminderKind>] = []
      wellness.onReminder = { deliveries.append($0) }
      clock.seconds = 1800
      wellness.refresh()
      #expect(deliveries == [[.rest, .stand]])
      wellness.acceptReminder([.rest, .stand])
      #expect(wellness.breakKind == .stand && wellness.eyeRestDuration == 45)
      clock.seconds = 1815
      wellness.acceptReminder([.rest, .stand])
      wellness.refresh()
      #expect(wellness.eyeRestSecondsRemaining == 30)
      #expect(deliveries == [[.rest, .stand]])
      clock.seconds = 1845
      wellness.refresh()
      #expect(deliveries == [[.rest, .stand], [.water]])
      wellness.acceptReminder([.rest, .stand])
      #expect(!wellness.isEyeRestActive && wellness.pending == [.water])
    }
  }

  @Test func unansweredReminderIsReplacedAtTheNextIntervalOnlyOnce() async throws {
    try await fixture { _, _, wellness, clock in
      var deliveries: [Set<HealthReminderKind>] = []
      var dismissals = 0
      wellness.onReminder = { deliveries.append($0) }
      wellness.onDismissReminder = { dismissals += 1 }
      clock.seconds = 1800
      wellness.refresh()
      wellness.refresh()
      #expect(deliveries == [[.rest]] && dismissals == 0)
      clock.seconds = 3600
      wellness.refresh()
      wellness.refresh()
      #expect(deliveries == [[.rest], [.rest]] && dismissals == 1)
    }
  }

  @Test func pelvicGuideKeepsOneCompactWindowAcrossPhasesAndClosesOnFinish() async throws {
    try await fixture(timers: true) { settings, rest, wellness, clock in
      _ = NSApplication.shared
      settings.wellnessPreferences.breakEnabled = false
      settings.wellnessPreferences.reminderDisplay = .center
      wellness.sync()
      let screen = try #require(NSScreen.screens.last)
      let displayID = try #require(screen.restDisplayID)
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      wellness.onStateChange = { windows.ensureRestVisible() }
      defer { wellness.onStateChange = nil }
      let identifier = NSUserInterfaceItemIdentifier("XStatsPelvicExercise")
      windows.startReminder(on: displayID) { wellness.startBreak(.pelvic) }
      let panel = try #require(
        NSApp.windows.first { $0.identifier == identifier && $0.isVisible } as? RestPanel)
      #expect(windows.restOverlayCount == 1 && panel.screen?.restDisplayID == displayID)
      #expect(panel.frame.width <= PelvicExerciseView.preferredWidth && panel.frame.height > 180)
      #expect(abs(panel.frame.midX - screen.visibleFrame.midX) < 1)
      #expect(abs(panel.frame.midY - screen.visibleFrame.midY) < 1)
      #expect(wellness.hasDisplayTimer && wellness.hasDeadlineTimer)
      let frame = panel.frame
      clock.seconds = 14
      wellness.refresh()
      #expect(wellness.pelvicStep?.round == 2 && wellness.pelvicStep?.secondsRemaining == 1)
      clock.seconds = 15
      wellness.refresh()
      #expect(wellness.pelvicStep?.phase == .relax && panel.isVisible && panel.frame == frame)

      panel.cancelOperation(nil)
      #expect(!panel.isVisible && panel.contentView == nil && windows.canRestoreRest)
      settings.wellnessPreferences.reminderDisplay = .edge
      windows.restoreRest()
      let restored = try #require(
        NSApp.windows.first { $0.identifier == identifier && $0.isVisible })
      #expect(abs(restored.frame.height - frame.height) < 1)
      #expect(restored.screen?.restDisplayID == displayID)
      #expect(abs(restored.frame.midX - screen.visibleFrame.midX) > 1)
      #expect(wellness.pelvicStep?.round == 2)
      clock.seconds = 47
      wellness.refresh()
      #expect(wellness.pelvicStep?.round == 5 && wellness.pelvicStep?.secondsRemaining == 1)
      clock.seconds = 48
      wellness.refresh()
      #expect(!restored.isVisible && restored.contentView == nil && windows.restOverlayCount == 0)
      #expect(!wellness.isEyeRestActive && !wellness.hasDisplayTimer && !wellness.hasDeadlineTimer)

      wellness.startBreak(.pelvic)
      #expect(windows.restOverlayCount == 1)
      wellness.finishEyeRest(completed: false)
      #expect(windows.restOverlayCount == 0 && !windows.canRestoreRest)
      #expect(!wellness.hasDisplayTimer && !wellness.hasDeadlineTimer)
    }
  }

  @Test func lightRemindersKeepFocusRunningAndPelvicStartsExplicitly() async throws {
    try await fixture { settings, rest, wellness, clock in
      settings.wellnessPreferences.breakEnabled = false
      settings.wellnessPreferences.autoStartBreak = true
      for kind in [HealthReminderKind.water, .blink, .pelvic] {
        settings.wellnessPreferences.setEnabled(true, for: kind)
        settings.wellnessPreferences.setIntervalMinutes(1, for: kind)
      }
      wellness.sync()
      rest.setRunning(true)
      let focusDeadline = rest.deadline
      clock.seconds = 60
      wellness.refresh()
      #expect(wellness.pending == [.water])
      wellness.acceptReminder([.water])
      #expect(rest.isRunning && rest.deadline == focusDeadline)
      clock.seconds = 74
      wellness.refresh()
      #expect(wellness.pending == [.pelvic] && !wellness.isEyeRestActive)
      clock.seconds = 86
      wellness.refresh()
      #expect(wellness.pending == [.blink])
      wellness.acceptReminder([.blink])
      #expect(rest.isRunning && rest.deadline == focusDeadline)
      wellness.startBreak(.pelvic)
      #expect(wellness.eyeRestDuration == 48)
      #expect(wellness.pelvicStep?.phase == .prepare && !rest.isRunning)
      clock.seconds = 89
      wellness.refresh()
      #expect(wellness.pelvicStep?.phase == .contract)
      clock.seconds = 92
      wellness.refresh()
      #expect(wellness.pelvicStep?.phase == .relax && wellness.pelvicStep?.secondsRemaining == 6)
    }
  }

  @Test func overlappingPausesFreezeDeadlinesAndIdleResetStartsFresh() async throws {
    try await fixture { settings, rest, wellness, clock in
      settings.wellnessPreferences.setEnabled(true, for: .stand)
      settings.wellnessPreferences.setIntervalMinutes(10, for: .stand)
      wellness.sync()
      rest.setRunning(true)
      let focusDeadline = rest.deadline
      #expect(wellness.nextReminderKind == .stand)
      clock.seconds = 100
      wellness.pauseReminders()
      wellness.setContextPaused(true)
      clock.seconds = 200
      wellness.resumeReminders()
      #expect(wellness.remindersPaused && wellness.nextReminderAt == nil)
      #expect(rest.isRunning && rest.deadline == focusDeadline)
      wellness.resetAfterIdle()
      clock.seconds = 300
      wellness.setContextPaused(false)
      #expect(!wellness.remindersPaused && wellness.nextWake == 900)
      clock.seconds = 899
      wellness.refresh()
      #expect(wellness.pending.isEmpty)
      clock.seconds = 900
      wellness.refresh()
      #expect(wellness.pending == [.stand])
    }
  }

  @Test func manualPauseAutomaticallyResumesFromTheSharedMonotonicWake() async throws {
    try await fixture { settings, _, wellness, clock in
      clock.seconds = 100
      wellness.pauseReminders()
      #expect(wellness.isManuallyPaused && wellness.remindersPaused)
      #expect(wellness.nextWake == 1900 && wellness.nextReminderAt == nil)
      let resumeAt = Date(timeIntervalSince1970: 1_800_057_600 + 1900)
      #expect(wellness.manualReminderResumeAt == resumeAt)
      clock.seconds = 400
      wellness.pauseReminders()
      #expect(wellness.nextWake == 1900)
      #expect(wellness.manualReminderResumeAt == resumeAt)
      settings.wellnessPreferences.breakEnabled = false
      #expect(wellness.manualReminderResumeAt == nil)
      settings.wellnessPreferences.breakEnabled = true
      clock.seconds = 1899
      wellness.refresh()
      #expect(wellness.isManuallyPaused)
      clock.seconds = 1901
      wellness.refresh()
      #expect(!wellness.isManuallyPaused && !wellness.remindersPaused)
      #expect(wellness.manualReminderResumeAt == nil)
      #expect(wellness.nextWake == 3600)
      clock.seconds = 3600
      wellness.refresh()
      #expect(wellness.pending == [.rest])
    }
  }

  @Test func expiringManualPauseCannotResumeContextProtection() async throws {
    try await fixture { _, _, wellness, clock in
      clock.seconds = 100
      wellness.setContextPaused(true)
      wellness.pauseReminders()
      #expect(wellness.isManuallyPaused && wellness.nextWake == 1900)
      #expect(wellness.manualReminderResumeAt == nil)
      clock.seconds = 1900
      wellness.refresh()
      #expect(!wellness.isManuallyPaused && wellness.remindersPaused)
      wellness.resumeReminders()
      #expect(wellness.remindersPaused && wellness.nextWake == nil)
      clock.seconds = 2000
      wellness.setContextPaused(false)
      #expect(!wellness.remindersPaused && wellness.nextWake == 3700)
    }
  }

  @Test func lockedManualPauseExpiresOnUnlockWithoutCountingLockedTime() async throws {
    try await fixture { _, _, wellness, clock in
      clock.seconds = 100
      wellness.pauseReminders()
      clock.seconds = 200
      wellness.suspend()
      #expect(wellness.nextWake == nil)
      #expect(wellness.manualReminderResumeAt == nil)
      clock.seconds = 2500
      wellness.refresh()
      #expect(wellness.isManuallyPaused && wellness.remindersPaused && wellness.pending.isEmpty)
      wellness.resume()
      #expect(!wellness.isManuallyPaused && !wellness.remindersPaused)
      #expect(wellness.nextWake == 4200)
    }
  }

  @Test func pomodoroBreakConsumesOnlyScreenRemindersAndDeliversWaterAfterward() async throws {
    try await fixture { settings, rest, wellness, clock in
      for kind in [HealthReminderKind.stand, .water, .blink] {
        settings.wellnessPreferences.setEnabled(true, for: kind)
        settings.wellnessPreferences.setIntervalMinutes(25, for: kind)
      }
      wellness.sync()
      var deliveries: [Set<HealthReminderKind>] = []
      wellness.onReminder = { deliveries.append($0) }
      rest.setRunning(true)
      clock.seconds = 1500
      wellness.refresh()
      #expect(rest.phase.isResting && wellness.pending == [.rest, .stand])
      #expect(wellness.standsDuringPomodoroRest)
      #expect(deliveries.isEmpty)
      clock.seconds = 1800
      wellness.refresh()
      wellness.refresh()
      #expect(wellness.pending == [.water] && deliveries == [[.water]])
      #expect(!wellness.standsDuringPomodoroRest)
      #expect(!wellness.isEyeRestActive)
    }
  }

  @Test func timerReminderStatusKeepsScheduledTimeAndDistinguishesSuspension() async throws {
    try await fixture { settings, _, wellness, _ in
      let deadline = try #require(wellness.nextReminderAt)
      #expect(TimerReminderStatus(wellness: wellness) == .scheduled(deadline))
      wellness.suspend()
      #expect(TimerReminderStatus(wellness: wellness) == .paused)
      wellness.resume()
      #expect(TimerReminderStatus(wellness: wellness) == .scheduled(deadline))
      settings.wellnessPreferences.breakEnabled = false
      wellness.sync()
      #expect(TimerReminderStatus(wellness: wellness) == .disabled)
    }
  }

  @Test func timerReminderStatusPrioritizesActiveBreakOverDisabledReminders() async throws {
    try await fixture { settings, _, wellness, _ in
      settings.wellnessPreferences.breakEnabled = false
      wellness.sync()
      wellness.startBreak(.short)
      #expect(TimerReminderStatus(wellness: wellness) == .resting)
      wellness.suspend(preservingRest: true)
      #expect(TimerReminderStatus(wellness: wellness) == .resting)
      wellness.finishEyeRest(completed: false)
      #expect(TimerReminderStatus(wellness: wellness) == .disabled)
    }
  }

  @Test func timerReminderStatusDistinguishesDueAndPostponedReminders() async throws {
    try await fixture { _, _, wellness, clock in
      clock.seconds = 1800
      wellness.refresh()
      #expect(TimerReminderStatus(wellness: wellness) == .pending)
      wellness.postpone(.rest)
      let deadline = try #require(wellness.nextReminderAt)
      #expect(TimerReminderStatus(wellness: wellness) == .scheduled(deadline))
      #expect(wellness.pending.isEmpty)
      wellness.suspend()
      #expect(TimerReminderStatus(wellness: wellness) == .paused)
      wellness.resume()
      #expect(TimerReminderStatus(wellness: wellness) == .scheduled(deadline))
    }
  }

  @Test func repeatedEyeRestRequestsKeepDeadlineAndRespectDisabledFeature() async throws {
    try await fixture { settings, _, wellness, clock in
      wellness.startShortRest()
      #expect(wellness.isEyeRestActive)
      clock.seconds = 30
      wellness.startShortRest()
      wellness.refresh()
      #expect(wellness.eyeRestSecondsRemaining == 30)
      clock.seconds = 60
      wellness.refresh()
      #expect(!wellness.isEyeRestActive)
      settings.wellnessEnabled = false
      wellness.sync()
      wellness.startShortRest()
      #expect(!wellness.isEyeRestActive)
    }
  }

  @Test func pomodoroBreakMergesAndSatisfiesReminderWithoutDuplicateTime() async throws {
    try await fixture { _, rest, wellness, clock in
      var notifications = 0
      wellness.onReminder = { _ in notifications += 1 }
      rest.setRunning(true)
      clock.seconds = 1500
      rest.sync()
      #expect(wellness.pending == [.rest] && notifications == 0)
      clock.seconds = 1680
      wellness.startShortRest()
      #expect(wellness.eyeRestDuration == 60)
      clock.seconds = 1740
      wellness.refresh()
      clock.seconds = 1800
      rest.sync()
      await wellness.flush()
      #expect(wellness.pending.isEmpty && !wellness.isEyeRestActive)
      #expect(wellness.summary.today?.focusSeconds == 1500)
      #expect(wellness.summary.today?.restSeconds == 300)
    }
  }

  @Test func eyeRestPausesFocusAndUserExplicitlyResumes() async throws {
    try await fixture { _, rest, wellness, clock in
      rest.setRunning(true)
      clock.seconds = 20
      wellness.startShortRest()
      #expect(!rest.isRunning && wellness.isEyeRestActive)
      clock.seconds = 80
      wellness.refresh()
      await wellness.flush()
      #expect(!rest.isRunning && wellness.canContinueFocus && !wellness.isEyeRestActive)
      #expect(
        wellness.summary.today?.focusSeconds == 20 && wellness.summary.today?.restSeconds == 60)
      wellness.continueFocus()
      #expect(rest.isRunning && rest.secondsRemaining == 1480)
    }
  }

  @Test func eyeRestDurationStaysFixedAndClearStartsANewSegment() async throws {
    try await fixture { settings, _, wellness, clock in
      settings.wellnessPreferences.breakSeconds = 120
      wellness.sync()
      wellness.startShortRest()
      clock.seconds = 10
      wellness.refresh()
      settings.wellnessPreferences.breakSeconds = 20
      wellness.sync()
      #expect(wellness.eyeRestDuration == 120 && wellness.eyeRestSecondsRemaining == 110)
      wellness.clearHistory()
      clock.seconds = 30
      wellness.finishEyeRest(completed: false)
      await wellness.flush()
      #expect(wellness.summary.today?.restSeconds == 20)
    }
  }

  @Test func endingFocusWhileRestingClearsResumeAction() async throws {
    try await fixture { _, rest, wellness, clock in
      rest.setRunning(true)
      clock.seconds = 10
      wellness.startShortRest()
      rest.endSession()
      #expect(!wellness.canContinueFocus && wellness.isEyeRestActive)
      clock.seconds = 70
      wellness.refresh()
      #expect(!wellness.isEyeRestActive && !wellness.canContinueFocus)
    }
  }

  @Test func suspendAndDisableReleaseTimersAndDoNotCountSleep() async throws {
    try await fixture(timers: true) { settings, _, wellness, clock in
      #expect(wellness.hasDeadlineTimer && !wellness.hasDisplayTimer)
      for _ in 0..<20 {
        wellness.startShortRest()
        #expect(wellness.hasDisplayTimer)
        wellness.finishEyeRest(completed: false)
        #expect(!wellness.hasDisplayTimer)
      }
      wellness.startShortRest()
      clock.seconds = 10
      wellness.suspend()
      #expect(!wellness.hasDeadlineTimer && !wellness.hasDisplayTimer && !wellness.isEyeRestActive)
      clock.seconds = 10000
      wellness.resume()
      await wellness.flush()
      #expect(wellness.pending.isEmpty && wellness.nextWake == 11790)
      #expect(wellness.summary.today?.restSeconds == 10)
      settings.wellnessPreferences.breakEnabled = false
      wellness.sync()
      #expect(!wellness.hasDeadlineTimer)
      wellness.startShortRest()
      settings.wellnessEnabled = false
      wellness.sync()
      #expect(!wellness.isEyeRestActive && !wellness.hasDisplayTimer && !wellness.hasDeadlineTimer)
    }
  }
  @Test func manualBreaksPreserveFocusAndIndependentTimers() async throws {
    try await fixture { settings, rest, wellness, clock in
      let timer = TimerController(rest: rest, settings: settings, clock: { clock.seconds })
      defer { timer.stop() }
      rest.setRunning(true)
      clock.seconds = 20
      let rounds = rest.completedRounds
      wellness.startBreak(.long)
      #expect(wellness.breakKind == .long)
      #expect(wellness.eyeRestDuration == Double(settings.restLongBreakMinutes * 60))
      #expect(!rest.isRunning && wellness.canContinueFocus)
      timer.startPauseCountdown()
      timer.startPauseStopwatch()
      clock.seconds += wellness.eyeRestDuration
      wellness.refresh()
      #expect(!wellness.isEyeRestActive && !rest.isRunning)
      #expect(rest.completedRounds == rounds)
      #expect(timer.countdown.isRunning && timer.stopwatch.isRunning)
      #expect(wellness.canContinueFocus)
    }
  }

  @Test func screenSleepPreservesDeadlineWithoutDisplayTimersAndCompletesOnce() async throws {
    try await fixture(timers: true) { settings, _, wellness, clock in
      settings.timerPreferences.sleepDisplayDuringBreak = true
      var sleeps = 0
      wellness.onSleepDisplay = { sleeps += 1 }
      wellness.startBreak(.short)
      let duration = wellness.eyeRestDuration
      wellness.startBreak(.long)
      #expect(sleeps == 1 && wellness.breakKind == .short)
      clock.seconds = 10
      wellness.suspend(preservingRest: true)
      wellness.suspend(preservingRest: true)
      #expect(wellness.isEyeRestActive && !wellness.hasDisplayTimer && wellness.hasDeadlineTimer)
      clock.seconds = 20
      wellness.resume()
      #expect(wellness.isEyeRestActive && wellness.eyeRestSecondsRemaining == duration - 20)
      wellness.suspend(preservingRest: true)
      clock.seconds = duration + 100
      wellness.resume()
      wellness.refresh()
      await wellness.flush()
      #expect(sleeps == 1 && !wellness.isEyeRestActive)
      #expect(
        wellness.summary.todayActivities.filter { $0.kind == .rest }.map(\.completed) == [true])
      #expect(wellness.summary.today?.restSeconds == duration)
    }
  }

  @Test func escapeHidesPomodoroReminderWithoutSkippingTheBreak() async throws {
    try await fixture { settings, rest, wellness, _ in
      _ = NSApplication.shared
      settings.restMode = .cycle
      rest.skip()
      try #require(rest.phase == .rest && rest.isRunning)
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      windows.ensureRestVisible()
      let deadline = rest.deadline
      let overlays = NSApp.windows.compactMap { $0 as? RestPanel }.filter(\.isVisible)
      for screen in NSScreen.screens {
        #expect(overlays.contains { $0.frame == screen.frame })
      }
      let overlay = try #require(overlays.first)
      overlay.cancelOperation(nil)
      #expect(rest.phase == .rest && rest.isRunning && rest.deadline == deadline)
      #expect(windows.restOverlayCount == 0)
    }
  }

  @Test func hiddenHUDReleasesItsSwiftUIContent() async throws {
    try await fixture { settings, rest, wellness, clock in
      _ = NSApplication.shared
      let timer = TimerController(rest: rest, settings: settings, clock: { clock.seconds })
      let windows = RestWindowController(rest: rest, wellness: wellness, timer: timer)
      defer {
        windows.stop()
        timer.stop()
      }
      timer.startPauseStopwatch()
      for _ in 0..<3 {
        windows.showHUD()
        let panel = try #require(
          NSApp.windows.compactMap { $0 as? RestPanel }.first {
            $0.hudDragEnabled && $0.isVisible
          })
        #expect(panel.contentView != nil)
        #expect(timer.hasDisplayTimer)
        windows.hideHUD()
        #expect(!panel.isVisible && panel.contentView == nil)
        #expect(!timer.hasDisplayTimer && timer.stopwatch.isRunning)
      }
    }
  }

  @Test func dismissedPomodoroStaysHiddenUntilRestoredOrTheNextRound() async throws {
    try await fixture { settings, rest, wellness, clock in
      _ = NSApplication.shared
      settings.restMode = .cycle
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      rest.onRestChange = { [weak windows] _ in windows?.ensureRestVisible() }
      rest.setRunning(true)
      clock.seconds = Double(settings.restWorkMinutes * 60)
      rest.sync()
      #expect(rest.phase == .rest && windows.restOverlayCount == NSScreen.screens.count)
      let deadline = rest.deadline
      let completed = rest.completedToday
      windows.dismissRest()
      #expect(windows.canRestoreRest)
      NotificationCenter.default.post(
        name: NSApplication.didChangeScreenParametersNotification, object: nil)
      clock.seconds += 10
      rest.setRunning(false)
      windows.restoreRest()
      #expect(windows.restOverlayCount == 0 && !windows.canRestoreRest)
      rest.setRunning(true)
      #expect(windows.restOverlayCount == 0 && rest.deadline == deadline)
      windows.restoreRest()
      windows.restoreRest()
      #expect(windows.restOverlayCount == NSScreen.screens.count && !windows.canRestoreRest)
      #expect(rest.completedToday == completed && rest.deadline == deadline)
      windows.dismissRest()
      // 休眠跨过完整专注后仍可能是短休，新的轮次必须显示提醒。
      rest.suspend()
      clock.seconds += Double((settings.restWorkMinutes + settings.restBreakMinutes) * 60)
      rest.sync()
      windows.ensureRestVisible()
      #expect(rest.phase == .rest && windows.restOverlayCount == NSScreen.screens.count)
      windows.stop()
      NotificationCenter.default.post(
        name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(windows.restOverlayCount == 0)
    }
  }

  @Test func endingAPausedDismissedSessionDoesNotHideTheNextSession() async throws {
    try await fixture { settings, rest, wellness, clock in
      _ = NSApplication.shared
      settings.restMode = .cycle
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      rest.onRestChange = { [weak windows] _ in windows?.ensureRestVisible() }
      rest.onStateChange = { [weak windows] in windows?.ensureRestVisible() }
      rest.setRunning(true)
      clock.seconds = Double(settings.restWorkMinutes * 60)
      rest.sync()
      windows.dismissRest()
      rest.setRunning(false)
      rest.endSession()
      rest.setRunning(true)
      clock.seconds += Double(settings.restWorkMinutes * 60)
      rest.sync()
      #expect(rest.phase == .rest && windows.restOverlayCount == NSScreen.screens.count)
    }
  }

  @Test func aNewEyeBreakIsVisibleWhenPomodoroRestWasAlsoDismissed() async throws {
    try await fixture { settings, rest, wellness, _ in
      _ = NSApplication.shared
      settings.restMode = .cycle
      rest.skip()
      try #require(rest.phase == .rest && rest.isRunning)
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      wellness.onStateChange = { [weak windows] in windows?.ensureRestVisible() }
      wellness.startShortRest()
      windows.dismissRest()
      wellness.finishEyeRest(completed: false)
      #expect(windows.restOverlayCount == 0)
      wellness.startShortRest()
      #expect(windows.restOverlayCount == NSScreen.screens.count)
    }
  }

  @Test func dismissedManualBreakRestoresRemainingTimeButNotExpiredBreaks() async throws {
    try await fixture { _, rest, wellness, clock in
      _ = NSApplication.shared
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      wellness.onStateChange = { [weak windows] in windows?.ensureRestVisible() }
      wellness.startShortRest()
      let duration = wellness.eyeRestDuration
      let overlay = try #require(
        NSApp.windows.compactMap { $0 as? RestPanel }.first { $0.isVisible })
      overlay.cancelOperation(nil)
      clock.seconds = 10
      wellness.refresh()
      NotificationCenter.default.post(
        name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(wellness.isEyeRestActive && wellness.eyeRestSecondsRemaining == duration - 10)
      #expect(windows.restOverlayCount == 0 && windows.canRestoreRest)
      wellness.suspend(preservingRest: true)
      windows.restoreRest()
      #expect(windows.restOverlayCount == 0 && !windows.canRestoreRest)
      wellness.resume()
      #expect(windows.restOverlayCount == 0)
      windows.restoreRest()
      #expect(windows.restOverlayCount == NSScreen.screens.count)
      #expect(wellness.eyeRestSecondsRemaining == duration - 10)
      windows.dismissRest()
      clock.seconds = duration + 1
      windows.restoreRest()
      #expect(!wellness.isEyeRestActive && windows.restOverlayCount == 0 && !windows.canRestoreRest)
      wellness.startBreak(.long)
      #expect(windows.restOverlayCount == NSScreen.screens.count)
    }
  }

  @Test func screenChangesDuringSuspendedBreakDoNotRecreateOverlays() async throws {
    try await fixture { _, rest, wellness, clock in
      _ = NSApplication.shared
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      wellness.startBreak(.short)
      let duration = wellness.eyeRestDuration
      wellness.suspend(preservingRest: true)
      #expect(wellness.isEyeRestActive && wellness.isSystemPaused)
      NotificationCenter.default.post(
        name: NSApplication.didChangeScreenParametersNotification, object: nil)
      #expect(windows.restOverlayCount == 0)
      windows.ensureRestVisible()
      #expect(windows.restOverlayCount == 0)
      clock.seconds = duration + 1
      wellness.refresh()
      #expect(!wellness.isEyeRestActive)
      NotificationCenter.default.post(
        name: NSApplication.didChangeScreenParametersNotification, object: nil)
      wellness.resume()
      #expect(windows.restOverlayCount == 0)
    }
  }

  @Test func suspendedBreakCanShowOverlaysAgainBeforeDeadline() async throws {
    try await fixture { _, rest, wellness, _ in
      _ = NSApplication.shared
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      wellness.startBreak(.short)
      windows.showRest()
      #expect(windows.restOverlayCount == NSScreen.screens.count)
      wellness.suspend(preservingRest: true)
      windows.showRest()
      #expect(windows.restOverlayCount == 0)
      wellness.resume()
      windows.ensureRestVisible()
      #expect(windows.restOverlayCount == NSScreen.screens.count)
    }
  }

  @Test func disableWhileScreenSleepsEndsManualBreakWithoutCompletion() async throws {
    try await fixture { settings, _, wellness, clock in
      wellness.startBreak(.long)
      clock.seconds = 10
      wellness.suspend(preservingRest: true)
      settings.wellnessEnabled = false
      wellness.sync()
      #expect(!wellness.isEyeRestActive)
      wellness.resume()
      await wellness.flush()
      #expect(!wellness.isEyeRestActive && wellness.summary.today?.restSeconds == 10)
      #expect(
        wellness.summary.todayActivities.filter { $0.kind == .rest }.map(\.completed) == [false])
    }
  }

  @Test func embeddedEyeBreakCountsScreenOffSegmentOnce() async throws {
    try await fixture { _, rest, wellness, clock in
      rest.setRunning(true)
      clock.seconds = 1500
      rest.sync()
      clock.seconds = 1510
      wellness.startShortRest()
      clock.seconds = 1520
      wellness.suspend(preservingRest: true)
      rest.suspend()
      clock.seconds = 1570
      wellness.refresh()
      await wellness.flush()
      #expect(wellness.isEyeRestActive == false && wellness.isSystemPaused)
      #expect(wellness.summary.today?.restSeconds == 70)
      #expect(rest.isRunning == false)
      wellness.resume()
      wellness.refresh()
      await wellness.flush()
      #expect(wellness.summary.today?.restSeconds == 70)
    }
  }

}
