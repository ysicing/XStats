// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Combine
import Localization
import Observation

/// 可以绑定全局快捷键的操作
public enum HotKeyAction: String, CaseIterable, Identifiable, Codable, Sendable {
  case toggleMainWindow, showProcesses, toggleKeepAwake, purgeMemory, openCalendar, startEyeRest
  // 追加新动作，保持现有 Carbon 编号和保存的标识不变。
  case openTimer, toggleTimerHUD, startShortBreak, startLongBreak, sleepDisplay
  case openCommandBar
  case toggleMicrophoneMute
  case nextAudioOutput
  case toggleOutputMute
  case openImageUpload, uploadClipboardImage
  case openClipboardHistory

  var requiresTimer: Bool {
    self == .openTimer || self == .toggleTimerHUD
  }

  var requiresImageUpload: Bool {
    self == .openImageUpload || self == .uploadClipboardImage
  }

  private var requiresWellness: Bool {
    self == .startEyeRest || self == .startShortBreak || self == .startLongBreak
  }

  @MainActor func isEnabled(in settings: AppSettings) -> Bool {
    (!requiresTimer || settings.restEnabled)
      && (!requiresWellness || settings.wellnessEnabled)
      && (self != .openCommandBar || settings.commandBarEnabled)
      && (self != .toggleMicrophoneMute || settings.audioEnabled)
      && (self != .nextAudioOutput || settings.audioEnabled)
      && (self != .toggleOutputMute || settings.audioEnabled)
      && (!requiresImageUpload || settings.imageUploadEnabled)
      && (self != .openClipboardHistory || settings.clipboardHistoryEnabled)
  }

  /// 展示分组独立于动作声明顺序，避免调整界面时改变 Carbon 编号。
  enum Category: CaseIterable {
    case navigation, system, timersAndBreaks

    var title: String {
      switch self {
      case .navigation: tr("窗口与导航")
      case .system: tr("系统控制")
      case .timersAndBreaks: tr("计时与休息")
      }
    }
  }

  var category: Category {
    switch self {
    case .toggleMainWindow, .showProcesses, .openCalendar, .openCommandBar,
      .openImageUpload, .uploadClipboardImage, .openClipboardHistory:
      .navigation
    case .toggleKeepAwake, .purgeMemory, .sleepDisplay, .toggleMicrophoneMute, .nextAudioOutput,
      .toggleOutputMute:
      .system
    case .startEyeRest, .openTimer, .toggleTimerHUD, .startShortBreak, .startLongBreak:
      .timersAndBreaks
    }
  }

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .toggleMainWindow: tr("显示 / 隐藏主窗口")
    case .showProcesses: tr("打开进程页")
    case .toggleKeepAwake: tr("开关防休眠")
    case .purgeMemory: tr("释放内存")
    case .openCalendar: tr("打开日历")
    case .startEyeRest: tr("开始护眼休息")
    case .openTimer: tr("打开计时弹窗")
    case .toggleTimerHUD: tr("显示 / 隐藏迷你 HUD")
    case .startShortBreak: tr("开始短休息")
    case .startLongBreak: tr("开始长休息")
    case .sleepDisplay: tr("关闭显示器")
    case .openCommandBar: tr("命令栏")
    case .toggleMicrophoneMute: tr("切换麦克风静音")
    case .nextAudioOutput: tr("切换到下一个音频输出")
    case .toggleOutputMute: tr("切换输出静音")
    case .openClipboardHistory: tr("剪贴板历史")
    case .openImageUpload: tr("图片上传")
    case .uploadClipboardImage: tr("上传剪贴板图片")
    }
  }

  func title(processesEnabled: Bool) -> String {
    self == .showProcesses && !processesEnabled ? tr("打开系统活动监视器") : title
  }

  /// Carbon 热键编号，从 1 开始
  var carbonID: UInt32 { UInt32(Self.allCases.firstIndex(of: self)! + 1) }
}

/// 一个快捷键：虚拟键码加修饰键
public struct HotKey: Codable, Equatable, Sendable {
  public var keyCode: UInt16
  /// NSEvent.ModifierFlags 的原始值，只保留 ⌃⌥⇧⌘
  public var modifiers: UInt
  /// 录制时按下的字符，用于显示
  public var key: String

  public init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, key: String) {
    self.keyCode = keyCode
    self.modifiers = modifiers.intersection([.control, .option, .shift, .command]).rawValue
    self.key = key
  }

  var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

  /// 至少带一个 ⌃、⌥ 或 ⌘，避免抢走普通按键
  var isValid: Bool { !flags.intersection([.control, .option, .command]).isEmpty }

  var display: String {
    var text = ""
    if flags.contains(.control) { text += "⌃" }
    if flags.contains(.option) { text += "⌥" }
    if flags.contains(.shift) { text += "⇧" }
    if flags.contains(.command) { text += "⌘" }
    return text + Self.keyName(keyCode: keyCode, fallback: key)
  }

  var carbonModifiers: UInt32 {
    var result: UInt32 = 0
    if flags.contains(.control) { result |= UInt32(controlKey) }
    if flags.contains(.option) { result |= UInt32(optionKey) }
    if flags.contains(.shift) { result |= UInt32(shiftKey) }
    if flags.contains(.command) { result |= UInt32(cmdKey) }
    return result
  }

  /// 同一物理组合键可因键盘布局而显示不同字符。
  var combination: UInt64 { UInt64(keyCode) << 32 | UInt64(carbonModifiers) }

  private static let functionKeys: [Int: Int] = [
    kVK_F1: 1, kVK_F2: 2, kVK_F3: 3, kVK_F4: 4, kVK_F5: 5, kVK_F6: 6,
    kVK_F7: 7, kVK_F8: 8, kVK_F9: 9, kVK_F10: 10, kVK_F11: 11, kVK_F12: 12,
    kVK_F13: 13, kVK_F14: 14, kVK_F15: 15, kVK_F16: 16,
    kVK_F17: 17, kVK_F18: 18, kVK_F19: 19, kVK_F20: 20,
  ]

  static func keyName(keyCode: UInt16, fallback: String) -> String {
    switch Int(keyCode) {
    case kVK_Space: tr("空格")
    case kVK_Return: "↩"
    case kVK_ANSI_KeypadEnter: "⌤"
    case kVK_ANSI_KeypadClear: "⌧"
    case kVK_Tab: "⇥"
    case kVK_Delete: "⌫"
    case kVK_ForwardDelete: "⌦"
    case kVK_Escape: "⎋"
    case kVK_Help: tr("帮助")
    case kVK_Home: "↖"
    case kVK_End: "↘"
    case kVK_PageUp: "⇞"
    case kVK_PageDown: "⇟"
    case kVK_LeftArrow: "←"
    case kVK_RightArrow: "→"
    case kVK_UpArrow: "↑"
    case kVK_DownArrow: "↓"
    default:
      // F1–F20 的虚拟键码不连续，逐个对照
      functionKeys[Int(keyCode)].map { "F\($0)" } ?? fallback.uppercased()
    }
  }
}

struct HotKeyRegistrationPlan {
  let bindings: [ShortcutSettingsTarget: HotKey]
  let conflicts: Set<ShortcutSettingsTarget>

  init(_ configured: [ShortcutSettingsTarget: HotKey]) {
    let duplicates = Self.duplicates(in: configured)
    conflicts = duplicates
    bindings = configured.filter { target, key in
      target != .captureScreenshot && target != .captureRecording
        && key.isValid && !duplicates.contains(target)
    }
  }

  static func duplicates<T: Hashable>(in bindings: [T: HotKey]) -> Set<T> {
    let groups = Dictionary(grouping: bindings, by: { $0.value.combination })
    return Set(groups.values.filter { $0.count > 1 }.flatMap { $0.map(\.key) })
  }
}

/// 用 Carbon 注册系统级快捷键。Capture 自行注册，其配置仅参与冲突检查。
@MainActor
final class HotKeyCenter {
  private typealias Registration = (id: UInt32, combination: UInt64, reference: EventHotKeyRef)
  private var registrations: [ShortcutSettingsTarget: Registration] = [:]
  private(set) var targets: [UInt32: ShortcutSettingsTarget] = [:]
  private var handler: EventHandlerRef?
  private var nextHostsID: UInt32 = 0x8000_0000
  private weak var model: AppModel?
  private var captureIntegration: XStatsCapture?
  private var session: UUID?
  private var captureChanges: AnyCancellable?
  private var activation: Task<Void, Never>?
  private var paused = false
  var onAction: (HotKeyAction) -> Void = { _ in }

  func start(model: AppModel, integration: XStatsCapture = .shared) {
    stop()
    self.model = model
    model.hostsHotKeys.reserveKey = { [weak self] key, target in
      self?.register(key, for: target) == true
    }
    captureIntegration = integration
    let session = UUID()
    self.session = session
    let shortcuts = integration.embedded.shortcuts
    // Capture 在主线程发布新值后立即启用内置版。须用发布值同步让出组合键，
    // 等下一轮主队列才释放会导致 Capture 首次注册整组失败。
    captureChanges = Publishers.CombineLatest3(
      integration.$prefersStandalone, shortcuts.$screenshotKey, shortcuts.$recordingKey
    )
    .dropFirst()
    .sink { [weak self] standalone, screenshot, recording in
      guard let self, self.session == session, let model = self.model else { return }
      guard !model.isRecordingShortcut else {
        self.apply(HotKeyRegistrationPlan([:]))
        return
      }
      let editor = ShortcutSettingsEditor(model: model, integration: integration)
      self.apply(
        editor.registrationPlan(
          screenshot: standalone ? nil : screenshot, recording: standalone ? nil : recording))
    }
    observe(model, session: session)
  }

  private func plan(for model: AppModel) -> HotKeyRegistrationPlan {
    guard !model.isRecordingShortcut, let captureIntegration else {
      return HotKeyRegistrationPlan([:])
    }
    return ShortcutSettingsEditor(model: model, integration: captureIntegration).registrationPlan()
  }

  private func observe(_ model: AppModel, session: UUID) {
    let (plan, knownIDs) = withObservationTracking {
      // 录制期间也观察加载状态，读取完成且无错误时才能确认绑定的方案已删除。
      let knownIDs =
        model.settings.hostsEnabled && !model.hostsHotKeys.profiles.isEmpty
          && model.hosts.isLoaded && model.hosts.errorMessage == nil
        ? Set(model.hosts.profiles.map(\.id)) : nil
      return (self.plan(for: model), knownIDs)
    } onChange: { [weak self, weak model] in
      Task { @MainActor in
        guard let self, let model, self.session == session else { return }
        self.observe(model, session: session)
      }
    }
    if let knownIDs { model.hostsHotKeys.removeMissingProfiles(keeping: knownIDs) }
    apply(plan)
  }

  private func reload() {
    guard let model else { return }
    apply(plan(for: model))
  }

  func setPaused(_ value: Bool) {
    guard paused != value else { return }
    paused = value
    reload()
  }

  func stop() {
    model?.hostsHotKeys.reserveKey = nil
    session = nil
    captureChanges = nil
    captureIntegration = nil
    activation?.cancel()
    activation = nil
    apply(HotKeyRegistrationPlan([:]))
    model = nil
    paused = false
  }

  private func apply(_ plan: HotKeyRegistrationPlan) {
    let bindings = paused ? [:] : plan.bindings
    if paused || model?.isRecordingShortcut == true || model?.settings.hostsEnabled == false {
      activation?.cancel()
    }
    for (target, old) in registrations where bindings[target]?.combination != old.combination {
      UnregisterEventHotKey(old.reference)
      targets[old.id] = nil
      registrations[target] = nil
    }
    var failed = paused ? [] : plan.conflicts
    for (target, hotKey) in bindings where registrations[target] == nil {
      if !register(hotKey, for: target) { failed.insert(target) }
    }
    if registrations.isEmpty, let handler {
      RemoveEventHandler(handler)
      self.handler = nil
    }
    guard let model else { return }
    var fixedConflicts: Set<HotKeyAction> = []
    var hostsConflicts: Set<ShortcutSettingsTarget> = []
    for target in failed {
      switch target {
      case .action(let action): fixedConflicts.insert(action)
      case .hostsPicker, .hostsProfile: hostsConflicts.insert(target)
      case .captureScreenshot, .captureRecording: break
      }
    }
    if model.hotKeyConflicts != fixedConflicts { model.hotKeyConflicts = fixedConflicts }
    if model.hostsHotKeys.conflicts != hostsConflicts {
      model.hostsHotKeys.conflicts = hostsConflicts
    }
  }

  /// 编辑时直接取得正式注册。候选键被占用时，旧注册和本机绑定都仍然有效。
  private func register(_ key: HotKey, for target: ShortcutSettingsTarget) -> Bool {
    guard !paused, session != nil else { return false }
    let old = registrations[target]
    if old?.combination == key.combination { return true }
    let carbonID: UInt32
    let options: OptionBits
    switch target {
    case .action(let action):
      carbonID = action.carbonID
      options = 0
    case .hostsPicker, .hostsProfile:
      // 换键时旧事件可能仍在队列中，只有新编号能触发本次绑定。
      guard nextHostsID < .max else { return false }
      nextHostsID += 1
      carbonID = nextHostsID
      options = UInt32(kEventHotKeyExclusive)
    case .captureScreenshot, .captureRecording: return false
    }
    installHandlerIfNeeded()
    guard let handler else { return false }
    var reference: EventHotKeyRef?
    let status = RegisterEventHotKey(
      UInt32(key.keyCode), key.carbonModifiers,
      EventHotKeyID(signature: Self.signature, id: carbonID),
      GetApplicationEventTarget(), options, &reference)
    guard status == noErr, let reference else {
      if registrations.isEmpty {
        RemoveEventHandler(handler)
        self.handler = nil
      }
      return false
    }
    if let old {
      UnregisterEventHotKey(old.reference)
      targets[old.id] = nil
    }
    registrations[target] = (carbonID, key.combination, reference)
    targets[carbonID] = target
    return true
  }

  static func duplicateActions(in bindings: [HotKeyAction: HotKey]) -> Set<HotKeyAction> {
    HotKeyRegistrationPlan.duplicates(in: bindings)
  }

  private static let signature: OSType = 0x4F50_5354  // "OPST"

  private func installHandlerIfNeeded() {
    guard handler == nil else { return }
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, context -> OSStatus in
        var id = EventHotKeyID()
        let status = GetEventParameter(
          event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
          nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
        guard status == noErr, id.signature == HotKeyCenter.signature, let context
        else { return OSStatus(eventNotHandledErr) }
        return MainActor.assumeIsolated {
          let center = Unmanaged<HotKeyCenter>.fromOpaque(context).takeUnretainedValue()
          guard let target = center.targets[id.id] else { return OSStatus(eventNotHandledErr) }
          center.perform(target)
          return noErr
        }
      }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
  }

  private func perform(_ target: ShortcutSettingsTarget) {
    guard !paused, model?.isRecordingShortcut != true else { return }
    switch target {
    case .action(let action): onAction(action)
    case .hostsPicker:
      guard let model, model.settings.hostsEnabled, let saved = model.hostsHotKeys.picker,
        saved.combination == registrations[target]?.combination
      else { return }
      model.openHosts(.picker)
    case .hostsProfile(let id):
      guard model?.settings.hostsEnabled == true else { return }
      activation?.cancel()
      activation = Task { @MainActor [weak self] in
        guard !Task.isCancelled, let self, !self.paused, let model = self.model,
          let saved = model.hostsHotKeys.profiles[id],
          saved.combination == self.registrations[target]?.combination
        else { return }
        await Self.activateProfile(id, model: model)
      }
    case .captureScreenshot, .captureRecording: break
    }
  }

  static func activateProfile(_ id: UUID, model: AppModel) async {
    guard !Task.isCancelled, model.settings.hostsEnabled, !model.isRecordingShortcut else { return }
    let hosts = model.hosts
    if !hosts.isLoaded {
      let binding = model.hostsHotKeys.profiles[id]?.combination
      await hosts.waitUntilLoaded()
      guard !Task.isCancelled, model.settings.hostsEnabled, !model.isRecordingShortcut,
        model.hostsHotKeys.profiles[id]?.combination == binding
      else { return }
    }
    guard hosts.profiles.contains(where: { $0.id == id }) else { return }
    await hosts.activate(.profile(id))
    guard !Task.isCancelled, model.settings.hostsEnabled, !model.isRecordingShortcut,
      model.hosts.errorMessage != nil
    else {
      return
    }
    model.openHosts(.picker)
  }

  isolated deinit {
    stop()
  }
}

/// 多行录制器共用单一所有者，切换行时先撤销旧监听，再接收新的组合键。
@MainActor final class ShortcutRecordingSession {
  static let shared = ShortcutRecordingSession()
  private var owner: UUID?
  private var stopOwner: (() -> Void)?
  func begin(_ id: UUID, stop: @escaping () -> Void) {
    cancel()
    owner = id
    stopOwner = stop
  }
  func end(_ id: UUID) {
    guard owner == id else { return }
    owner = nil
    stopOwner = nil
  }
  func cancel() {
    let stop = stopOwner
    owner = nil
    stopOwner = nil
    stop?()
  }
}
