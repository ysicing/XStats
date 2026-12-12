// SPDX-License-Identifier: AGPL-3.0-or-later

import Foundation
import Metrics
import Testing
import UserNotifications
@testable import XStatsUI

@MainActor
struct AutomationSettingsTests {
  @Test func pageAndAliases() throws {
    let tab = PanelTab.settingsAutomation
    #expect(tab.isSettings && !tab.title.isEmpty && !tab.symbol.isEmpty)
    let url = try #require(URL(string: "xstats://open/settings/automation"))
    #expect(AppDeepLink(url: url) == .open(tab))
    let commands = AppCommand.catalog(supportsFans: false)
    let command = try #require(commands.first { $0.action == .route(.open(tab)) })
    #expect(command.keywords.contains("automation 自动化 触发器"))
  }

  @Test func notificationUsesExistingRouteAndAuthorization() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var requests: [UNNotificationRequest] = []
    for permission in [AlertController.Authorization.allowed, .denied, .unknown] {
      let alerts = AlertController(
        settings: AppSettings(defaults: defaults), defaults: defaults,
        authorization: permission, submitNotification: { requests.append($0) })
      alerts.notifyAutomation(id: UUID(), title: "Title", body: String(repeating: "x", count: 201))
    }
    #expect(requests.count == 1)
    let content = try #require(requests.first?.content)
    #expect(content.userInfo["tab"] as? String == PanelTab.settingsAutomation.rawValue)
    #expect(content.body.count == 200)
  }

  @Test func demandFollowsEnabledRulesAndModules() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.enabledMonitoringModules = []
    settings.historyEnabled = false
    settings.menuBarItems = []
    let model = AppModel(settings: settings, historyURL: nil, networkCacheDefaults: defaults)
    let automation = model.automation
    automation.start { _ in Issue.record("Unexpected action") }
    defer { automation.stop() }
    #expect(!model.demand.battery && !model.demand.wifiSSID)
    for condition in [
      AutomationRule.Condition.cpuThreshold(.above, percent: 80), .wifiSSID("Office"),
      .powerPlugged(true),
    ] {
      #expect(automation.store.save(AutomationRule(name: "test", condition: condition)))
    }
    #expect(!model.demand.cpu && !model.demand.network && !model.demand.wifiSSID)
    #expect(model.demand.battery)
    settings.enabledMonitoringModules = [.cpu, .network]
    #expect(model.demand.cpu && model.demand.network && model.demand.wifiSSID)
    for var rule in automation.store.rules {
      rule.isEnabled = false
      #expect(automation.store.save(rule))
    }
    #expect(
      !model.demand.cpu && !model.demand.network && !model.demand.wifiSSID && !model.demand.battery)
  }
}
