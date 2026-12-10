// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import AppKit
import Testing
@testable import XStatsUI

struct DeepLinkTests {
  @MainActor @Test func repeatedCalendarOpensKeepTheSamePanelVisible() throws {
    _ = NSApplication.shared
    let suite = "XStats.DeepLinkCalendarTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.calendarEnabled = true
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    let controller = CalendarMenuBarController(model: model)
    defer { controller.dismiss() }
    #expect(controller.present())
    #expect(controller.present())
  }

  @MainActor @Test func explicitRestCommandsAreIdempotentAndKeepPausedProgress() throws {
    let suite = "XStats.DeepLinkRestTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.restEnabled = true
    settings.restMode = .single
    var now: UInt64 = 0
    let rest = RestController(
      settings: settings, localDefaults: defaults, sharedDefaults: nil, clock: { now })
    defer { rest.stop() }
    rest.setRunning(true)
    #expect(rest.isRunning)
    now = 10_000_000_000
    rest.setRunning(true)
    #expect(rest.isRunning)
    #expect(rest.secondsRemaining == Double(settings.restWorkMinutes * 60 - 10))
    rest.setRunning(false)
    let remaining = rest.secondsRemaining
    now = 20_000_000_000
    rest.setRunning(false)
    #expect(!rest.isRunning)
    #expect(rest.secondsRemaining == remaining)
    rest.setRunning(true)
    #expect(rest.isRunning)
    #expect(rest.secondsRemaining == remaining)
  }

  @Test func everyPublishedPageAndPanelHasAStableRoute() throws {
    for (path, page) in AppDeepLink.pages {
      #expect(AppDeepLink(url: try #require(URL(string: "xstats://open/\(path)"))) == .open(page))
    }
    for (path, item) in AppDeepLink.panels {
      #expect(AppDeepLink(url: try #require(URL(string: "xstats://panel/\(path)"))) == .panel(item))
    }
    #expect(
      AppDeepLink(
        url: try #require(URL(string: "xstats://open/" + String(repeating: "a", count: 2048))))
        == nil)
  }

  @Test(arguments: [
    ("xstats://open", AppDeepLink.open(nil)),
    ("xstats://open/audio", .open(.audio)),
    ("xstats://open/ai-usage", .open(.aiUsage)),
    ("xstats://open/rest", .open(.rest)),
    ("xstats://open/wellness", .open(.wellness)),
    ("xstats://open/settings/menu-bar", .open(.settingsMenuBar)),
    ("xstats://open/settings/features", .open(.settingsFeatures)),
    ("xstats://panel/cpu", .panel(.cpu)),
    ("xstats://panel/overview", .panel(nil)),
    ("xstats://open/calendar", .calendar),
    ("xstats://open/speed-test", .speedTest),
    ("xstats://open/egress", .egress),
    ("xstats://rest/start", .rest(.start)),
    ("xstats://rest/pause", .rest(.pause)),
    ("xstats://rest/reset", .rest(.reset)),
    ("xstats://keep-awake/stop", .keepAwake(.stop)),
  ])
  func parsesKnownRoutes(_ example: (String, AppDeepLink)) throws {
    #expect(AppDeepLink(url: try #require(URL(string: example.0))) == example.1)
  }

  @Test(arguments: [
    "https://open/audio", "xstats://unknown/audio", "xstats://open/unknown",
    "xstats://open/audio?enabled=true",
    "xstats://open/audio#fragment", "xstats://user@open/audio", "xstats://open:123/audio",
    "xstats://open//audio",
    "xstats://open/%61udio", "xstats://open/settings/account", "xstats://action/uninstall",
    "xstats://rest/unknown",
    "xstats://keep-awake/lid-closed", "xstats://panel/audio/extra",
  ])
  func rejectsUnknownOrAmbiguousRoutes(_ text: String) throws {
    #expect(AppDeepLink(url: try #require(URL(string: text))) == nil)
  }

  @MainActor @Test func disabledPagesRouteToSettingsWithoutEnablingFeatures() throws {
    let suite = "XStats.DeepLinkTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.audioEnabled = false
    settings.restEnabled = false
    settings.processesEnabled = false
    settings.aiUsageEnabled = false
    settings.cleanerEnabled = false
    for page: PanelTab in [.audio, .rest, .wellness, .processes, .aiUsage, .cleaner] {
      #expect(AppDeepLink.page(page, settings: settings) == .settingsFeatures)
    }
    let model = AppModel(settings: settings, historyURL: nil, networkCacheDefaults: defaults)
    var destination: PanelTab?
    model.openMainWindow = { destination = $0 }
    for page: PanelTab in [.rest, .wellness] {
      model.featureSettingsTab = .basic
      AppDeepLink.openPage(page, in: model)
      #expect(destination == .settingsFeatures && model.featureSettingsTab == .optional)
    }
    #expect(!settings.audioEnabled && !settings.restEnabled && !settings.processesEnabled)
    #expect(!settings.aiUsageEnabled && !settings.cleanerEnabled)
  }

  @MainActor @Test(arguments: [PanelTab.rest, .wellness])
  func oneEnabledFeatureKeepsOnlyItsOwnPageAvailable(_ tab: PanelTab) throws {
    let suite = "XStats.TimerPageTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.restEnabled = tab == .rest
    settings.wellnessEnabled = tab == .wellness
    let disabledTab: PanelTab = tab == .rest ? .wellness : .rest
    #expect(settings.timerAndBreaksDestination == tab)
    #expect(!settings.showsCombinedTimerAndBreaks)
    settings.panelTab = tab
    #expect(AppSettings(defaults: defaults).panelTab == tab)
    #expect(AppDeepLink.page(tab, settings: settings) == tab)
    #expect(AppDeepLink.page(disabledTab, settings: settings) == .settingsFeatures)

    settings.panelTab = disabledTab
    #expect(settings.panelTab == .settingsFeatures)
    defaults.set(disabledTab.rawValue, forKey: "panelTab")
    #expect(AppSettings(defaults: defaults).panelTab == .settingsFeatures)

    settings.panelTab = tab
    if tab == .rest {
      settings.restEnabled = false
    } else {
      settings.wellnessEnabled = false
    }
    #expect(settings.panelTab == .settingsFeatures)
    #expect(settings.timerAndBreaksDestination == nil)
  }

  @MainActor @Test func combinedTimerAndBreaksKeepsTheLastPageAndSeparateLinks() throws {
    let suite = "XStats.TimerAndBreaksNavigationTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.restEnabled = true
    settings.wellnessEnabled = true
    #expect(settings.showsCombinedTimerAndBreaks)
    #expect(settings.timerAndBreaksDestination == .rest)

    for page: PanelTab in [.rest, .wellness] {
      #expect(AppDeepLink.page(page, settings: settings) == page)
      settings.panelTab = page
      #expect(settings.panelTab.sidebarTab == .rest)
    }
    settings.panelTab = .overview
    #expect(settings.timerAndBreaksDestination == .wellness)
    #expect(AppSettings(defaults: defaults).timerAndBreaksDestination == .wellness)
  }

  @MainActor @Test(arguments: [PanelTab.rest, .wellness])
  func disablingTheCurrentPageSelectsTheOtherEnabledPage(_ page: PanelTab) throws {
    let suite = "XStats.TimerAndBreaksFallbackTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.restEnabled = true
    settings.wellnessEnabled = true
    settings.panelTab = page

    if page == .rest {
      settings.restEnabled = false
    } else {
      settings.wellnessEnabled = false
    }
    let remaining: PanelTab = page == .rest ? .wellness : .rest
    #expect(settings.panelTab == remaining)
    #expect(settings.timerAndBreaksDestination == remaining)
    #expect(settings.panelTab.sidebarTab == .rest)
  }
}
