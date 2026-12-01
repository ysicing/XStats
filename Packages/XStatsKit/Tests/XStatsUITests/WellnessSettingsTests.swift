// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor struct WellnessSettingsTests {
  @Test func featureAndMenuBarChoicesPersistIndependentlyInDefaultsAndBackup() throws {
    let name = "WellnessFeatureSettingsTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    #expect(!settings.restEnabled && !settings.wellnessEnabled)
    #expect(settings.showsTimerInMenuBar && !settings.showsWellnessInMenuBar)

    settings.wellnessEnabled = true
    settings.showsTimerInMenuBar = false
    settings.showsWellnessInMenuBar = true
    let reopened = AppSettings(defaults: defaults)
    #expect(!reopened.restEnabled && reopened.wellnessEnabled)
    #expect(!reopened.showsTimerInMenuBar && reopened.showsWellnessInMenuBar)

    let data = try JSONEncoder().encode(settings.exportDocument())
    let document = try JSONDecoder().decode(SettingsDocument.self, from: data)
    reopened.restEnabled = true
    reopened.wellnessEnabled = false
    reopened.showsTimerInMenuBar = true
    reopened.showsWellnessInMenuBar = false
    reopened.apply(document)
    #expect(!reopened.restEnabled && reopened.wellnessEnabled)
    #expect(!reopened.showsTimerInMenuBar && reopened.showsWellnessInMenuBar)
  }

  @Test func publishedEyeRestOptInIsReadOnlyUntilTheIndependentSwitchExists() throws {
    let name = "WellnessEnabledUpgradeTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(true, forKey: "restEnabled")
    defaults.set(
      Data(#"{"breakEnabled":true,"breakIntervalMinutes":45}"#.utf8),
      forKey: "wellnessPreferences")
    let settings = AppSettings(defaults: defaults)
    #expect(settings.restEnabled && settings.wellnessEnabled)
    settings.wellnessEnabled = false
    let reopened = AppSettings(defaults: defaults)
    #expect(reopened.restEnabled && !reopened.wellnessEnabled)
    #expect(reopened.wellnessPreferences.breakEnabled)
  }

  @Test func importingPublishedBackupRestoresEnabledEyeReminders() throws {
    let name = "WellnessBackupUpgradeTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    let data = Data(
      #"{"schema":1,"restEnabled":true,"wellnessPreferences":{"breakEnabled":true,"breakIntervalMinutes":45}}"#
        .utf8)
    var document = try JSONDecoder().decode(SettingsDocument.self, from: data)
    settings.apply(document)
    #expect(settings.restEnabled && settings.wellnessEnabled)
    #expect(settings.wellnessPreferences.breakIntervalMinutes == 45)

    document.wellnessEnabled = false
    settings.apply(document)
    #expect(settings.restEnabled && !settings.wellnessEnabled)
  }

  @Test func legacyPreferencesKeepEyeRestAndDropRemovedFeaturesFromBackups() throws {
    let name = "WellnessSettingsTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(
      Data(
        #"{"breakEnabled":true,"breakIntervalMinutes":45,"breakSeconds":120,"waterEnabled":true,"waterIntervalMinutes":60,"breathingMinutes":3,"breathingPattern":"gentle","waterGoal":8}"#
          .utf8), forKey: "wellnessPreferences")
    let settings = AppSettings(defaults: defaults)
    #expect(settings.wellnessPreferences.breakEnabled)
    #expect(settings.wellnessPreferences.background == .solid)
    #expect(settings.wellnessPreferences.reminderDisplay == .center)
    #expect(settings.wellnessPreferences.reminderCompanion == .handDrawn)
    #expect(settings.wellnessPreferences.entranceMotion == .rotation)
    #expect(settings.wellnessPreferences.blinkMotion == .rotation)
    #expect(
      settings.wellnessPreferences.breakIntervalMinutes == 45
        && settings.wellnessPreferences.breakSeconds == 120)
    let data = try JSONEncoder().encode(settings.exportDocument())
    let document = try JSONDecoder().decode(SettingsDocument.self, from: data)
    #expect(document.wellnessPreferences == settings.wellnessPreferences)
    #expect(!String(decoding: data, as: UTF8.self).contains("waterEnabled"))
    settings.apply(try JSONDecoder().decode(SettingsDocument.self, from: Data("{}".utf8)))
    #expect(settings.wellnessPreferences.breakEnabled)
    var invalid = SettingsDocument()
    var preferences = WellnessPreferences()
    preferences.breakSeconds = -1
    invalid.wellnessPreferences = preferences
    settings.apply(invalid)
    #expect(settings.wellnessPreferences.breakSeconds == 60)
  }

  @Test(arguments: WellnessBackground.allCases)
  func backgroundSurvivesPreferencesAndBackup(_ background: WellnessBackground) throws {
    let name = "WellnessBackgroundSettingsTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    settings.wellnessPreferences.background = background
    #expect(AppSettings(defaults: defaults).wellnessPreferences.background == background)

    let encoded = try JSONEncoder().encode(settings.exportDocument())
    let document = try JSONDecoder().decode(SettingsDocument.self, from: encoded)
    #expect(document.wellnessPreferences?.background == background)
    settings.wellnessPreferences.background = background == .solid ? .rotation : .solid
    settings.apply(document)
    #expect(settings.wellnessPreferences.background == background)
  }

  @Test func unknownAppearanceFallsBackWithoutDiscardingRestPreferences() throws {
    let data = Data(
      #"{"background":"future","reminderDisplay":"unknown","breakEnabled":true,"breakSeconds":30}"#
        .utf8)
    let preferences = try JSONDecoder().decode(WellnessPreferences.self, from: data)
    #expect(preferences.background == .solid)
    #expect(preferences.reminderDisplay == .center)
    #expect(preferences.breakEnabled && preferences.breakSeconds == 30)
  }

  @Test(arguments: WellnessReminderCompanion.allCases)
  func reminderAppearanceSurvivesPreferencesAndBackup(_ companion: WellnessReminderCompanion)
    throws
  {
    let name = "WellnessReminderAppearanceTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let settings = AppSettings(defaults: defaults)
    #expect(settings.wellnessPreferences.reminderDisplay == .center)
    settings.wellnessPreferences.reminderDisplay = .edge
    settings.wellnessPreferences.reminderCompanion = companion
    settings.wellnessPreferences.entranceMotion = .hop
    settings.wellnessPreferences.blinkMotion = .sway
    let expected = settings.wellnessPreferences
    #expect(AppSettings(defaults: defaults).wellnessPreferences == expected)

    let data = try JSONEncoder().encode(settings.exportDocument())
    let document = try JSONDecoder().decode(SettingsDocument.self, from: data)
    settings.wellnessPreferences = WellnessPreferences()
    settings.apply(document)
    #expect(settings.wellnessPreferences == expected)
  }
}
