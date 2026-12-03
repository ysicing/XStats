// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import SwiftUI
import Testing
@testable import Cleaner
@testable import XStatsUI

@MainActor
struct AppServicesTests {
  @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
  func aiToolsRenderInAppServicesWithCleanupDisabled(_ direction: LayoutDirection) async throws {
    let suite = "AppServicesTests.aiTools.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.cleanerEnabled = false
    settings.panelTab = .uninstaller
    settings.appServicesSection = .aiTools
    #expect(settings.appServicesSections.contains(.aiTools))
    #expect(AppSettings(defaults: defaults).appServicesSection == .aiTools)
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    var scan = AICleanupScan()
    scan.tools = [
      AIAgentTool(
        id: "claude", name: "Claude Code", installation: .installed,
        executable: URL(fileURLWithPath: "/opt/homebrew/bin/claude"),
        dataDirectories: [URL(fileURLWithPath: "/Users/demo/.claude")], bytes: 38_000_000)
    ]
    model.aiTools.showPreview(scan)

    let host = NSHostingView(
      rootView: AppManagementPage()
        .environment(model)
        .environment(\.isSnapshot, true)
        .environment(\.layoutDirection, direction)
        .frame(width: 600, height: 380)
        .background(DS.Palette.background))
    let window = NSWindow(
      contentRect: NSRect(x: -10_000, y: -10_000, width: 600, height: 380),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    window.orderFrontRegardless()
    host.layoutSubtreeIfNeeded()
    try await Task.sleep(for: .milliseconds(100))

    let field = try #require(editableField(in: host))
    #expect(field.placeholderString == AppServicesSection.aiTools.searchPrompt)
    #expect(model.aiTools.scan?.tools.map(\.id) == ["claude"])
    #expect(!model.aiTools.isBusy && !model.appManagement.isReading)
    if let directory = ProcessInfo.processInfo.environment["XSTATS_AI_TOOLS_PREVIEW_DIR"] {
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let image = try #require(bitmap.representation(using: .png, properties: [:]))
      try image.write(
        to: URL(fileURLWithPath: directory).appendingPathComponent("ai-tools-\(direction).png"))
    }
  }

  @Test func startupLogDestinationsOnlyOfferUsableFiles() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("StartupLogTests-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let configuration = directory.appendingPathComponent("example.plist")
    let log = directory.appendingPathComponent("startup.log")
    let discarded = try #require(
      LaunchItems.item(
        from: [
          "Label": "example", "StandardOutPath": "/dev/null", "StandardErrorPath": "/dev/./null",
        ],
        plist: configuration, scope: .user))
    #expect(StartupLogFile.configured(in: discarded.details).isEmpty)
    #expect(!StartupItemDetails.hasDiagnostics(discarded, exitStatus: 0))
    #expect(StartupItemDetails.hasDiagnostics(discarded, exitStatus: 78))

    let combined = try #require(
      LaunchItems.item(
        from: ["Label": "example", "StandardOutPath": log.path, "StandardErrorPath": log.path],
        plist: configuration, scope: .user))
    let files = StartupLogFile.configured(in: combined.details)
    #expect(files == [StartupLogFile(path: log.path, stream: .combined)])
    #expect(StartupLogFile.availability(at: log.path) == .missing)
    #expect(StartupLogFile.availability(at: directory.path) == .unavailable)
    #expect(StartupLogFile.availability(at: "/dev/null") == .unavailable)
    try Data().write(to: log)
    #expect(StartupLogFile.availability(at: log.path) == .file)
    try FileManager.default.removeItem(at: log)
    #expect(StartupLogFile.availability(at: log.path) == .missing)
  }

  @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
  func startupDetailsFitCompactRows(_ direction: LayoutDirection) throws {
    let item = try #require(
      LaunchItems.item(
        from: [
          "Label": "com.example.backup",
          "StartInterval": 300,
          "StartCalendarInterval": ["Hour": 8, "Minute": 0],
          "WatchPaths": ["/Users/Example/Documents/Team/Incoming/Archive/Ready"],
          "StandardOutPath": "/Users/Example/Library/Logs/Backup/standard-output.log",
          "StandardErrorPath": "/Users/Example/Library/Logs/Backup/standard-error.log",
        ], plist: URL(fileURLWithPath: "/tmp/com.example.backup.plist"), scope: .user))
    let width: CGFloat = 340
    let host = NSHostingView(
      rootView: StartupItemDetails(item: item, exitStatus: 78)
        .environment(\.layoutDirection, direction)
        .frame(width: width)
        .background(DS.Palette.background))
    let size = host.fittingSize
    #expect(size.width == width)
    #expect(size.height > 120 && size.height < 420)
    if let directory = ProcessInfo.processInfo.environment["XSTATS_STARTUP_DETAILS_PREVIEW_DIR"] {
      let frame = NSRect(origin: .zero, size: size)
      let window = NSWindow(
        contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      window.contentView = host
      host.appearance = NSAppearance(named: .aqua)
      host.layoutSubtreeIfNeeded()
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      let image = try #require(bitmap.representation(using: .png, properties: [:]))
      try image.write(
        to: URL(fileURLWithPath: directory).appendingPathComponent("startup-\(direction).png"))
    }
  }

  @Test func appClonesRequireOptInAndRiskAcknowledgment() throws {
    let suite = "AppServicesTests.cloneRisk.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(AppServicesSection.clones.rawValue, forKey: "appServicesSection")
    let settings = AppSettings(defaults: defaults)
    #expect(!settings.appClonesEnabled)
    #expect(!settings.appServicesSections.contains(.clones))
    #expect(settings.appServicesSection == .apps)
    settings.appServicesSection = .clones
    #expect(settings.appServicesSection == .apps)
    settings.appClonesEnabled = true
    #expect(!settings.appClonesEnabled)

    settings.hasAcknowledgedAppCloneRisk = true
    #expect(!AppSettings(defaults: defaults).appClonesEnabled)
    settings.appClonesEnabled = true
    #expect(settings.appServicesSections.contains(.clones))
    settings.appServicesSection = .clones
    let reloaded = AppSettings(defaults: defaults)
    #expect(reloaded.appClonesEnabled)
    #expect(reloaded.appServicesSection == .clones)
    reloaded.appClonesEnabled = false
    #expect(reloaded.appServicesSection == .apps)
    #expect(!reloaded.appServicesSections.contains(.clones))
    let disabled = AppSettings(defaults: defaults)
    #expect(!disabled.appClonesEnabled)
    #expect(disabled.hasAcknowledgedAppCloneRisk)
  }

  @Test func legacyRouteAndSavedSectionResolveToOneEntry() throws {
    let suite = "AppServicesTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("startupItems", forKey: "panelTab")
    let settings = AppSettings(defaults: defaults)
    #expect(settings.panelTab == .uninstaller)
    #expect(settings.appServicesSection == .startup)
    #expect(!PanelTab.tools.contains(.startupItems))
    #expect(PanelTab.tools.filter { $0 == .uninstaller }.count == 1)
    #expect(defaults.string(forKey: "panelTab") == PanelTab.uninstaller.rawValue)
    settings.appServicesSection = .services
    #expect(AppSettings(defaults: defaults).appServicesSection == .services)
    #expect(AppDeepLink.page(.startupItems, settings: settings) == .uninstaller)
    #expect(settings.appServicesSection == .startup)
    settings.appServicesSection = .homebrew
    settings.panelTab = .startupItems
    #expect(settings.panelTab == .uninstaller)
    #expect(settings.appServicesSection == .startup)
  }

  @Test func legacyOptOutDoesNotRestrictAnyCategory() throws {
    let suite = "AppServicesTests.disabled.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(false, forKey: "uninstallerEnabled")
    defaults.set(PanelTab.uninstaller.rawValue, forKey: "panelTab")
    let settings = AppSettings(defaults: defaults)
    for section in settings.appServicesSections {
      settings.appServicesSection = section
      #expect(settings.appServicesSection == section)
      let reloaded = AppSettings(defaults: defaults)
      #expect(reloaded.panelTab == .uninstaller)
      #expect(reloaded.appServicesSection == section)
    }
  }

  @Test func startupIncludesDaemonsAndHomebrewServicesDoNotScanLaunchd() {
    let items = LaunchItem.Scope.allCases.map { scope in
      LaunchItem(
        label: "test.\(scope.rawValue)",
        plist: URL(fileURLWithPath: scope.directory + "/example.plist"), scope: scope,
        program: "/Applications/Example.app/Contents/MacOS/agent", runAtLoad: true,
        keepAlive: false, disabledInPlist: false)
    }
    #expect(AppServicesSection.startup.launchScopes == [.user, .allUsers, .system])
    #expect(AppServicesSection.services.launchScopes.isEmpty)
    #expect(
      StartupItemsPage.filteredItems(items, section: .startup, scope: .system, search: "").count
        == 1)
    #expect(
      StartupItemsPage.filteredItems(items, section: .services, scope: .user, search: "").isEmpty)
    #expect(
      StartupItemsPage.filteredItems(items, section: .startup, scope: .user, search: "EXAMPLE")
        .count == 1)
    #expect(
      StartupItemsPage.filteredItems(
        items, section: .startup, scope: .system, search: "test.system"
      ).count == 1)
    #expect(
      StartupItemsPage.filteredItems(items, section: .startup, scope: .allUsers, search: "missing")
        .isEmpty)
  }

  @Test func leavingDuringCategoryChangeDoesNotRestartHiddenApplicationReads() async throws {
    let suite = "AppServicesTests.navigation.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.panelTab = .uninstaller
    settings.appServicesSection = .startup
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    model.isMainWindowVisible = true
    model.appManagement.showPreview(apps: [], metadata: [:], sizes: [:], packages: [])
    defer {
      model.appManagement.setVisible(false)
      model.uninstaller.setEnabled(false)
    }
    let host = NSHostingView(rootView: AppServicesNavigationTestHost(model: model))
    let window = NSWindow(
      contentRect: NSRect(x: -10_000, y: -10_000, width: 800, height: 700),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer { window.close() }
    window.orderFrontRegardless()
    try await Task.sleep(for: .milliseconds(100))

    // 先触发分类的布局更新，再在延迟任务恢复前切走；不启动真实清单扫描。
    settings.appServicesSection = .apps
    host.layoutSubtreeIfNeeded()
    settings.panelTab = .cpu
    host.layoutSubtreeIfNeeded()
    for _ in 0..<10 { await Task.yield() }
    model.appManagement.refresh()
    #expect(!model.appManagement.isReading)
    model.appManagement.setVisible(false)
  }

  @Test func commandQueryReplacesOldHomebrewSearchAcrossCategoryChanges() async throws {
    let suite = "AppServicesTests.commandQuery.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let settings = AppSettings(defaults: defaults)
    settings.panelTab = .uninstaller
    settings.appServicesSection = .apps
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient())
    model.appManagement.showPreview(apps: [], metadata: [:], sizes: [:], packages: [])
    let host = NSHostingView(rootView: AppServicesNavigationTestHost(model: model))
    let window = NSWindow(
      contentRect: NSRect(x: -10_000, y: -10_000, width: 800, height: 700),
      styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = host
    defer {
      window.close()
      model.appManagement.setVisible(false)
    }
    window.orderFrontRegardless()
    try await Task.sleep(for: .milliseconds(100))
    for query in ["buildkit", "openssl@3", ""] {
      model.showHomebrewPackage(query)
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
      let field = try #require(editableField(in: host))
      #expect(field.stringValue == query)
      #expect(model.homebrewNavigationQuery == nil)
      #expect(!model.appManagement.isReading && model.appManagement.operation == nil)
      settings.appServicesSection = .apps
      host.layoutSubtreeIfNeeded()
      try await Task.sleep(for: .milliseconds(100))
    }
  }

  private func editableField(in view: NSView) -> NSTextField? {
    if let field = view as? NSTextField, field.isEditable { return field }
    for child in view.subviews {
      if let field = editableField(in: child) { return field }
    }
    return nil
  }

  @Test func closingAndPausingDiscardReadsAndDoNotStartHiddenWork() async throws {
    let gate = AppServicesReadGate()
    let controller = StartupItemsController(readInventory: { await gate.read($0) })
    controller.refresh()
    #expect(!controller.isLoading)
    #expect(await gate.calls == 0)
    controller.setVisible(true)
    await waitForCalls(1, gate: gate)
    controller.setVisible(false)
    #expect(!controller.isLoading)
    await gate.finish()
    for _ in 0..<10 { await Task.yield() }
    #expect(controller.items.isEmpty)
    controller.setPaused(true)
    controller.setVisible(true)
    #expect(!controller.isLoading)
    controller.setPaused(false)
    await waitForCalls(2, gate: gate)
    await gate.finish()
    let deadline = ContinuousClock.now + .seconds(5)
    while controller.isLoading, ContinuousClock.now < deadline { await Task.yield() }
    #expect(!controller.isLoading)
    #expect(controller.items.count == 1)
    controller.setVisible(false)
    controller.refresh()
    #expect(await gate.calls == 2)
  }

  @Test func rapidCategoryChangesRejectOldReadsAndLimitScopes() async {
    let first = AppServicesReadGate()
    let third = AppServicesReadGate()
    let controller = StartupItemsController { scopes in
      if await first.calls == 0 { return await first.read(scopes) }
      return await third.read(scopes)
    }
    controller.setVisible(true, section: .startup)
    await waitForCalls(1, gate: first)
    controller.setVisible(true, section: .services)
    #expect(!controller.isLoading)
    controller.setVisible(true, section: .startup)
    await waitForCalls(1, gate: third)
    await first.finish()
    for _ in 0..<10 { await Task.yield() }
    #expect(controller.items.isEmpty && controller.isLoading)
    await third.finish()
    let deadline = ContinuousClock.now + .seconds(5)
    while controller.isLoading, ContinuousClock.now < deadline { await Task.yield() }
    #expect(controller.items.count == 1 && !controller.isLoading)
    #expect(await first.scopes == [.user, .allUsers, .system])
    #expect(await third.scopes == [.user, .allUsers, .system])
    controller.setVisible(false)
  }

  private func waitForCalls(_ count: Int, gate: AppServicesReadGate) async {
    let deadline = ContinuousClock.now + .seconds(5)
    while await gate.calls < count, ContinuousClock.now < deadline { await Task.yield() }
    #expect(await gate.calls == count)
  }
}

private struct AppServicesNavigationTestHost: View {
  let model: AppModel

  var body: some View {
    Group {
      if model.settings.panelTab == .uninstaller {
        AppManagementPage().environment(model).environment(\.isSnapshot, true)
      } else {
        Color.clear
      }
    }
    .frame(width: 800, height: 700)
  }
}

private actor AppServicesReadGate {
  private(set) var calls = 0
  private(set) var scopes: [LaunchItem.Scope] = []
  private var pending: CheckedContinuation<([LaunchItem], LaunchStatus), Never>?

  func read(_ scopes: [LaunchItem.Scope]) async -> ([LaunchItem], LaunchStatus) {
    self.scopes = scopes
    calls += 1
    return await withCheckedContinuation { pending = $0 }
  }

  func finish() {
    pending?.resume(
      returning: (
        [
          LaunchItem(
            label: "test.agent", plist: URL(fileURLWithPath: "/tmp/test.agent.plist"), scope: .user,
            program: nil, runAtLoad: true, keepAlive: false, disabledInPlist: false)
        ], LaunchStatus()
      ))
    pending = nil
  }
}
