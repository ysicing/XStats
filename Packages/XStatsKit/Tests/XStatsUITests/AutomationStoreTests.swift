// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Testing
@testable import XStatsUI

@MainActor
struct AutomationStoreTests {
  @Test func roundTripPreservesCooldownAcrossAnOpenEditor() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = AutomationStore(defaults: defaults)
    var rule = AutomationRule(
      name: "old", condition: .wifiSSID("Office"), action: .activateHosts(UUID()))
    #expect(store.save(rule))
    let data = try #require(defaults.data(forKey: "automation.rules.v1"))
    store.test(rule)
    #expect(defaults.data(forKey: AutomationStore.key) == data)
    let now = Date(timeIntervalSince1970: 1000)
    store.record([rule], at: now)
    rule.name = "new"
    #expect(store.save(rule))
    rule.lastFiredAt = now
    #expect(AutomationStore(defaults: defaults).rules == [rule])
    let document = try JSONEncoder().encode(AppSettings(defaults: defaults).exportDocument())
    #expect(!String(decoding: document, as: UTF8.self).contains("Office"))
  }

  @Test func invalidDocumentsAreNotExecutedOrOverwritten() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let rule = AutomationRule(name: "valid")
    let encoded = String(decoding: try JSONEncoder().encode(rule), as: UTF8.self)
    for json in [
      "{", "{\"version\":2,\"rules\":[\(encoded)]}",
      "{\"version\":1,\"rules\":[\(encoded),\(encoded)]}",
      "{\"version\":1,\"rules\":[\(encoded.replacingOccurrences(of: "overview", with: "unknown"))]}",
    ] {
      let data = Data(json.utf8)
      defaults.set(data, forKey: AutomationStore.key)
      #expect(AutomationStore(defaults: defaults).rules.isEmpty)
      #expect(defaults.data(forKey: AutomationStore.key) == data)
    }
  }

  @Test func limitsRejectWithoutTruncating() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = AutomationStore(defaults: defaults)
    for index in 1...20 {
      #expect(
        store.save(
          AutomationRule(name: "\(index)", debounceSeconds: 600, minimumIntervalSeconds: 86400)))
    }
    #expect(!store.save(AutomationRule(name: "extra")))
    #expect(AutomationStore(defaults: defaults).rules.count == 20)
    store.delete(store.rules[0].id)
    #expect(AutomationStore(defaults: defaults).rules.count == 19)
  }

  @Test func invalidParameters() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = AutomationStore(defaults: defaults)
    let invalid = [
      AutomationRule(name: "  "), AutomationRule(name: String(repeating: "x", count: 41)),
      AutomationRule(name: "x", condition: .cpuThreshold(.above, percent: 4)),
      AutomationRule(name: "x", condition: .cpuThreshold(.below, percent: 101)),
      AutomationRule(name: "x", condition: .wifiSSID(" ")),
      AutomationRule(name: "x", condition: .dailyTime(hour: 24, minute: 0, weekday: nil)),
      AutomationRule(name: "x", condition: .dailyTime(hour: 1, minute: 60, weekday: 1)),
      AutomationRule(name: "x", condition: .dailyTime(hour: 1, minute: 12, weekday: 8)),
      AutomationRule(name: "x", action: .keepAwakeFor(minutes: 30)),
      AutomationRule(name: "x", action: .openPage("https://example.com")),
      AutomationRule(
        name: "x", action: .notify(title: "test", body: String(repeating: "x", count: 201))),
      AutomationRule(name: "x", debounceSeconds: 9),
      AutomationRule(name: "x", debounceSeconds: 601),
      AutomationRule(name: "x", minimumIntervalSeconds: 59),
      AutomationRule(name: "x", minimumIntervalSeconds: 86401),
    ]
    for rule in invalid { #expect(!store.save(rule)) }
    #expect(defaults.object(forKey: AutomationStore.key) == nil)
  }
}
