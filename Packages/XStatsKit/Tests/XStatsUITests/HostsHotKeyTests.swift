// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CaptureUI
import Carbon.HIToolbox
import Testing
@testable import XStatsUI

@MainActor
final class HostsHotKeyTests {
  private let suite: String
  private let defaults: UserDefaults
  private let settings: AppSettings
  private let shortcuts: HostsHotKeys
  private let capture: CaptureShortcuts
  private let first = UUID()
  private let second = UUID()
  private let key = HotKey(keyCode: 40, modifiers: [.option, .command], key: "k")
  private let other = HotKey(keyCode: 37, modifiers: [.option, .command], key: "l")

  init() throws {
    let suite = "XStats.HostsHotKeys.\(UUID())"
    self.suite = suite
    let defaults = try #require(UserDefaults(suiteName: suite))
    self.defaults = defaults
    let settings = AppSettings(defaults: defaults)
    settings.hostsEnabled = true
    settings.hotKeys = [:]
    self.settings = settings
    shortcuts = HostsHotKeys(defaults: defaults)
    capture = CaptureShortcuts(defaults: defaults)
    shortcuts.reserveKey = { _, _ in true }
  }

  isolated deinit { defaults.removePersistentDomain(forName: suite) }

  private var editor: ShortcutSettingsEditor {
    ShortcutSettingsEditor(
      settings: settings, capture: capture, hosts: shortcuts,
      profileIDs: { [self.first, self.second] })
  }

  @Test func fixedCarbonIDsAndInitialBindingsAreUnchanged() {
    let actions: [HotKeyAction] = [
      .toggleMainWindow, .showProcesses, .toggleKeepAwake, .purgeMemory, .openCalendar,
      .startEyeRest,
      .openTimer, .toggleTimerHUD, .startShortBreak, .startLongBreak, .sleepDisplay,
      .openCommandBar,
      .toggleMicrophoneMute, .nextAudioOutput, .toggleOutputMute,
    ]
    #expect(actions.map(\.carbonID) == Array(UInt32(1)...15))
    #expect(shortcuts.picker == nil)
    #expect(shortcuts.profiles.isEmpty)
    #expect(editor.registrationPlan().bindings.isEmpty)
  }

  @Test func conflictingEditsPreserveTheOldAssignmentInEveryDirection() throws {
    let targets: [ShortcutSettingsTarget] = [
      .hostsPicker, .hostsProfile(first), .hostsProfile(second), .action(.openCalendar),
      .captureScreenshot, .captureRecording,
    ]
    let codes: [UInt16] = [40, 37, 38, 46, 45, 43]
    for (target, code) in zip(targets, codes) {
      #expect(
        editor.set(HotKey(keyCode: code, modifiers: [.option, .command], key: "x"), for: target))
    }
    for owner in targets {
      var alias = try #require(editor.key(for: owner))
      alias.key = "another layout"
      for target in targets where owner != target {
        let previous = editor.key(for: target)
        #expect(editor.conflict(for: alias, excluding: target) == owner)
        #expect(editor.set(alias, for: target) == false)
        #expect(editor.key(for: target) == previous)
      }
    }
    #expect(
      editor.set(HotKey(keyCode: 0, modifiers: [.shift], key: "a"), for: .hostsPicker) == false)
    #expect(editor.set(nil, for: .hostsProfile(first)))
    #expect(editor.conflict(for: other, excluding: .hostsPicker) == nil)
  }

  @Test func disabledHostsLeaveBindingsAvailableToActionsAndCapture() throws {
    let editor = self.editor
    try #require(editor.set(key, for: .hostsPicker))
    try #require(editor.set(other, for: .hostsProfile(first)))
    settings.hostsEnabled = false
    shortcuts.reserveKey = { _, _ in
      Issue.record("Disabled Hosts shortcuts must not reserve a key")
      return false
    }
    #expect(editor.assign(other, to: .hostsPicker) == .invalid)
    #expect(editor.assign(nil, to: .hostsProfile(first)) == .invalid)
    try #require(editor.set(key, for: .action(.openCalendar)))
    try #require(editor.set(other, for: .captureScreenshot))
    #expect(editor.registrationPlan().conflicts.isEmpty)
    #expect(editor.registrationPlan().bindings == [.action(.openCalendar): key])
    let saved = HostsHotKeys(defaults: defaults)
    #expect(saved.picker == key)
    #expect(saved.profiles == [first: other])

    settings.hostsEnabled = true
    #expect(
      editor.registrationPlan().conflicts == [
        .hostsPicker, .action(.openCalendar), .hostsProfile(first), .captureScreenshot,
      ])
    try #require(editor.set(nil, for: .action(.openCalendar)))
    try #require(editor.set(nil, for: .captureScreenshot))
    #expect(editor.registrationPlan().bindings == [.hostsPicker: key, .hostsProfile(first): other])
  }

  @Test func savedConflictsNeverReachCarbonAndCaptureRetainsOwnership() {
    settings.hotKeys = [.openCalendar: key]
    shortcuts.setPicker(key)
    shortcuts.setProfile(other, for: first)
    let valid = HotKey(keyCode: 38, modifiers: [.control], key: "j")
    shortcuts.setProfile(valid, for: second)
    #expect(
      capture.setShortcut(
        CaptureHotKey(
          code: other.keyCode, modifiers: other.modifiers, characters: "different layout"),
        for: .record))
    let plan = editor.registrationPlan()
    #expect(
      plan.conflicts == [
        .action(.openCalendar), .hostsPicker, .hostsProfile(first), .captureRecording,
      ])
    #expect(plan.bindings == [.hostsProfile(second): valid])
    let standalone = ShortcutSettingsEditor(
      settings: settings, capture: capture, includesCapture: false, hosts: shortcuts,
      profileIDs: { [self.first, self.second] })
    #expect(standalone.registrationPlan().bindings[.hostsProfile(first)] == other)
  }

  @Test(arguments: [false, true])
  func occupiedHostsEditKeepsTheUsableBindingInMemoryAndOnDisk(perProfile: Bool) {
    let target: ShortcutSettingsTarget = perProfile ? .hostsProfile(first) : .hostsPicker
    let editor = self.editor
    var attempts: [HotKey] = []
    shortcuts.reserveKey = { [key, other] candidate, requestedTarget in
      #expect(requestedTarget == target)
      // 记录正式注册发生时可见的绑定；失败不能先覆盖旧值再尝试回滚。
      if candidate == other { #expect(editor.key(for: target) == key) }
      attempts.append(candidate)
      return candidate != other
    }
    defer { shortcuts.reserveKey = nil }

    #expect(editor.assign(key, to: target) == nil)
    #expect(editor.assign(other, to: target) == .occupied)
    #expect(editor.key(for: target) == key)
    #expect(editor.registrationPlan().bindings[target] == key)
    let restored = HostsHotKeys(defaults: defaults)
    #expect((perProfile ? restored.profiles[first] : restored.picker) == key)
    #expect(editor.assign(nil, to: target) == nil)
    #expect(attempts == [key, other])
  }

  @Test func carbonRejectsAnOccupiedEditAndRestoresTheOldKeyAfterRecording() async throws {
    _ = NSApplication.shared
    let flags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    let original = HotKey(keyCode: UInt16(kVK_F18), modifiers: flags, key: "")
    let occupied = HotKey(keyCode: UInt16(kVK_F19), modifiers: flags, key: "")
    let blocker = try #require(claim(occupied))
    defer { UnregisterEventHotKey(blocker) }
    let hosts = HostsController(
      defaults: defaults, readSystem: { "" },
      replace: { _, _ in
        Issue.record("Editing a shortcut must not write Hosts")
      })
    let model = makeModel(hosts: hosts)
    let integration = XStatsCapture(defaults: defaults)
    let center = HotKeyCenter()
    center.start(model: model, integration: integration)
    defer { center.stop() }
    let editor = ShortcutSettingsEditor(model: model, integration: integration)
    try #require(editor.assign(original, to: .hostsPicker) == nil)
    #expect(editor.assign(original, to: .hostsPicker) == nil)
    #expect(editor.assign(occupied, to: .hostsPicker) == .occupied)
    #expect(canClaim(original) == false)

    model.isRecordingShortcut = true
    let releaseDeadline = ContinuousClock.now + .seconds(2)
    while !canClaim(original), ContinuousClock.now < releaseDeadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(canClaim(original))
    #expect(editor.assign(occupied, to: .hostsPicker) == .occupied)
    #expect(HostsHotKeys(defaults: defaults).picker == original)
    model.isRecordingShortcut = false
    let restoreDeadline = ContinuousClock.now + .seconds(2)
    while canClaim(original), ContinuousClock.now < restoreDeadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(canClaim(original) == false)
    let replacement = HotKey(keyCode: UInt16(kVK_F20), modifiers: flags, key: "")
    try #require(editor.assign(replacement, to: .hostsPicker) == nil)
    #expect(canClaim(original))
    #expect(canClaim(replacement) == false)
    #expect(HostsHotKeys(defaults: defaults).picker == replacement)
    settings.hostsEnabled = false
    let disableDeadline = ContinuousClock.now + .seconds(2)
    while !canClaim(replacement), ContinuousClock.now < disableDeadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    try #require(canClaim(replacement))
    #expect(HostsHotKeys(defaults: defaults).picker == replacement)
    settings.hostsEnabled = true
    let enableDeadline = ContinuousClock.now + .seconds(2)
    while canClaim(replacement), ContinuousClock.now < enableDeadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(canClaim(replacement) == false)
    center.stop()
    #expect(canClaim(replacement))
  }

  @Test func reapplyingPickerBindingRetiresThePreviousEventID() async throws {
    _ = NSApplication.shared
    let flags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    let original = HotKey(keyCode: UInt16(kVK_F16), modifiers: flags, key: "")
    let replacement = HotKey(keyCode: UInt16(kVK_F17), modifiers: flags, key: "")
    let hosts = HostsController(defaults: defaults, readSystem: { "" }, replace: { _, _ in })
    let model = makeModel(hosts: hosts)
    model.hostsHotKeys.setPicker(original)
    let center = HotKeyCenter()
    center.start(model: model, integration: XStatsCapture(defaults: defaults))
    defer { center.stop() }
    let oldID = try #require(center.targets.first { $0.value == .hostsPicker }?.key)

    // 直接变更已保存的组合，让观察回调在同一次 apply 中注销旧键并注册新键。
    model.hostsHotKeys.setPicker(replacement)
    let deadline = ContinuousClock.now + .seconds(2)
    while !canClaim(original) {
      try #require(ContinuousClock.now < deadline)
      try await Task.sleep(for: .milliseconds(10))
    }
    let newID = try #require(center.targets.first { $0.value == .hostsPicker }?.key)
    #expect(newID != oldID)
    #expect(center.targets[oldID] == nil)
    #expect(!canClaim(replacement))
  }

  private func claim(_ key: HotKey) -> EventHotKeyRef? {
    var ref: EventHotKeyRef?
    let status = RegisterEventHotKey(
      UInt32(key.keyCode), key.carbonModifiers,
      EventHotKeyID(signature: 0x5848_5453, id: UInt32(key.keyCode)), GetApplicationEventTarget(),
      UInt32(kEventHotKeyExclusive), &ref)
    return status == noErr ? ref : nil
  }

  private func canClaim(_ key: HotKey) -> Bool {
    guard let ref = claim(key) else { return false }
    UnregisterEventHotKey(ref)
    return true
  }

  @Test func syncLeavesLocalBindingsAloneAndMissingIDsAreNeverRegistered() throws {
    #expect(editor.set(key, for: .hostsProfile(first)))
    #expect(editor.set(other, for: .hostsPicker))
    let exported = try JSONEncoder().encode(settings.exportDocument())
    #expect(String(decoding: exported, as: UTF8.self).contains(first.uuidString) == false)
    #expect(settings.exportDocument().hotKeys?.isEmpty == true)
    var incoming = SettingsDocument()
    incoming.hotKeys = [HotKeyAction.openCalendar.rawValue: key]
    settings.apply(incoming)
    let reloaded = HostsHotKeys(defaults: defaults)
    #expect(reloaded.profiles == [first: key])
    #expect(reloaded.picker == other)
    let current = ShortcutSettingsEditor(
      settings: settings, capture: capture, hosts: reloaded, profileIDs: { [self.second] })
    #expect(current.set(other, for: .hostsProfile(first)) == false)
    #expect(
      current.registrationPlan().bindings == [.action(.openCalendar): key, .hostsPicker: other])
    reloaded.removeMissingProfiles(keeping: [second])
    #expect(HostsHotKeys(defaults: defaults).profiles.isEmpty)
    #expect(HostsHotKeys(defaults: defaults).picker == other)
  }

  @Test func renameKeepsTheBindingAndCommittedDeletionClearsDisk() async throws {
    let hosts = HostsController(
      defaults: defaults, readSystem: { "" },
      replace: { _, _ in
        Issue.record("An inactive profile should not write to the system file")
      })
    let model = makeModel(hosts: hosts)
    await hosts.createProfile(name: "Development")
    let id = try #require(hosts.profiles.first?.id)
    let integration = XStatsCapture(defaults: defaults)
    let editor = ShortcutSettingsEditor(model: model, integration: integration)
    model.hostsHotKeys.reserveKey = { _, _ in true }
    #expect(editor.set(key, for: .hostsProfile(id)))
    await hosts.renameProfile(id, to: "Renamed")
    #expect(editor.registrationPlan().bindings == [.hostsProfile(id): key])
    model.isRecordingShortcut = true
    let center = HotKeyCenter()
    center.start(model: model, integration: integration)
    defer { center.stop() }
    await hosts.removeProfile(id)
    #expect(editor.registrationPlan().bindings.isEmpty)
    let deadline = ContinuousClock.now + .seconds(2)
    while model.hostsHotKeys.profiles[id] != nil, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(model.hostsHotKeys.profiles[id] == nil)
    #expect(HostsHotKeys(defaults: defaults).profiles[id] == nil)
  }

  @Test func shortcutCleanupWaitsForJournalEvenWhileRecording() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    f.journalDirectory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    let existing = try #require(await f.controller().createProfile(name: "Development"))
    shortcuts.setProfile(key, for: existing)
    shortcuts.setProfile(other, for: second)

    let hosts = f.controller()
    let model = makeModel(hosts: hosts)
    // 录制时跳过 Carbon 注册，只有方案清理自身观察到加载完成才会重跑。
    model.isRecordingShortcut = true
    let center = HotKeyCenter()
    center.start(model: model, integration: XStatsCapture(defaults: defaults))
    defer { center.stop() }
    #expect(!hosts.isLoaded)
    #expect(model.hostsHotKeys.profiles == [existing: key, second: other])
    #expect(HostsHotKeys(defaults: defaults).profiles == model.hostsHotKeys.profiles)

    await hosts.waitUntilLoaded()
    let deadline = ContinuousClock.now + .seconds(2)
    while model.hostsHotKeys.profiles[second] != nil {
      try #require(ContinuousClock.now < deadline)
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(model.hostsHotKeys.profiles == [existing: key])
    #expect(HostsHotKeys(defaults: defaults).profiles == [existing: key])
  }

  @Test func boundShortcutDuringInitialLoadActivatesStoredProfile() async throws {
    let f = HostsFixture()
    defer { f.clean() }
    f.journalDirectory = FileManager.default.temporaryDirectory.appending(path: f.suite)
    let saved = f.controller()
    let id = try #require(await saved.createProfile(name: "Development"))
    await saved.saveText("192.0.2.1 dev.test", to: .profile(id))
    shortcuts.setProfile(key, for: id)

    let hosts = f.controller()
    let model = makeModel(hosts: hosts)
    let editor = ShortcutSettingsEditor(
      model: model, integration: XStatsCapture(defaults: defaults))
    #expect(!hosts.isLoaded)
    #expect(editor.registrationPlan().bindings[.hostsProfile(id)] == key)
    await HotKeyCenter.activateProfile(id, model: model)
    #expect(hosts.isLoaded && hosts.isVerified && hosts.selection == .profile(id))
    #expect(hosts.expectedAddresses(for: "dev.test") == ["192.0.2.1"])
    #expect(f.writes == 1 && f.block?.contains(id.uuidString) == true)
  }

  @Test func activationFailureOpensThePickerWithTheOriginalError() async throws {
    let failure = NSError(
      domain: "HostsHotKeyTests", code: 42, userInfo: [NSLocalizedDescriptionKey: "fixture error"])
    var attempts = 0
    let hosts = HostsController(
      defaults: defaults, readSystem: { "" },
      replace: { _, _ in
        attempts += 1
        throw failure
      })
    let model = makeModel(hosts: hosts)
    await hosts.createProfile(name: "Development")
    let id = try #require(hosts.profiles.first?.id)
    var opened: [HostsRoute] = []
    var reported: String?
    model.openHosts = { route in
      opened.append(route)
      reported = hosts.errorMessage
    }
    settings.hostsEnabled = false
    await HotKeyCenter.activateProfile(id, model: model)
    #expect(attempts == 0)
    #expect(opened.isEmpty)
    settings.hostsEnabled = true
    await HotKeyCenter.activateProfile(UUID(), model: model)
    model.isRecordingShortcut = true
    await HotKeyCenter.activateProfile(id, model: model)
    #expect(attempts == 0)
    #expect(opened.isEmpty)
    model.isRecordingShortcut = false
    await HotKeyCenter.activateProfile(id, model: model)
    #expect(attempts == 1)
    #expect(opened == [.picker])
    #expect(reported == failure.localizedDescription)
    #expect(hosts.errorMessage == reported)
  }

  @Test func recordingSleepAndRestartReconcileWithoutRegisteringConflictingKeys() async throws {
    let hosts = HostsController(
      defaults: defaults, readSystem: { "" },
      replace: { _, _ in
        Issue.record("Shortcut registration must not write Hosts")
      })
    let model = makeModel(hosts: hosts)
    let center = HotKeyCenter()
    let integration = XStatsCapture(defaults: defaults)
    defer { center.stop() }
    // 固定动作始终成对冲突，整个用例不占用系统快捷键。
    settings.hotKeys = [.openCalendar: key, .showProcesses: key]
    model.hostsHotKeys.setPicker(key)
    center.start(model: model, integration: integration)
    #expect(model.hostsHotKeys.conflicts == [.hostsPicker])
    #expect(model.hotKeyConflicts == [.openCalendar, .showProcesses])
    center.setPaused(true)
    #expect(model.hostsHotKeys.conflicts.isEmpty)
    center.setPaused(false)
    #expect(model.hostsHotKeys.conflicts == [.hostsPicker])

    model.isRecordingShortcut = true
    try await waitForConflicts([], model: model)
    model.isRecordingShortcut = false
    try await waitForConflicts([.hostsPicker], model: model)
    model.hostsHotKeys.setPicker(nil)
    try await waitForConflicts([], model: model)
    // 内置 Capture 在赋值前发布。这里还没让出主线程，注册计划也必须已经让出新组合键。
    model.hostsHotKeys.setPicker(other)
    #expect(
      integration.embedded.shortcuts.setShortcut(
        CaptureHotKey(code: other.keyCode, modifiers: other.modifiers, characters: other.key),
        for: .screenshot))
    #expect(model.hostsHotKeys.conflicts == [.hostsPicker])
    model.hostsHotKeys.setPicker(key)
    // 已排队的观察回调不能在停止后复活注册。
    center.stop()
    #expect(model.hotKeyConflicts.isEmpty)
    center.start(model: model, integration: integration)
    #expect(model.hostsHotKeys.conflicts == [.hostsPicker])
  }

  private func waitForConflicts(_ expected: Set<ShortcutSettingsTarget>, model: AppModel)
    async throws
  {
    let deadline = ContinuousClock.now + .seconds(2)
    while model.hostsHotKeys.conflicts != expected, ContinuousClock.now < deadline {
      try await Task.sleep(for: .milliseconds(10))
    }
    #expect(model.hostsHotKeys.conflicts == expected)
  }

  private func makeModel(hosts: HostsController) -> AppModel {
    settings.historyEnabled = false
    settings.enabledMonitoringModules = []
    return AppModel(
      settings: settings, historyURL: nil, magpieClient: UnavailableMagpieClient(),
      networkCacheDefaults: defaults, fanControl: nil, hostsController: hosts)
  }
}
