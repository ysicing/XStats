// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Observation
import Testing
@testable import HelperShared
@testable import XStatsUI

@MainActor
struct HostsMenuTests {
  @Test func hostsCanSwitchBetweenAnIndependentIconAndOverviewInIconOnlyLayout() throws {
    _ = NSApplication.shared
    let suite = "IndependentHostsMenu.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.hostsEnabled = true
    settings.menuBarLayout = .iconOnly
    settings.menuBarItems = [.battery]
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    let menu = MenuBarController(model: model)
    defer { menu.dismissPopovers() }
    menu.update()
    let metricsButton = menu.combinedButton
    #expect(menu.hostsButton == nil)

    settings.setEnabled(.hosts, true)
    menu.update()
    let hostsButton = try #require(menu.hostsButton)
    #expect(hostsButton !== metricsButton && menu.combinedButton === metricsButton)
    #expect(hostsButton.image != nil && hostsButton.toolTip?.hasPrefix("Hosts") == true)
    #expect(!model.drawnMenuBarItems.contains(.hosts))
    #expect(!model.visibleOverviewItems.contains(.hosts))
    menu.handleClick(hostsButton, event: nil)
    #expect(model.openPopover == .hosts && !model.isCombinedPopoverOpen)

    settings.hostsMenuBarPlacement = .followMetrics
    menu.update()
    #expect(AppSettings(defaults: defaults).hostsMenuBarPlacement == .followMetrics)
    #expect(menu.hostsButton == nil && model.openPopover == nil)
    #expect(model.visibleOverviewItems.contains(.hosts))
    #expect(menu.showPopover(.hosts))
    #expect(model.isCombinedPopoverOpen && model.combinedPopoverTab == .hosts)

    settings.hostsMenuBarPlacement = .independent
    menu.update()
    #expect(menu.hostsButton != nil && model.combinedPopoverTab == nil)
    #expect(!model.visibleOverviewItems.contains(.hosts))
    #expect(menu.showPopover(.hosts))
    #expect(model.openPopover == .hosts && !model.isCombinedPopoverOpen)

    settings.setEnabled(.hosts, false)
    menu.update()
    #expect(menu.hostsButton == nil && model.openPopover == nil)
    #expect(menu.combinedButton === metricsButton && settings.hostsEnabled)
  }

  @Test(arguments: [MenuBarLayout.separate, .combined])
  func hostsFollowsMetricsOutsideIconOnlyLayout(layout: MenuBarLayout) throws {
    _ = NSApplication.shared
    let suite = "HostsFollowsMetrics.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.hostsEnabled = true
    settings.menuBarLayout = layout
    settings.menuBarItems = [.hosts, .battery]
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    let menu = MenuBarController(model: model)
    defer { menu.dismissPopovers() }
    menu.update()

    #expect(settings.hostsMenuBarPlacement == .independent)
    #expect(menu.hostsButton == nil && model.drawnMenuBarItems.contains(.hosts))
    #expect(menu.showPopover(.hosts))
    if layout == .separate {
      #expect(model.openPopover == .hosts && !model.isCombinedPopoverOpen)
    } else {
      #expect(menu.combinedButton?.toolTip?.contains("Hosts") == true)
      #expect(model.isCombinedPopoverOpen && model.combinedPopoverTab == .hosts)
    }

    settings.menuBarLayout = .iconOnly
    menu.update()
    #expect(menu.hostsButton != nil)
    #expect(!model.visibleOverviewItems.contains(.hosts))

    settings.menuBarLayout = layout
    menu.update()
    #expect(menu.hostsButton == nil && model.drawnMenuBarItems.contains(.hosts))
    #expect(settings.hostsMenuBarPlacement == .independent)
  }

  @Test(arguments: [MenuBarLayout.separate, .combined])
  func hostsPlacementSurvivesRelaunchWithoutEnablingMonitoring(layout: MenuBarLayout) throws {
    let suite = "HostsMenuPlacement.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    #expect(!settings.hostsEnabled)
    settings.hostsEnabled = true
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
    let enabledOverviewItems = settings.orderedOverviewItems
    settings.hostsEnabled = false
    let restored = AppSettings(defaults: defaults)
    #expect(!restored.hostsEnabled)
    restored.hostsEnabled = true
    #expect(restored.orderedMenuBarItems == [.hosts])
    #expect(restored.orderedOverviewItems == enabledOverviewItems)
    #expect(restored.enabledMonitoringModules == modules)
    #expect(!restored.audioEnabled)
    if layout == .combined {
      restored.setOverviewEnabled(.hosts, true)
      restored.setEnabled(.hosts, false)
      #expect(restored.orderedMenuBarItems.isEmpty)
      #expect(restored.orderedOverviewItems == [.hosts])
      #expect(restored.hostsEnabled)
      #expect(restored.enabledMonitoringModules == modules)
    }
  }

  @Test func restoringDisabledHostsRestoresTheLastProfileAndSkipsActiveHosts() async throws {
    let fixture = HostsFixture()
    defer { fixture.clean() }
    let hosts = fixture.controller()
    let id = try #require(await hosts.createProfile(name: "Development"))
    await hosts.saveText("192.0.2.22 api.example.test", to: .profile(id))
    await hosts.activate(.profile(id))
    await hosts.activate(.off)
    try #require(hosts.verifiedMenuSelection == .off && hosts.canUndo)
    #expect(fixture.system == fixture.outside)

    let reopened = fixture.controller()
    await reopened.refresh()
    await reopened.undo(onlyWhenDisabled: true)
    #expect(reopened.verifiedMenuSelection == .profile(id))
    #expect(reopened.expectedAddresses(for: "api.example.test") == ["192.0.2.22"])

    await reopened.activate(.common)
    let writes = fixture.writes
    await reopened.undo(onlyWhenDisabled: true)
    #expect(reopened.verifiedMenuSelection == .common && fixture.writes == writes)
  }

  @Test(arguments: [MenuBarLayout.separate, .combined, .iconOnly])
  func disablingHostsOnlyHidesItsEntries(layout: MenuBarLayout) throws {
    let suite = "HostsMenuVisibility.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.menuBarLayout = layout
    settings.menuBarItems = [.hosts, .battery]
    settings.customMenuBarPlacementEnabled = true
    settings.combinedOverviewItems = [.hosts]
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    model.isCombinedPopoverOpen = true
    #expect(!MenuBarController(model: model).showPopover(.hosts))
    #expect(model.combinedPopoverTab == nil)
    #expect(!model.availableMenuBarItems.contains(.hosts))
    #expect(model.visibleMenuBarItems == [.battery])
    #expect(model.visibleOverviewItems == (layout == .combined ? [] : [.battery]))

    settings.hostsEnabled = true
    #expect(model.availableMenuBarItems.contains(.hosts))
    #expect(model.visibleMenuBarItems == settings.orderedMenuBarItems)
    let expectedOverview = settings.orderedOverviewItems.filter {
      $0 != .hosts || layout != .iconOnly
    }
    #expect(model.visibleOverviewItems == expectedOverview)
    #expect(model.visibleMenuBarItems.contains(.hosts))
    #expect(model.visibleOverviewItems.contains(.hosts) == (layout != .iconOnly))
  }

  @Test(arguments: [MenuBarLayout.separate, .combined])
  func openingHostsKeepsBackgroundSamplingInterval(layout: MenuBarLayout) throws {
    let suite = "HostsMenuDemand.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.menuBarLayout = layout
    settings.hostsEnabled = true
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

  @Test func disablingHostsDismissesPinnedWindowAndRejectedLaunchDoesNotPinNextPanel() throws {
    _ = NSApplication.shared
    let suite = "HostsMenuPin.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.hostsEnabled = true
    settings.menuBarLayout = .combined
    settings.combinedItemDetailsEnabled = true
    settings.menuBarItems = [.hosts, .battery]
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    let menu = MenuBarController(model: model)
    menu.update()
    let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
    menu.togglePopover(.hosts, pinned: true)
    let hostsPanel = try #require(
      NSApp.windows.compactMap { $0 as? StatusPanel }.first {
        !existing.contains(ObjectIdentifier($0)) && $0.isVisible
      })
    defer {
      hostsPanel.isPinned = false
      menu.dismissPopovers()
    }
    #expect(hostsPanel.isPinned && model.openPopover == .hosts)

    settings.hostsEnabled = false
    model.applyMonitoringSettings()
    #expect(model.openPopover == nil && hostsPanel.isVisible)
    menu.update()
    #expect(!hostsPanel.isVisible && !hostsPanel.isPinned)
    #expect(hostsPanel.contentView == nil)

    menu.togglePopover(.hosts, pinned: true)
    #expect(!hostsPanel.isVisible && model.openPopover == nil)
    menu.togglePopover(.battery)
    #expect(model.openPopover == .battery)
    menu.dismissPopovers()
    #expect(model.openPopover == nil)
  }

  @Test(arguments: [MenuBarItem?.some(.hosts), .some(.battery), nil])
  func disablingHostsClosesOnlyCombinedPanelStillShowingHosts(tab: MenuBarItem?) throws {
    _ = NSApplication.shared
    let suite = "HostsCombinedMenuPin.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.hostsEnabled = true
    settings.menuBarLayout = .combined
    settings.combinedItemDetailsEnabled = false
    settings.menuBarItems = [.battery]
    settings.customMenuBarPlacementEnabled = true
    settings.combinedOverviewItems = [.hosts, .battery]
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    let menu = MenuBarController(model: model)
    menu.update()
    let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
    menu.togglePopover(.hosts, pinned: true)
    let panel = try #require(
      NSApp.windows.compactMap { $0 as? StatusPanel }.first {
        !existing.contains(ObjectIdentifier($0)) && $0.isVisible
      })
    defer {
      panel.isPinned = false
      menu.dismissPopovers()
    }
    #expect(model.isCombinedPopoverOpen && model.combinedPopoverTab == .hosts)
    if let tab {
      #expect(menu.showPopover(tab))
    } else {
      #expect(menu.showOverview())
    }
    #expect(panel.isPinned && model.combinedPopoverTab == tab)

    settings.hostsEnabled = false
    menu.update()
    if tab == .hosts {
      #expect(!panel.isVisible && !panel.isPinned && panel.contentView == nil)
      #expect(!model.isCombinedPopoverOpen && model.combinedPopoverTab == nil)
    } else {
      #expect(panel.isVisible && panel.isPinned)
      #expect(model.isCombinedPopoverOpen && model.combinedPopoverTab == tab)
    }
  }

  @Test func coalescedHostsToggleRechecksVisibleMenuTitle() async throws {
    let suite = "HostsMenuRecheck.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.hostsEnabled = true
    settings.menuBarLayout = .separate
    settings.menuBarItems = [.hosts]
    var reads = 0
    let hosts = HostsController(
      defaults: defaults,
      readSystem: {
        reads += 1
        return ""
      }, replace: { _, _ in })
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient(),
      networkCacheDefaults: defaults, fanControl: nil, hostsController: hosts)
    #expect(!hosts.isLoaded && hosts.isBusy)
    model.setHostsEnabled(false)
    #expect(settings.hostsEnabled)
    let menu = MenuBarController(model: model)
    defer { withExtendedLifetime(menu) {} }

    for expectedReads in 1...2 {
      let deadline = ContinuousClock.now + .seconds(3)
      while !hosts.isVerified || hosts.isBusy {
        try #require(ContinuousClock.now < deadline)
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(reads == expectedReads)
      if expectedReads == 1 {
        // 在同一次主线程执行中关开，订阅回调只能看到最终的启用状态。
        model.setHostsEnabled(false)
        #expect(!settings.hostsEnabled)
        model.setHostsEnabled(true)
        #expect(!hosts.isVerified)
      }
    }
  }

  @Test func activeProfileRenameInvalidatesReadingAndPreservesFullTooltip() async throws {
    let suite = "HostsMenuReading.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var file: [UInt8] = []
    let hosts = HostsController(
      defaults: defaults, readSystem: { String(decoding: file, as: UTF8.self) },
      replace: { file = try HostsFile.replacing(in: file, expected: $0, with: $1) })
    let settings = AppSettings(defaults: defaults)
    settings.hostsEnabled = true
    let model = AppModel(
      settings: settings, historyURL: nil,
      magpieClient: UnavailableMagpieClient(), networkCacheDefaults: defaults, fanControl: nil,
      hostsController: hosts)
    await hosts.waitUntilLoaded()
    let unverifiedTitle = hosts.menuSelectionTitle
    #expect(hosts.verifiedMenuSelection == nil)
    await hosts.createProfile(name: "Dev")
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
      await model.hosts.renameProfile(id, to: name)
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
