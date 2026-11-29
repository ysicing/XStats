// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Foundation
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
      #expect(wellness.pelvicPhase == .prepare && !rest.isRunning)
      clock.seconds = 89
      wellness.refresh()
      #expect(wellness.pelvicPhase == .contract)
      clock.seconds = 92
      wellness.refresh()
      #expect(wellness.pelvicPhase == .relax && wellness.pelvicStep?.secondsRemaining == 6)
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
    try await fixture { _, _, wellness, clock in
      clock.seconds = 100
      wellness.pauseReminders()
      #expect(wellness.isManuallyPaused && wellness.remindersPaused)
      #expect(wellness.nextWake == 1900 && wellness.nextReminderAt == nil)
      clock.seconds = 400
      wellness.pauseReminders()
      #expect(wellness.nextWake == 1900)
      clock.seconds = 1899
      wellness.refresh()
      #expect(wellness.isManuallyPaused)
      clock.seconds = 1901
      wellness.refresh()
      #expect(!wellness.isManuallyPaused && !wellness.remindersPaused)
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
      settings.restEnabled = false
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
      settings.restEnabled = false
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
      var completions = 0
      wellness.onSleepDisplay = { sleeps += 1 }
      wellness.onBreakCompleted = { completions += 1 }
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
      #expect(completions == 1 && sleeps == 1 && !wellness.isEyeRestActive)
      #expect(wellness.summary.today?.restSeconds == duration)
    }
  }

  @Test func escapeHidesPomodoroReminderWithoutSkippingTheBreak() async throws {
    try await fixture { settings, rest, wellness, _ in
      _ = NSApplication.shared
      settings.restMode = .cycle
      rest.selectPhase(.rest)
      rest.setRunning(true)
      let windows = RestWindowController(rest: rest, wellness: wellness)
      defer { windows.stop() }
      windows.ensureRestVisible()
      let deadline = rest.deadline
      let overlay = try #require(
        NSApp.windows.compactMap { $0 as? RestPanel }.first { $0.isVisible })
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
      rest.selectPhase(.rest)
      rest.setRunning(true)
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
      var completions = 0
      wellness.onBreakCompleted = { completions += 1 }
      wellness.startBreak(.long)
      clock.seconds = 10
      wellness.suspend(preservingRest: true)
      settings.restEnabled = false
      wellness.sync()
      #expect(!wellness.isEyeRestActive && completions == 0)
      wellness.resume()
      #expect(!wellness.isEyeRestActive)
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
