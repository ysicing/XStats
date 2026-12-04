// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import HelperShared
@testable import XStatsUI

@MainActor
struct HostsWorkflowTests {
  @Test func systemHostsUsesSelectableTextWithIncrementalLayout() throws {
    _ = NSApplication.shared
    let text = String(repeating: "# System hosts\n", count: 30_000) + "127.0.0.1 localhost\n"
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 520, height: 320), styleMask: .titled,
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let view = NSHostingView(rootView: HostsSystemTextView(text: text))
    window.contentView = view
    view.layoutSubtreeIfNeeded()
    var subviews: [NSView] = [view]
    var textArea: NSScrollView?
    while let child = subviews.popLast() {
      if let scroll = child as? NSScrollView, scroll.documentView is NSTextView {
        textArea = scroll
        break
      }
      subviews.append(contentsOf: child.subviews)
    }
    let scroll = try #require(textArea)
    let document = try #require(scroll.documentView as? NSTextView)
    #expect(scroll.hasHorizontalScroller && scroll.hasVerticalScroller)
    #expect(!document.isEditable && document.isSelectable)
    #expect(document.layoutManager?.allowsNonContiguousLayout == true)
    #expect(document.string == text)
  }

  @Test func commandBarSwitchAddAndLocalVerification() async throws {
    let suite = "XStats.HostsWorkflow.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let original = "# ServBay\n127.0.0.1 localhost\n"
    var file = Array(original.utf8)
    let hosts = HostsController(
      defaults: defaults,
      readSystem: { String(decoding: file, as: UTF8.self) },
      replace: { file = try HostsFile.replacing(in: file, expected: $0, with: $1) })
    let search = CommandBarSearch(
      commands: AppCommand.catalog(supportsFans: false, hostsEnabled: true))
    #expect(search.results(for: "hosts add").contains { $0.action == .hosts(.add) })
    #expect(search.results(for: "hosts switch").contains { $0.action == .hosts(.picker) })
    let command = try #require(search.results(for: "ping api.example.test").first)
    #expect(command.action == .hosts(.ping("api.example.test")))
    #expect(command.usageID == "hosts.ping")
    #expect(search.results(for: "ping a b").isEmpty)

    await hosts.createProfile(name: "A")
    await hosts.createProfile(name: "B")
    let a = try #require(hosts.profiles.first { $0.name == "A" }?.id)
    let b = try #require(hosts.profiles.first { $0.name == "B" }?.id)
    try await hosts.add("192.0.2.1 api.example.test", to: .profile(a))
    try await hosts.add("192.0.2.2 api.example.test", to: .profile(b))
    #expect(file == Array(original.utf8))

    for (id, address) in [(a, "192.0.2.1"), (b, "192.0.2.2")] {
      await hosts.activate(.profile(id))
      #expect(hosts.selection == .profile(id))
      #expect(hosts.quickPingDomain == "api.example.test")
      #expect(hosts.expectedAddresses(for: "api.example.test") == [address])
      let system = try HostsFile.mappings(
        in: String(decoding: file, as: UTF8.self)
          .components(separatedBy: "\n").filter { !$0.hasPrefix("#") }.joined(separator: "\n"))
      #expect(system["api.example.test"] == [address])
      #expect(hosts.recentDomains.contains("api.example.test"))
    }
    file.append(contentsOf: "# external update\n".utf8)
    await hosts.undo()
    #expect(hosts.selection == .profile(a))
    await hosts.activate(.off)
    #expect(String(decoding: file, as: UTF8.self) == original + "# external update\n")
  }

  @Test func hidingHostsKeepsAppliedMappingsAndHonorsTheDraftDecision() async throws {
    let suite = "XStats.HostsVisibility.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var file = Array("# external\n".utf8)
    var writes = 0
    let hosts = HostsController(
      defaults: defaults, readSystem: { String(decoding: file, as: UTF8.self) },
      replace: {
        writes += 1
        file = try HostsFile.replacing(in: file, expected: $0, with: $1)
      })
    let settings = AppSettings(defaults: defaults)
    let model = AppModel(
      settings: settings, historyURL: nil, magpieClient: nil,
      networkCacheDefaults: defaults, fanControl: nil, hostsController: hosts)
    model.setHostsEnabled(true)
    try await hosts.add("192.0.2.22 dev.test", to: .common)
    await hosts.activate(.common)
    let applied = file
    let appliedWrites = writes
    model.prepareToHideHosts = { false }
    model.setHostsEnabled(false)
    #expect(settings.hostsEnabled)
    model.prepareToHideHosts = { true }
    model.setHostsEnabled(false)
    #expect(!AppSettings(defaults: defaults).hostsEnabled)
    #expect(file == applied)
    model.setHostsEnabled(true)
    #expect(AppSettings(defaults: defaults).hostsEnabled)
    #expect(hosts.selection == .common)
    #expect(hosts.expectedAddresses(for: "dev.test") == ["192.0.2.22"])
    #expect(writes == appliedWrites)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["XSTATS_TEST_LOOPBACK"] == "1"))
  func macOSResolverAndICMPReachLoopback() async throws {
    let answer = try await HostsPingResolver.resolve("localhost.", family: .v4)
    #expect(answer.addresses.contains("127.0.0.1"))
    let probe = HostsPingEngine()
    probe.start(target: "127.0.0.1", mode: .ip, expectedAddresses: { _ in [] })
    await probe.task?.value
    #expect(probe.phase == .complete)
    #expect(probe.samples.count == 3)
    #expect(probe.samples.allSatisfy { $0 != nil })
  }

  @Test func pickerMovesWithArrowAndAppliesWithReturn() async throws {
    _ = NSApplication.shared
    let suite = "XStats.HostsPicker.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var file = [UInt8]()
    let hosts = HostsController(
      defaults: defaults,
      readSystem: { String(decoding: file, as: UTF8.self) },
      replace: { file = try HostsFile.replacing(in: file, expected: $0, with: $1) })
    await hosts.createProfile(name: "Dev")
    await hosts.createProfile(name: "Test")
    let dev = try #require(hosts.profiles.first?.id)
    let test = try #require(hosts.profiles.last?.id)
    await hosts.activate(.profile(dev))
    let model = AppModel(
      settings: AppSettings(defaults: defaults), historyURL: nil,
      magpieClient: nil, networkCacheDefaults: defaults, fanControl: nil, hostsController: hosts)
    let controller = HostsWindows(model: model)
    let window = controller.show(.picker)
    defer { if controller.isOpen { window.close() } }
    let deadline = ContinuousClock.now + .seconds(3)
    while !(window.firstResponder is NSTextView) || hosts.isBusy {
      try #require(ContinuousClock.now < deadline)
      try await Task.sleep(for: .milliseconds(10))
    }
    for (characters, code) in [("\u{F701}", UInt16(125)), ("\r", UInt16(36))] {
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero,
          modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber, context: nil, characters: characters,
          charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
      window.sendEvent(event)
      await Task.yield()
    }
    let applied = ContinuousClock.now + .seconds(3)
    while controller.isOpen, ContinuousClock.now < applied {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(hosts.selection == .profile(test))
    #expect(!controller.isOpen)
  }

  @Test func closingAnEditedManagerRequiresDiscardingItsDrafts() async throws {
    _ = NSApplication.shared
    let suite = "XStats.HostsDrafts.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppModel(
      settings: AppSettings(defaults: defaults), historyURL: nil,
      magpieClient: nil, networkCacheDefaults: defaults, fanControl: nil,
      hostsController: HostsController(defaults: defaults, readSystem: { "" }, replace: { _, _ in })
    )
    let controller = HostsWindows(model: model)
    let window = controller.show(.manage)
    defer { if controller.isOpen { window.close() } }
    #expect(controller.confirmDiscardingDrafts())
    window.isDocumentEdited = true
    for response in [NSApplication.ModalResponse.alertFirstButtonReturn, .alertSecondButtonReturn] {
      window.performClose(nil)
      let sheet = try #require(window.attachedSheet)
      #expect(!controller.confirmDiscardingDrafts())
      window.endSheet(sheet, returnCode: response)
      let deadline = ContinuousClock.now + .seconds(3)
      while window.attachedSheet != nil
        || (response == .alertSecondButtonReturn && controller.isOpen)
      {
        try #require(ContinuousClock.now < deadline)
        try await Task.sleep(for: .milliseconds(10))
      }
      #expect(controller.isOpen == (response == .alertFirstButtonReturn))
    }
  }

  @Test func quickAddDraftParticipatesInBulkClose() throws {
    _ = NSApplication.shared
    let suite = "XStats.HostsAddDraft.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = AppModel(
      settings: AppSettings(defaults: defaults), historyURL: nil,
      magpieClient: nil, networkCacheDefaults: defaults, fanControl: nil,
      hostsController: HostsController(defaults: defaults, readSystem: { "" }, replace: { _, _ in })
    )
    let controller = HostsWindows(model: model)
    let manager = controller.show(.manage)
    let add = controller.show(.add)
    defer { controller.closeAll() }
    #expect(controller.confirmDiscardingDrafts())
    add.isDocumentEdited = true
    #expect(!manager.isDocumentEdited)
    let sheet = NSWindow()
    add.beginSheet(sheet, completionHandler: nil)
    #expect(!controller.confirmDiscardingDrafts())
    add.endSheet(sheet)
    controller.closeAll()
    #expect(!controller.isOpen)
    #expect(manager.contentView == nil && add.contentView == nil)
  }

  @Test func nativeWindowsAreReusedAndReleaseTheirContentOnClose() async throws {
    _ = NSApplication.shared
    let suite = "XStats.HostsWindows.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let hosts = HostsController(
      defaults: defaults, readSystem: { "# System hosts\n" }, replace: { _, _ in })
    await hosts.createProfile(name: "Test")
    let model = AppModel(
      settings: AppSettings(defaults: defaults), historyURL: nil,
      magpieClient: nil, networkCacheDefaults: defaults, fanControl: nil, hostsController: hosts)
    let controller = HostsWindows(model: model)
    let routes: [HostsRoute] = [.manage, .picker, .add, .ping(nil)]
    for route in routes {
      let window = controller.show(route)
      #expect(controller.show(route) === window)
      await Task.yield()
      let content = try #require(window.contentView)
      content.layoutSubtreeIfNeeded()
      #expect(content.bounds.width >= window.contentMinSize.width)
      #expect(controller.isOpen)
      window.close()
      #expect(!controller.isOpen)
      #expect(window.contentView == nil)
    }
  }
}
