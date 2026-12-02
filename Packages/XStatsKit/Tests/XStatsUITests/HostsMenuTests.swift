// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Observation
import Testing
@testable import HelperShared
@testable import XStatsUI

@MainActor
struct HostsMenuTests {
  @Test(arguments: [MenuBarLayout.separate, .combined])
  func hostsPlacementSurvivesRelaunchWithoutEnablingMonitoring(layout: MenuBarLayout) throws {
    let suite = "HostsMenuPlacement.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    #expect(settings.hostsDefaults === defaults)
    #expect(!settings.menuBarItems.contains(.hosts))
    #expect(!settings.combinedOverviewItems.contains(.hosts))

    settings.menuBarLayout = layout
    settings.menuBarItems = []
    settings.setModuleEnabled(.network, false)
    settings.audioEnabled = false
    let modules = settings.enabledMonitoringModules
    settings.setEnabled(.hosts, true)
    #expect(settings.orderedMenuBarItems == [.hosts])
    if layout == .combined {
      settings.customMenuBarPlacementEnabled = true
      settings.setOverviewEnabled(.hosts, false)
      #expect(settings.orderedOverviewItems.isEmpty)
    }
    let restored = AppSettings(defaults: defaults)
    #expect(restored.orderedMenuBarItems == [.hosts])
    #expect(restored.orderedOverviewItems == settings.orderedOverviewItems)
    #expect(restored.enabledMonitoringModules == modules)
    #expect(!restored.audioEnabled)
    if layout == .combined {
      restored.setOverviewEnabled(.hosts, true)
      restored.setEnabled(.hosts, false)
      #expect(restored.orderedMenuBarItems.isEmpty)
      #expect(restored.orderedOverviewItems == [.hosts])
      #expect(restored.enabledMonitoringModules == modules)
    }
  }

  @Test(arguments: [MenuBarLayout.separate, .combined])
  func openingHostsKeepsBackgroundSamplingInterval(layout: MenuBarLayout) throws {
    let suite = "HostsMenuDemand.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.menuBarLayout = layout
    settings.menuBarItems = [.hosts]
    settings.historyEnabled = false
    settings.enabledAlerts = []
    settings.refreshSeconds = 5
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    let idle = model.demand
    #expect(!idle.network && idle.interval == .seconds(5))
    if layout == .combined {
      model.isCombinedPopoverOpen = true
      #expect(model.demand == idle)
      model.combinedPopoverTab = .hosts
    } else {
      model.openPopover = .hosts
    }
    #expect(model.demand == idle)
    #expect(!model.isNetworkDetailVisible)
  }

  @Test func activeProfileRenameInvalidatesReadingAndPreservesFullTooltip() async throws {
    let suite = "HostsMenuReading.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var file: [UInt8] = []
    let hosts = HostsController(
      defaults: defaults, readSystem: { String(decoding: file, as: UTF8.self) },
      replace: { file = try HostsFile.replacing(in: file, expected: $0, with: $1) })
    let model = AppModel(
      settings: AppSettings(defaults: defaults), historyURL: nil,
      magpieClient: UnavailableMagpieClient(), networkCacheDefaults: defaults, fanControl: nil,
      hostsController: hosts)
    let unverifiedTitle = hosts.menuSelectionTitle
    #expect(hosts.verifiedMenuSelection == nil)
    hosts.createProfile(name: "Dev")
    let id = try #require(hosts.profiles.first?.id)
    await hosts.activate(.profile(id))
    #expect(hosts.verifiedMenuSelection == .profile(id))
    let before = MenuBarReading(model: model, items: [.hosts])
    #expect(before.hostsTitle == "Dev")
    let name = String(repeating: "环境", count: 32)
    await confirmation("活动环境更名触发菜单读数变化") { changed in
      withObservationTracking {
        _ = MenuBarReading(model: model, items: [.hosts])
      } onChange: {
        changed()
      }
      model.hosts.renameProfile(id, to: name)
    }
    let after = MenuBarReading(model: model, items: [.hosts])
    #expect(OverviewReading(item: .hosts, model: model).value == name)
    #expect(after.tooltip(items: [.hosts], fahrenheit: false).contains(name))
    #expect(!after.hasSameImage(as: before, item: .hosts, style: .inline))
    let rendering = MenuBarRenderer.render(
      reading: after, items: [.hosts, .cpu], style: { _ in .inline }, networkStyle: .dots,
      colorizeHighLoad: false, fahrenheit: false)
    let frame = try #require(rendering.itemFrames[.hosts])
    #expect(frame.width > 0 && frame.width < 240)
    let hit = rendering.item(
      at: NSPoint(x: frame.midX, y: frame.midY),
      in: NSRect(origin: .zero, size: rendering.image.size))
    #expect(hit == .hosts)

    // 托管块被外部编辑，本机仍保存旧环境；图标、提示、总览与勾选都须撤掉旧状态。
    let block = try #require(try HostsFile.managedBlock(in: String(decoding: file, as: UTF8.self)))
    file = try HostsFile.replacing(in: file, expected: block, with: block + "\n# external edit")
    await hosts.refresh()
    #expect(hosts.selection == .profile(id) && hosts.verifiedMenuSelection == nil)
    #expect(hosts.errorMessage != nil)
    let invalidated = MenuBarReading(model: model, items: [.hosts])
    #expect(invalidated.hostsTitle == unverifiedTitle)
    #expect(!invalidated.tooltip(items: [.hosts], fahrenheit: false).contains(name))
    #expect(!invalidated.hasSameImage(as: after, item: .hosts, style: .inline))
    #expect(OverviewReading(item: .hosts, model: model).value == unverifiedTitle)
  }
}
