// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor
struct SettingsDocumentCompatibilityTests {
  @Test func documentRoundTripsAndRetainsValidationOnApply() throws {
    let suite = "SettingsDocumentCompatibilityTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    var document = settings.exportDocument()
    document.refreshSeconds = 7
    let decoded = try JSONDecoder().decode(
      SettingsDocument.self, from: JSONEncoder().encode(document))
    settings.apply(decoded)
    #expect(settings.refreshSeconds == 2)
    #expect(decoded == document)
  }

  @Test func removedFeaturePreferencesDoNotBlockDocumentApply() throws {
    let suite = "SettingsDocumentCompatibilityTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let legacyPreferences = Data(#"{"enabled":true,"scene":1,"display":"old-display"}"#.utf8)
    defaults.set(legacyPreferences, forKey: "islandPreferences")
    let settings = AppSettings(defaults: defaults)
    let data = Data(
      #"{"schema":1,"refreshSeconds":5,"restEnabled":true,"islandPreferences":{"enabled":true,"scene":1}}"#
        .utf8)
    let document = try JSONDecoder().decode(SettingsDocument.self, from: data)
    settings.apply(document)
    #expect(settings.refreshSeconds == 5)
    #expect(settings.restEnabled)
    let restored = AppSettings(defaults: defaults)
    #expect(restored.refreshSeconds == 5)
    #expect(restored.restEnabled)
    let exported = try #require(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(restored.exportDocument()))
        as? [String: Any])
    #expect(exported["islandPreferences"] == nil)
  }
}
