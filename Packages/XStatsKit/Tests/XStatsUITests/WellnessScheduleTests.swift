// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

struct WellnessScheduleTests {
  @Test func remindersDefaultOffAndIgnoreRemovedPreferences() throws {
    let legacy = Data(
      #"{"breakEnabled":false,"breakIntervalMinutes":30,"breakSeconds":60,"companionEnabled":false,"waterEnabled":true,"waterIntervalMinutes":60,"breathingMinutes":3,"breathingPattern":"gentle","waterGoal":8}"#
        .utf8)
    let preferences = try JSONDecoder().decode(WellnessPreferences.self, from: legacy)
    #expect(preferences == WellnessPreferences())
    #expect(HealthReminderKind.allCases.allSatisfy { !preferences.isEnabled($0) })
    #expect(preferences.intervalMinutes(for: .water) == 40)
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    #expect(schedule.nextReminder()?.deadline == nil && schedule.pending.isEmpty)
    let encoded = try JSONEncoder().encode(preferences)
    let keys = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    #expect(keys["waterEnabled"] == nil && keys["waterIntervalMinutes"] == nil)
    #expect(keys["breathingPattern"] == nil && keys["waterGoal"] == nil)
    #expect(keys["companionEnabled"] == nil)
  }

  @Test func reminderPreferencesRoundTripAlongsideLegacyRestSettings() throws {
    var preferences = WellnessPreferences()
    preferences.setEnabled(true, for: .rest)
    preferences.setIntervalMinutes(45, for: .rest)
    preferences.breakSeconds = 120
    preferences.setEnabled(true, for: .water)
    preferences.setIntervalMinutes(50, for: .water)
    preferences.reminderDisplay = .edge
    preferences.autoStartBreak = true
    preferences.pauseForFullScreen = false
    preferences.excludedBundleIDs = ["example.app"]
    let data = try JSONEncoder().encode(preferences)
    let decoded = try JSONDecoder().decode(WellnessPreferences.self, from: data)
    #expect(decoded == preferences)
    #expect(decoded.breakEnabled && decoded.breakIntervalMinutes == 45)
    #expect(decoded.breakSeconds == 120)
    #expect(decoded.isEnabled(.water) && decoded.intervalMinutes(for: .water) == 50)
  }

  @Test func simultaneousRemindersMergeScreenBreaksSkipBlinkAndDeferWater() {
    var preferences = WellnessPreferences()
    for kind in HealthReminderKind.allCases {
      preferences.setEnabled(true, for: kind)
      preferences.setIntervalMinutes(30, for: kind)
    }
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    #expect(schedule.due(at: 1800) == [.rest, .stand])
    #expect(schedule.due(at: 1800).isEmpty)
    #expect(schedule.due(at: 1810).isEmpty)
    #expect(schedule.due(at: 1812) == [.water])
    #expect(schedule.due(at: 1825).isEmpty)
    #expect(schedule.due(at: 1826) == [.pelvic])
    #expect(schedule.due(at: 1830).isEmpty)
    #expect(schedule.deadline(for: .blink) == 3600)
  }

  @Test(arguments: [30.0, 31.0])
  func screenBreaksOnlyMergeWithinThirtySeconds(offset: TimeInterval) {
    var preferences = WellnessPreferences()
    preferences.setEnabled(true, for: .rest)
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    preferences.setEnabled(true, for: .stand)
    preferences.setIntervalMinutes(30, for: .stand)
    schedule.configure(preferences: preferences, enabled: true, at: offset)
    let expected: Set<HealthReminderKind> = offset == 30 ? [.rest, .stand] : [.rest]
    #expect(schedule.due(at: 1800) == expected)
  }

  @Test func blinkSkipsUpcomingScreenBreakWithoutChangingOtherDeadlines() {
    var preferences = WellnessPreferences()
    preferences.setEnabled(true, for: .blink)
    preferences.setIntervalMinutes(30, for: .blink)
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    preferences.setEnabled(true, for: .rest)
    schedule.configure(preferences: preferences, enabled: true, at: 30)
    #expect(schedule.due(at: 1800).isEmpty)
    #expect(schedule.nextReminder()?.deadline == 1830)
    #expect(schedule.due(at: 1830) == [.rest])
  }

  @Test func blinkSkipsJustPresentedScreenBreakAfterThePresentationGap() {
    var preferences = WellnessPreferences()
    preferences.setEnabled(true, for: .rest)
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    preferences.setEnabled(true, for: .blink)
    preferences.setIntervalMinutes(30, for: .blink)
    schedule.configure(preferences: preferences, enabled: true, at: 30)
    #expect(schedule.due(at: 1800) == [.rest])
    #expect(schedule.due(at: 1830).isEmpty)
    #expect(schedule.pending == [.rest])
    #expect(schedule.deadline(for: .blink) == 3630)
  }

  @Test func unansweredWaterReminderCanRecurAndPostponeKeepsOneDeadline() {
    var preferences = WellnessPreferences()
    preferences.setEnabled(true, for: .water)
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    #expect(schedule.due(at: 2400) == [.water])
    #expect(schedule.due(at: 2400).isEmpty)
    #expect(schedule.due(at: 4800) == [.water])
    schedule.postpone(.water, at: 4810)
    #expect(schedule.nextReminder()?.deadline == 5410)
    #expect(schedule.due(at: 5410) == [.water])
  }

  @Test func waterWaitsForAnImminentScreenBreak() {
    var preferences = WellnessPreferences()
    preferences.setEnabled(true, for: .water)
    preferences.setIntervalMinutes(30, for: .water)
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    preferences.setEnabled(true, for: .rest)
    schedule.configure(preferences: preferences, enabled: true, at: 30)
    #expect(schedule.nextReminder()?.deadline == 1830)
    #expect(schedule.due(at: 1800).isEmpty)
    #expect(schedule.due(at: 1830) == [.rest])
    #expect(schedule.due(at: 1842) == [.water])
  }

  @Test func pelvicExerciseUsesTheSameTimingForAllFiveRoundsAndPhaseProgress() throws {
    #expect(PelvicExercise.duration == 48)
    let preparation = try #require(PelvicExercise.step(remaining: 48))
    #expect(preparation.phase == .prepare && preparation.round == nil)
    #expect(preparation.duration == 3 && preparation.secondsRemaining == 3)
    for round in 1...PelvicExercise.rounds {
      let contractionStart = 45 - Double(round - 1) * 9
      let contraction = try #require(PelvicExercise.step(remaining: contractionStart))
      #expect(contraction.phase == .contract && contraction.round == round)
      #expect(contraction.duration == 3 && contraction.secondsRemaining == 3)
      let relaxation = try #require(PelvicExercise.step(remaining: contractionStart - 3))
      #expect(relaxation.phase == .relax && relaxation.round == round)
      #expect(relaxation.duration == 6 && relaxation.secondsRemaining == 6)
    }
    let lastSecond = try #require(PelvicExercise.step(remaining: 1))
    #expect(lastSecond.phase == .relax && lastSecond.round == 5 && lastSecond.secondsRemaining == 1)
    #expect(PelvicExercise.step(remaining: 0) == nil)
  }

  @Test func independentDueEventsMergeAtNearbyBreakAndDoNotRepeat() {
    var preferences = WellnessPreferences()
    preferences.breakEnabled = true
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    #expect(schedule.nextReminder(focusBreakAt: 2100)?.deadline == 2100)
    #expect(schedule.nextReminder(focusBreakAt: 2101)?.deadline == 1800)
    #expect(schedule.due(at: 1800, focusBreakAt: 2100).isEmpty)
    #expect(schedule.due(at: 2100, focusBreakAt: 2100) == [.rest])
    #expect(schedule.due(at: 2200).isEmpty)
    schedule.acknowledge(.rest, at: 2200)
    #expect(schedule.nextReminder()?.deadline == 4000)
  }

  @Test func earlyBreakPostponeAndSuspensionKeepOneDeadline() {
    var preferences = WellnessPreferences()
    preferences.breakEnabled = true
    var schedule = HealthReminderSchedule()
    schedule.configure(preferences: preferences, enabled: true, at: 0)
    #expect(schedule.mergeForBreak(at: 1500) == [.rest])
    schedule.postpone(.rest, at: 1500)
    #expect(schedule.nextReminder()?.deadline == 2100)
    schedule.suspend(at: 1600)
    #expect(schedule.nextReminder()?.deadline == nil)
    schedule.resume(at: 10000)
    #expect(schedule.nextReminder()?.deadline == 10500)
    schedule.configure(preferences: preferences, enabled: false, at: 10000)
    #expect(schedule.nextReminder()?.deadline == nil && schedule.pending.isEmpty)
  }
}
