// SPDX-License-Identifier: AGPL-3.0-or-later

import CaptureUI
import Localization
import SwiftUI

extension HotKey {
  fileprivate init(captureKey: CaptureHotKey) {
    self.init(
      keyCode: captureKey.code, modifiers: .init(rawValue: captureKey.modifiers),
      key: captureKey.characters)
  }
}

enum ShortcutSettingsTarget: Hashable {
  case action(HotKeyAction)
  case captureScreenshot, captureRecording
  case hostsPicker
  case hostsProfile(UUID)

  /// 固定动作清单。Hosts 一组按本机方案库单独加入。
  static var all: [Self] {
    HotKeyAction.allCases.map(Self.action) + [.captureScreenshot, .captureRecording]
  }

  @MainActor func title(model: AppModel) -> String {
    switch self {
    case .action(let action): action.title(processesEnabled: model.settings.processesEnabled)
    case .captureScreenshot: tr("截图快捷键")
    case .captureRecording: tr("录屏快捷键")
    case .hostsPicker: tr("打开 Hosts 选择器")
    case .hostsProfile(let id): model.hosts.title(for: .profile(id))
    }
  }
}

@MainActor
struct ShortcutSettingsEditor {
  let settings: AppSettings
  let capture: CaptureShortcuts
  let includesCapture: Bool
  let hosts: HostsHotKeys
  let profileIDs: () -> [UUID]?

  init(
    settings: AppSettings, capture: CaptureShortcuts, includesCapture: Bool = true,
    hosts: HostsHotKeys? = nil, profileIDs: @escaping () -> [UUID]? = { [] }
  ) {
    self.settings = settings
    self.capture = capture
    self.includesCapture = includesCapture
    self.hosts = hosts ?? HostsHotKeys(defaults: settings.hostsDefaults)
    self.profileIDs = profileIDs
  }

  init(model: AppModel, integration: XStatsCapture) {
    self.init(
      settings: model.settings, capture: integration.embedded.shortcuts,
      includesCapture: !integration.prefersStandalone, hosts: model.hostsHotKeys,
      profileIDs: { model.hosts.isLoaded ? model.hosts.profiles.map(\.id) : nil })
  }

  func key(for target: ShortcutSettingsTarget) -> HotKey? {
    let key: CaptureHotKey?
    switch target {
    case .action(let action): return settings.hotKeys[action]
    case .hostsPicker: return hosts.picker
    case .hostsProfile(let id): return hosts.profiles[id]
    case .captureScreenshot: key = capture.screenshotKey
    case .captureRecording: key = capture.recordingKey
    }
    return key.map(HotKey.init(captureKey:))
  }

  private var configuredHostsTargets: [ShortcutSettingsTarget] {
    guard settings.hostsEnabled else { return [] }
    var targets: [ShortcutSettingsTarget] = [.hostsPicker]
    if !hosts.profiles.isEmpty {
      // 启动时先注册已保存的组合键，按键触发后等方案库读完再核对目标。
      let ids = profileIDs() ?? Array(hosts.profiles.keys)
      targets += ids.map(ShortcutSettingsTarget.hostsProfile)
    }
    return targets
  }

  func conflict(
    for key: HotKey?, excluding target: ShortcutSettingsTarget,
    actionBindings: [HotKeyAction: HotKey]? = nil
  ) -> ShortcutSettingsTarget? {
    guard let key else { return nil }
    var targets =
      includesCapture
      ? ShortcutSettingsTarget.all : HotKeyAction.allCases.map(ShortcutSettingsTarget.action)
    targets += configuredHostsTargets
    return targets.first { other in
      guard other != target else { return false }
      let existing: HotKey?
      if case .action(let action) = other, let actionBindings {
        existing = actionBindings[action]
      } else {
        existing = self.key(for: other)
      }
      return existing?.combination == key.combination
    }
  }

  @discardableResult
  func set(_ key: HotKey?, for target: ShortcutSettingsTarget) -> Bool {
    assign(key, to: target) == nil
  }

  enum Rejection: Equatable {
    case duplicate(ShortcutSettingsTarget)
    case occupied, invalid

    @MainActor func message(model: AppModel) -> String {
      switch self {
      case .duplicate(let other): tr("与「\(other.title(model: model))」的快捷键重复")
      case .occupied: tr("这个快捷键已被其他应用或系统占用，请换一个")
      case .invalid: tr("快捷键无效或已被占用，原设置已保留。")
      }
    }
  }

  func assign(_ key: HotKey?, to target: ShortcutSettingsTarget) -> Rejection? {
    guard key?.isValid != false else { return .invalid }
    if let other = conflict(for: key, excluding: target) { return .duplicate(other) }
    switch target {
    case .hostsPicker, .hostsProfile:
      guard settings.hostsEnabled else { return .invalid }
      if case .hostsProfile(let id) = target, profileIDs()?.contains(id) != true { return .invalid }
      if let key {
        guard let reserve = hosts.reserveKey else { return .invalid }
        guard reserve(key, target) else { return .occupied }
      }
      if case .hostsProfile(let id) = target {
        hosts.setProfile(key, for: id)
      } else {
        hosts.setPicker(key)
      }
    case .action(let action):
      settings.hotKeys[action] = key
    case .captureScreenshot, .captureRecording:
      let captureKey = key.map {
        CaptureHotKey(code: $0.keyCode, modifiers: $0.modifiers, characters: $0.key)
      }
      guard
        capture.setShortcut(captureKey, for: target == .captureScreenshot ? .screenshot : .record)
      else { return .invalid }
    }
    return nil
  }

  func mergingImageUploadShortcuts(_ incoming: [HotKeyAction: HotKey]) -> (
    keys: [HotKeyAction: HotKey], rejected: [HotKeyAction: Rejection]
  ) {
    let local = settings.hotKeys
    var keys = local
    var rejected: [HotKeyAction: Rejection] = [:]
    for action in HotKeyAction.allCases where action.requiresImageUpload {
      guard let key = incoming[action] else {
        keys[action] = nil
        continue
      }
      if !key.isValid {
        rejected[action] = .invalid
      } else if let other =
        conflict(for: key, excluding: .action(action), actionBindings: local)
        ?? conflict(for: key, excluding: .action(action), actionBindings: keys)
      {
        // 同批同步不能把本机已用的组合键改作另一项操作。
        rejected[action] = .duplicate(other)
      } else {
        keys[action] = key
      }
    }
    return (keys, rejected)
  }

  /// 方案库加载后，Carbon 只保留仍然存在的方案快捷键。
  func registrationPlan() -> HotKeyRegistrationPlan {
    registrationPlan(
      screenshot: includesCapture ? capture.screenshotKey : nil,
      recording: includesCapture ? capture.recordingKey : nil)
  }

  func registrationPlan(screenshot: CaptureHotKey?, recording: CaptureHotKey?)
    -> HotKeyRegistrationPlan
  {
    var bindings: [ShortcutSettingsTarget: HotKey] = [:]
    for (action, key) in settings.hotKeys where action.isEnabled(in: settings) {
      bindings[.action(action)] = key
    }
    for target in configuredHostsTargets {
      bindings[target] = key(for: target)
    }
    bindings[.captureScreenshot] = screenshot.map(HotKey.init(captureKey:))
    bindings[.captureRecording] = recording.map(HotKey.init(captureKey:))
    return HotKeyRegistrationPlan(bindings)
  }
}

struct ShortcutSettingsPage: View {
  @Environment(AppModel.self) private var model
  @ObservedObject private var integration: XStatsCapture

  init(integration: XStatsCapture = .shared) {
    self.integration = integration
  }

  var body: some View {
    ScrollViewReader { proxy in
      SettingsTabPage {
        HotKeySettings(integration: integration)
      }
      .onAppear {
        if let target = model.shortcutSettingsTarget { proxy.scrollTo(target, anchor: .center) }
      }
      .onChange(of: model.shortcutSettingsTarget) { _, target in
        if let target { proxy.scrollTo(target, anchor: .center) }
      }
      .onDisappear { model.shortcutSettingsTarget = nil }
    }
  }
}

struct HotKeySettings: View {
  @Environment(AppModel.self) private var model
  @ObservedObject private var integration: XStatsCapture
  @ObservedObject private var workspace: CaptureWorkspace
  @ObservedObject private var capture: CaptureShortcuts

  init(integration: XStatsCapture = .shared) {
    self.integration = integration
    workspace = integration.embedded
    capture = integration.embedded.shortcuts
  }

  private var editor: ShortcutSettingsEditor {
    ShortcutSettingsEditor(model: model, integration: integration)
  }

  var body: some View {
    Text(tr("全局快捷键（在任何应用中都能使用，需要包含 ⌘、⌥ 或 ⌃）"))
      .dsFont(.xs, weight: .medium).foregroundStyle(DS.Palette.textSecondary)
      .fixedSize(horizontal: false, vertical: true)
    ForEach(HotKeyAction.Category.allCases, id: \.self) { category in
      SettingsGroup(caption: category.title) {
        ForEach(
          Array(HotKeyAction.allCases.filter { $0.category == category }.enumerated()),
          id: \.element
        ) { index, action in
          shortcutRow(.action(action), showsDivider: index > 0)
        }
      }
    }
    if model.settings.hostsEnabled {
      SettingsGroup(caption: tr("Hosts 方案")) {
        shortcutRow(.hostsPicker, showsDivider: false)
        ForEach(model.hosts.profiles, id: \.id) { profile in
          shortcutRow(.hostsProfile(profile.id), title: profile.name, showsDivider: true)
        }
      }
    }
    SettingsGroup(caption: tr("截图与录屏")) {
      if integration.prefersStandalone {
        GroupRow(showsDivider: false) {
          SettingRow(
            title: "XStats Capture",
            subtitle: tr("独立版快捷键请在 XStats Capture 的设置中管理。")
          ) {
            Button(tr("打开独立版")) { Task { await integration.openStandalone() } }
              .buttonStyle(DSButtonStyle(kind: .secondary))
              .disabled(integration.isOpening)
          }
          if let issue = integration.issue {
            Text(issue.message).dsFont(.xs).foregroundStyle(DS.Palette.error)
          }
        }
        .id(ShortcutSettingsTarget.captureScreenshot)
      } else {
        shortcutRow(.captureScreenshot, showsDivider: false)
        shortcutRow(.captureRecording, showsDivider: true)
      }
    }
  }

  private func shortcutRow(
    _ target: ShortcutSettingsTarget, title: String? = nil, showsDivider: Bool
  ) -> some View {
    GroupRow(showsDivider: showsDivider) {
      ShortcutAssignmentRow(
        target: target, title: title ?? target.title(model: model), editor: editor,
        captureEnabled: workspace.enabled)
    }
    .background(
      model.shortcutSettingsTarget == target ? DS.Palette.primary.opacity(0.08) : .clear,
      in: RoundedRectangle(cornerRadius: DS.Radius.md)
    )
    .id(target)
  }
}

/// Hosts 编辑器和快捷键设置共用录制、重复校验及失败提示。
struct HostsProfileShortcutRow: View {
  @Environment(AppModel.self) private var model
  @ObservedObject private var integration = XStatsCapture.shared
  @ObservedObject private var capture = XStatsCapture.workspace.shortcuts
  let profileID: UUID

  init(profileID: UUID) { self.profileID = profileID }

  var body: some View {
    if model.settings.hostsEnabled {
      ShortcutAssignmentRow(
        target: .hostsProfile(profileID), title: tr("快捷键"),
        editor: ShortcutSettingsEditor(model: model, integration: integration)
      )
      .id(profileID)
    }
  }
}

private struct ShortcutAssignmentRow: View {
  @Environment(AppModel.self) private var model
  let target: ShortcutSettingsTarget
  let title: String
  let editor: ShortcutSettingsEditor
  let captureEnabled: Bool
  @State private var rejected: ShortcutSettingsEditor.Rejection?

  init(
    target: ShortcutSettingsTarget, title: String, editor: ShortcutSettingsEditor,
    captureEnabled: Bool = false
  ) {
    self.target = target
    self.title = title
    self.editor = editor
    self.captureEnabled = captureEnabled
  }

  private var subtitle: String? {
    if let rejected { return rejected.message(model: model) }
    if let other = editor.conflict(for: editor.key(for: target), excluding: target) {
      return tr("与「\(other.title(model: model))」的快捷键重复")
    }
    switch target {
    case .action(let action):
      if let rejected = model.imageUploadShortcutRejections[action] {
        return rejected.message(model: model)
      }
      if model.hotKeyConflicts.contains(action) {
        return tr("这个快捷键已被其他应用或系统占用，请换一个")
      }
      if !action.isEnabled(in: model.settings) { return tr("功能未启用，启用后生效") }
      return action == .showProcesses
        ? tr("进程功能开启时打开 XStats 进程页，关闭时打开系统活动监视器。") : nil
    case .hostsPicker, .hostsProfile:
      return editor.hosts.conflicts.contains(target) ? tr("这个快捷键已被其他应用或系统占用，请换一个") : nil
    case .captureScreenshot, .captureRecording:
      if editor.capture.conflict { return tr("快捷键无效或已被占用，原设置已保留。") }
      return captureEnabled ? nil : tr("功能未启用，启用后生效")
    }
  }

  var body: some View {
    SettingRow(title: title, subtitle: subtitle) {
      ShortcutRecorder(
        actionTitle: title,
        hotKey: Binding(
          get: { editor.key(for: target) },
          set: {
            rejected = editor.assign($0, to: target)
            if rejected == nil, case .action(let action) = target, action.requiresImageUpload {
              model.imageUploadShortcutRejections[action] = nil
            }
          }),
        captureShortcuts: editor.capture)
    }
  }
}
