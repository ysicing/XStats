// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor
struct AgentDataFeatureTests {
  @Test func backupWithRetiredAgentDataSettingStillRestoresCleanerPreference() throws {
    let suite = "AgentDataFeatureTests.backup.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.cleanerEnabled = true
    let oldDocument = try JSONDecoder().decode(
      SettingsDocument.self, from: Data(#"{"agentDataEnabled":true,"cleanerEnabled":false}"#.utf8))
    settings.apply(oldDocument)
    #expect(!settings.cleanerEnabled)
    let exported = try JSONEncoder().encode(settings.exportDocument())
    let fields = try #require(JSONSerialization.jsonObject(with: exported) as? [String: Any])
    #expect(fields["agentDataEnabled"] == nil)
  }
}
