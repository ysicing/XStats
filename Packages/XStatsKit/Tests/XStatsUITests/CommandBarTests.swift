// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import Testing
@testable import XStatsUI

struct CommandBarTests {
  @MainActor @Test func settingsExposeSyncShortcutAndHelperRoutes() throws {
    #expect(
      PanelTab.settings == [
        .settingsGeneral, .settingsFeatures, .settingsMenuBar, .settingsShortcuts,
        .settingsAutomation, .settingsSync, .settingsNotifications, .settingsAbout,
      ])
    #expect(!PanelTab.settings.contains(.settingsHelper))
    #expect(PanelTab.settings.contains { $0.rawValue == "settingsShortcuts" })
    let search = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    #expect(search.results(for: "快捷键").first?.id == "page.settingsShortcuts")
    #expect(search.results(for: "shortcuts").first?.id == "page.settingsShortcuts")
    #expect(search.results(for: "sync").first?.id == "page.settingsSync")
    #expect(search.results(for: "同步").first?.id == "page.settingsSync")
    #expect(search.results(for: "辅助工具").first?.action == .route(.open(.settingsHelper)))
    #expect(
      AppDeepLink(url: try #require(URL(string: "xstats://open/settings/helper")))
        == .open(.settingsHelper))
    #expect(
      AppDeepLink(url: try #require(URL(string: "xstats://open/settings/shortcuts"))) != nil)
  }

  @MainActor @Test func experimentalFeatureDefaultsOnAndPersistsItsChoice() throws {
    let suite = "XStats.CommandBarTests.feature.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    #expect(settings.commandBarEnabled)
    #expect(HotKeyAction.openCommandBar.isEnabled(in: settings))
    settings.commandBarEnabled = false
    #expect(!AppSettings(defaults: defaults).commandBarEnabled)
    #expect(!HotKeyAction.openCommandBar.isEnabled(in: settings))
    #expect(HotKeyAction.toggleMainWindow.isEnabled(in: settings))
    settings.commandBarEnabled = true
    #expect(AppSettings(defaults: defaults).commandBarEnabled)
  }

  @MainActor @Test func findsWellnessWithoutChangingTheTimerCommand() {
    let search = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    #expect(search.results(for: "护眼").first?.action == .route(.open(.wellness)))
    #expect(search.results(for: "秒表").first?.id == "page.rest")
  }

  @MainActor @Test func backupRestoresDisabledFeatureAndMissingFieldPreservesChoice() throws {
    let suite = "XStats.CommandBarTests.backup.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    let oldDocument = try JSONDecoder().decode(SettingsDocument.self, from: Data("{}".utf8))
    settings.apply(oldDocument)
    #expect(settings.commandBarEnabled)
    settings.commandBarEnabled = false
    let saved = try JSONDecoder().decode(
      SettingsDocument.self, from: JSONEncoder().encode(settings.exportDocument()))
    settings.commandBarEnabled = true
    settings.apply(saved)
    #expect(!settings.commandBarEnabled)
    settings.apply(oldDocument)
    #expect(!settings.commandBarEnabled)
  }

  @MainActor @Test func catalogUsesExistingRoutesAndStableIdentifiers() {
    let commands = AppCommand.catalog(supportsFans: false)
    #expect(Set(commands.map(\.id)).count == commands.count)
    #expect(!commands.contains { $0.action == .route(.open(.thermal)) })
    #expect(!commands.contains { $0.action == .route(.open(.settingsAccount)) })
    #expect(commands.contains { $0.action == .route(.open(.connections)) })
    #expect(commands.contains { $0.action == .route(.speedTest) })
    #expect(commands.contains { $0.action == .route(.egress) })
    #expect(commands.contains { $0.action == .route(.rest(.start)) })
    #expect(commands.contains { $0.action == .route(.rest(.pause)) })
    #expect(commands.contains { $0.action == .checkForUpdates })
    #expect(
      AppCommand.catalog(supportsFans: true).contains {
        $0.action == .route(.open(.thermal))
      })
  }

  @MainActor @Test func offlineTranslationIsSearchableOnSupportedSystems() {
    let commands = AppCommand.catalog(supportsFans: false)
    let search = CommandBarSearch(commands: commands)
    let results = search.results(for: "translate")
    if #available(macOS 15.0, *) {
      #expect(results.first?.action == .offlineTranslation)
    } else {
      #expect(!commands.contains { $0.action == .offlineTranslation })
    }
  }

  @MainActor @Test func hostsVisibilityFollowsCatalogWithSavedUsage() {
    let favorites = ["hosts.add", "hosts.ping"]
    let recent = ["hosts.switch", "hosts.manage"]
    let disabled = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    let visible = disabled.results(for: "", favorites: favorites, recent: recent)
    #expect(!visible.contains { $0.id.hasPrefix("hosts.") })
    for query in ["hosts", "ping", "ping api.example.test"] {
      #expect(disabled.results(for: query, favorites: favorites, recent: recent).isEmpty)
    }

    let enabled = CommandBarSearch(
      commands: AppCommand.catalog(supportsFans: false, hostsEnabled: true))
    let restored = enabled.results(for: "", favorites: favorites, recent: recent)
    #expect(Array(restored.prefix(4).map(\.id)) == favorites + recent)
    #expect(enabled.results(for: "ping").first?.action == .hosts(.ping(nil)))
    #expect(
      enabled.results(for: "ping api.example.test").first?.action
        == .hosts(.ping("api.example.test")))
  }

  @MainActor @Test func imageUploadCommandsFollowFeatureSwitchAndUseExistingShortcuts() {
    let commandIDs = ["imageUpload.open", "imageUpload.clipboard"]
    let disabled = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    for query in ["", "图片上传", "上传剪贴板图片", "upload"] {
      let results = disabled.results(for: query, favorites: commandIDs, recent: commandIDs)
      #expect(!results.contains { commandIDs.contains($0.id) })
    }

    let enabled = CommandBarSearch(
      commands: AppCommand.catalog(supportsFans: false, imageUploadEnabled: true))
    for query in ["图片上传", "image upload"] {
      #expect(
        enabled.results(for: query).contains {
          $0.id == "imageUpload.open" && $0.action == .hotKey(.openImageUpload)
        })
    }
    for query in ["上传剪贴板图片", "clipboard", "图床"] {
      #expect(
        enabled.results(for: query).contains {
          $0.id == "imageUpload.clipboard" && $0.action == .hotKey(.uploadClipboardImage)
        })
    }
  }

  @MainActor @Test(arguments: [false, true])
  func launchpadInheritsLegacyChoiceOnlyOnce(legacyEnabled: Bool) throws {
    let suite = "XStats.CommandBarTests.migration.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(legacyEnabled, forKey: "commandBarEnabled")
    let settings = AppSettings(defaults: defaults)
    #expect(settings.launchpadEnabled == legacyEnabled)
    settings.commandBarEnabled = !legacyEnabled
    let restored = AppSettings(defaults: defaults)
    #expect(restored.commandBarEnabled == !legacyEnabled)
    #expect(restored.launchpadEnabled == legacyEnabled)
    restored.launchpadEnabled = !legacyEnabled
    #expect(AppSettings(defaults: defaults).launchpadEnabled == !legacyEnabled)
  }

  @MainActor @Test(arguments: [false, true], [false, true])
  func launcherChoicesPersistAndRestoreIndependently(
    commandBarEnabled: Bool, launchpadEnabled: Bool
  ) throws {
    let suite = "XStats.CommandBarTests.independent.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    #expect(settings.launchpadEnabled)
    settings.commandBarEnabled = commandBarEnabled
    settings.launchpadEnabled = launchpadEnabled
    let restored = AppSettings(defaults: defaults)
    #expect(restored.commandBarEnabled == commandBarEnabled)
    #expect(restored.launchpadEnabled == launchpadEnabled)
    #expect(HotKeyAction.openCommandBar.isEnabled(in: restored) == commandBarEnabled)
    let saved = try JSONDecoder().decode(
      SettingsDocument.self, from: JSONEncoder().encode(settings.exportDocument()))
    settings.commandBarEnabled = !commandBarEnabled
    settings.launchpadEnabled = !launchpadEnabled
    settings.apply(saved)
    #expect(settings.commandBarEnabled == commandBarEnabled)
    #expect(settings.launchpadEnabled == launchpadEnabled)
    let legacy = try JSONDecoder().decode(
      SettingsDocument.self,
      from: Data("{\"commandBarEnabled\":\(!commandBarEnabled)}".utf8))
    settings.apply(legacy)
    #expect(settings.commandBarEnabled == !commandBarEnabled)
    #expect(settings.launchpadEnabled == launchpadEnabled)
  }

  @MainActor @Test(arguments: [false, true])
  func catalogRespectsIndependentLaunchpadChoice(enabled: Bool) {
    let commands = AppCommand.catalog(supportsFans: false, launchpadEnabled: enabled)
    #expect(
      commands.contains { $0.action == .launchpad }
        == (enabled && LaunchpadAvailability.isSupported))
    #expect(commands.contains { $0.action == .completeQuery("open ") })
  }

  @MainActor @Test(arguments: ["网络", " NETWORK ", "network", "网 络"])
  func searchesChineseAndEnglishAliases(query: String) {
    let search = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    #expect(search.results(for: query).contains { $0.action == .route(.open(.network)) })
  }

  @Test func rankingPrefersTitleAndSupportsAccentsAndFullWidthInput() {
    let commands = [
      AppCommand(
        id: "connections", title: "Connexions", symbol: "network",
        keywords: "réseau network", action: .route(.open(.connections))),
      AppCommand(
        id: "network", title: "Réseau", symbol: "network",
        keywords: "network", action: .route(.open(.network))),
    ]
    let search = CommandBarSearch(commands: commands)
    #expect(search.results(for: "reseau").first?.id == "network")
    #expect(search.results(for: "ＮＥＴＷＯＲＫ").map(\.id) == commands.map(\.id))
    #expect(search.results(for: "network reseau").count == 2)
    #expect(search.results(for: " \n ").map(\.id) == commands.map(\.id))
    #expect(search.results(for: "not-a-command").isEmpty)
    #expect(search.results(for: String(repeating: "x", count: 10_000)).isEmpty)
    #expect(search.results(for: "e" + String(repeating: "\u{301}", count: 10_000)).isEmpty)
  }

  @MainActor @Test(arguments: ["wangluo", "wl", "WANG LUO", "ｗｌ", "network wl"])
  func searchesPinyinFromChineseAliases(query: String) {
    let search = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    #expect(search.results(for: query).contains { $0.action == .route(.open(.network)) })
    #expect(search.results(for: "ruanjianbao").contains { $0.action == .findPackage("") })
    #expect(search.results(for: "rjb").contains { $0.action == .findPackage("") })
  }

  @Test func pinyinRanksAfterLiteralMatchesWithoutChangingEmptyQueryOrder() {
    let commands = [
      AppCommand(
        id: "chinese", title: "Network", symbol: "network", keywords: "网络",
        action: .route(.open(.network))),
      AppCommand(
        id: "literal", title: "WL", symbol: "network", keywords: "",
        action: .route(.open(.network))),
    ]
    let search = CommandBarSearch(commands: commands)
    #expect(search.results(for: "wl").map(\.id) == ["literal", "chinese"])
    #expect(search.results(for: "").map(\.id) == commands.map(\.id))
    #expect(search.results(for: "wl missing").isEmpty)
  }

  private var frenchPingSearch: CommandBarSearch {
    let ping = AppCommand(
      id: "hosts.ping", title: L10n.translate("快速 Ping", language: .french),
      symbol: "waveform.path.ecg", keywords: "ping", action: .hosts(.ping(nil)))
    return CommandBarSearch(commands: [ping])
  }

  @Test func frenchPingTitleOpensTheWindowWithoutStartingALookup() {
    let search = frenchPingSearch
    for query in ["Ping rapide", " ping RAPIDE "] {
      #expect(search.results(for: query).map(\.action) == [.hosts(.ping(nil))])
    }
  }

  @Test(arguments: ["Café.Example.", "Cafe\u{301}.Ｅxample", "rápide", "FE80::1%en0"])
  func pingPreservesTheTargetInTheActionAndTitle(target: String) throws {
    let results = frenchPingSearch.results(for: " ＰＩＮＧ\t\(target) ")
    let command = try #require(results.first)
    guard case .hosts(.ping(let argument?)) = command.action else {
      Issue.record("Expected a Ping command with a target")
      return
    }
    #expect(argument.utf8.elementsEqual(target.utf8))
    #expect(command.title.utf8.elementsEqual("Ping \(target)".utf8))
  }

  @MainActor @Test func parameterQueriesProduceOnlyNavigationActions() {
    let search = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    for query in ["port 3000", " PORT \t003000 ", "ｐｏｒｔ　３０００"] {
      #expect(search.results(for: query).map(\.action) == [.findPort(3000)])
    }
    #expect(search.results(for: "port 1").first?.action == .findPort(1))
    #expect(search.results(for: "port 65535").first?.action == .findPort(65535))
    #expect(search.results(for: "port").first?.action == .route(.open(.ports)))
    #expect(search.results(for: "brew").first?.action == .findPackage(""))
    for name in ["buildkit", "openssl@3", "user/tap/tool", "7zip", "libstdc++", "tool_name"] {
      #expect(search.results(for: "brew \(name)").map(\.action) == [.findPackage(name)])
    }
    #expect(search.results(for: "dns").map(\.action) == [.dnsBenchmark])
    #expect(search.results(for: "dns 测试").contains { $0.action == .dnsBenchmark })
  }

  @MainActor
  @Test(arguments: [
    "port 0", "port 65536", "port -1", "port +80", "port 1.5", "port 3000 extra",
    "port 3 000", "port 3000;kill", "port $PORT", "port example.com",
    "brew -v", "brew $(whoami)", "brew git;open", "brew git && reboot", "brew git extra",
  ])
  func invalidParametersDoNotOfferAnExecutableResult(query: String) {
    let search = CommandBarSearch(commands: AppCommand.catalog(supportsFans: false))
    #expect(search.results(for: query).isEmpty)
  }

  @Test func queryDoesNotInventCommandsOutsideTheProvidedCatalog() {
    let search = CommandBarSearch(commands: [])
    for query in ["port 3000", "brew git", "dns"] {
      #expect(search.results(for: query).isEmpty)
    }
  }

  @MainActor @Test func commandHotKeyIsOptInAndPreservesExistingCarbonIDs() throws {
    let suite = "XStats.CommandBarTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    #expect(settings.hotKeys[.openCommandBar] == nil)
    #expect(HotKeyAction.sleepDisplay.carbonID == 11)
    #expect(HotKeyAction.openCommandBar.carbonID == 12)
    settings.hotKeys[.openCommandBar] = HotKey(
      keyCode: 40, modifiers: [.command, .option], key: "k")
    #expect(
      AppSettings(defaults: defaults).hotKeys[.openCommandBar] == settings.hotKeys[.openCommandBar])
    let backup = settings.exportDocument()
    settings.hotKeys = [:]
    settings.apply(backup)
    #expect(settings.hotKeys[.openCommandBar] != nil)
  }
}
