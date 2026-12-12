import AppKit
import Foundation
import Localization
import Metrics
import Network
import Observation
import UserNotifications

/// 可以发系统通知的状况
public enum AlertKind: String, CaseIterable, Identifiable, Sendable {
  case cpuTemperature, cpuLoad, memoryPressure, diskSpace, networkDown, batteryHealth,
    bluetoothBattery

  public var id: String { rawValue }

  var title: String {
    switch self {
    case .cpuTemperature: tr("CPU 过热")
    case .cpuLoad: tr("CPU 持续高负载")
    case .memoryPressure: tr("内存压力严重")
    case .diskSpace: tr("磁盘空间不足")
    case .networkDown: tr("网络断开")
    case .batteryHealth: tr("电池健康度下降")
    case .bluetoothBattery: tr("蓝牙设备电量低")
    }
  }

  var detail: String {
    switch self {
    case .cpuTemperature: tr("CPU 温度持续 1 分钟高于设定值")
    case .cpuLoad: tr("CPU 总占用持续 1 分钟高于设定值，通常是某个应用卡住或在后台狂跑")
    case .memoryPressure: tr("内存压力持续 30 秒处于严重，系统开始大量换页")
    case .diskSpace: tr("启动磁盘可用空间低于 10% 或 10 GB，每 10 分钟检查一次")
    case .networkDown: tr("网络连接中断超过 20 秒，恢复后再提示一次")
    case .batteryHealth: tr("电池最大容量低于 80%，每 30 天最多提醒一次")
    case .bluetoothBattery: tr("已连接的键盘、鼠标、耳机等电量低于 15%，每 10 分钟检查一次")
    }
  }

  var symbol: String {
    switch self {
    case .cpuTemperature: "thermometer.high"
    case .cpuLoad: "cpu"
    case .memoryPressure: "memorychip"
    case .diskSpace: "internaldrive"
    case .networkDown: "wifi.slash"
    case .batteryHealth: "battery.25percent"
    case .bluetoothBattery: "dot.radiowaves.left.and.right"
    }
  }

  /// 点通知打开的页面
  var tab: PanelTab {
    switch self {
    case .cpuTemperature: .battery
    case .cpuLoad: .cpu
    case .memoryPressure: .memory
    case .diskSpace: .disk
    case .networkDown: .network
    case .batteryHealth, .bluetoothBattery: .system
    }
  }

  /// 状况持续多久才提醒
  var sustain: TimeInterval {
    switch self {
    case .cpuTemperature, .cpuLoad: 60
    case .memoryPressure: 30
    case .networkDown: 20
    case .diskSpace, .batteryHealth, .bluetoothBattery: 0
    }
  }

  /// 同一状况两次提醒的最短间隔
  var cooldown: TimeInterval {
    switch self {
    case .cpuTemperature, .cpuLoad, .memoryPressure, .networkDown: 30 * 60
    case .diskSpace, .bluetoothBattery: 6 * 60 * 60
    case .batteryHealth: 30 * 24 * 60 * 60
    }
  }
}

/// 一种状况的触发判断：持续满 sustain 秒才触发，同一段持续期内只触发一次，两次之间至少间隔 cooldown
struct AlertTracker: Equatable {
  private(set) var activeSince: Date?
  private(set) var isSustained = false
  private(set) var firedThisEpisode = false
  private(set) var lastFired: Date?

  /// 返回 true 表示现在应该发通知
  mutating func update(isActive: Bool, now: Date, sustain: TimeInterval, cooldown: TimeInterval)
    -> Bool
  {
    guard isActive else {
      activeSince = nil
      isSustained = false
      firedThisEpisode = false
      return false
    }
    let since = activeSince ?? now
    activeSince = since
    isSustained = now.timeIntervalSince(since) >= sustain
    guard !firedThisEpisode, isSustained else { return false }
    if let lastFired, now.timeIntervalSince(lastFired) < cooldown { return false }
    firedThisEpisode = true
    lastFired = now
    return true
  }
}

/// 判断各项状况并发出系统通知；点通知打开主窗口的对应页面
@MainActor
@Observable
public final class AlertController: NSObject {
  public enum Authorization: Equatable {
    case unknown, allowed, denied
  }

  public private(set) var authorization: Authorization = .unknown

  @ObservationIgnored var openTab: (PanelTab) -> Void = { _ in }
  @ObservationIgnored var openUpdates: () -> Void = {}
  @ObservationIgnored var openCalendar: () -> Void = {}
  @ObservationIgnored private let settings: AppSettings
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let submitNotification: (UNNotificationRequest) -> Void
  @ObservationIgnored private var trackers: [AlertKind: AlertTracker] = [:]
  @ObservationIgnored private var pathMonitor: NWPathMonitor?
  @ObservationIgnored private var networkNotified = false
  @ObservationIgnored private var batteryHealthLow = false
  @ObservationIgnored private var bluetoothBatteryLow = false
  @ObservationIgnored private var networkDownTask: Task<Void, Never>?
  @ObservationIgnored private var periodicTask: Task<Void, Never>?
  /// 每个蓝牙设备上次提醒的时间
  @ObservationIgnored private var bluetoothNotified: [String: Date] = [:]
  /// 读取蓝牙设备电量；应用内注入为复用 BluetoothController 的近期读数，避免重复启动 system_profiler
  @ObservationIgnored var readBluetoothDevices: () async -> [BluetoothDevice] = {
    await Task.detached(priority: .utility) { BluetoothBatteryReader.read() }.value
  }

  /// 单元测试与截图进程没有应用包标识，不能使用通知中心
  var center: UNUserNotificationCenter? {
    Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
  }

  init(
    settings: AppSettings, defaults: UserDefaults = .standard,
    authorization: Authorization = .unknown,
    submitNotification: ((UNNotificationRequest) -> Void)? = nil
  ) {
    self.settings = settings
    self.defaults = defaults
    self.authorization = authorization
    self.submitNotification =
      submitNotification ?? { request in
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().add(request)
      }
    super.init()
  }

  func start() {
    if let center {
      center.delegate = self
      // 已发布版本留下的休息横幅仍带有旧操作，启动时按标识撤回。
      let retiredBreakRequests = ["XStats.wellness", "XStats.manualBreak"]
      center.removePendingNotificationRequests(withIdentifiers: retiredBreakRequests)
      center.removeDeliveredNotifications(withIdentifiers: retiredBreakRequests)
    }
    refreshAuthorization()
    applySettings()
  }

  /// 开关变化后启动或停止网络监听与定期检查；首次打开任一提醒时请求通知权限
  func applySettings() {
    let enabled = settings.activeAlerts
    trackers = trackers.filter { enabled.contains($0.key) }
    if !enabled.contains(.batteryHealth) { batteryHealthLow = false }
    if !enabled.contains(.bluetoothBattery) { bluetoothBatteryLow = false }
    if !enabled.isEmpty, authorization == .unknown { requestAuthorization() }

    if enabled.contains(.networkDown) {
      if pathMonitor == nil { startNetworkMonitor() }
    } else {
      pathMonitor?.cancel()
      pathMonitor = nil
      networkDownTask?.cancel()
      networkNotified = false
    }

    if enabled.contains(.diskSpace) || enabled.contains(.batteryHealth)
      || enabled.contains(.bluetoothBattery)
    {
      if periodicTask == nil {
        periodicTask = Task { [weak self] in
          while !Task.isCancelled {
            await self?.checkPeriodic()
            await self?.checkBluetooth()
            try? await Task.sleep(for: .seconds(10 * 60), tolerance: .seconds(60))
          }
        }
      }
    } else {
      periodicTask?.cancel()
      periodicTask = nil
    }
  }

  // MARK: 判断

  var activeKinds: [AlertKind] {
    // 告警摘要按状况是否仍成立判断，通知冷却不会掩盖持续的异常。
    return settings.activeAlerts.filter { kind in
      switch kind {
      case .networkDown: networkNotified
      case .batteryHealth: batteryHealthLow
      case .bluetoothBattery: bluetoothBatteryLow
      default: trackers[kind]?.isSustained == true
      }
    }.sorted { $0.rawValue < $1.rawValue }
  }

  /// 每次采样后调用
  func evaluate(_ store: MetricsStore, now: Date = Date()) {
    let enabled = settings.activeAlerts
    guard !enabled.isEmpty else { return }
    if enabled.contains(.cpuTemperature),
      let cpu = store.sensors?.temperatures.first(where: { $0.group == .cpu })?.maximum
    {
      let limit = Double(settings.alertCPUTemperature)
      fireIfNeeded(
        .cpuTemperature, isActive: cpu >= limit, now: now,
        body: tr(
          "CPU 温度 \(Format.temperature(cpu, fahrenheit: settings.useFahrenheit))，已持续超过 1 分钟。可以检查高占用进程，或在“风扇”里提高风扇转速。"
        ))
    }
    if enabled.contains(.cpuLoad), let cpu = store.cpu {
      // 只在菜单栏显示时进程列表可能是很久以前采的，不在通知里点名应用，让用户打开详情看实时的
      let limit = Double(settings.alertCPULoad) / 100
      fireIfNeeded(
        .cpuLoad, isActive: cpu.total >= limit, now: now,
        body: tr("CPU 占用 \(Format.percent(cpu.total))，已持续超过 1 分钟。可以打开 CPU 详情，在“按应用汇总”里看看是哪个应用在占用。"))
    }
    if enabled.contains(.memoryPressure), let memory = store.memory {
      fireIfNeeded(
        .memoryPressure, isActive: memory.pressure == .critical, now: now,
        body: tr("可用内存只剩 \(Format.bytes(memory.available))，系统正在压缩和交换内存。关闭不用的应用可以缓解。"))
    }
  }

  private func checkPeriodic(now: Date = Date()) async {
    let enabled = settings.activeAlerts
    let readDisk = enabled.contains(.diskSpace)
    let readBattery = enabled.contains(.batteryHealth)
    guard readDisk || readBattery else { return }
    // 查询可用容量可能因 APFS 清算可清除空间耗时数秒，不能阻塞主线程
    let (disk, battery) = await Task.detached(priority: .utility) {
      (readDisk ? DiskSampler.sample() : nil, readBattery ? BatterySampler.sample() : nil)
    }.value
    guard !Task.isCancelled else { return }
    if enabled.contains(.diskSpace), settings.activeAlerts.contains(.diskSpace), let disk {
      let low =
        disk.total > 0
        && (Double(disk.available) / Double(disk.total) < 0.1 || disk.available < 10_000_000_000)
      let body =
        settings.cleanerEnabled
        ? tr(
          "“\(disk.volumeName)”只剩 \(Format.bytes(disk.available, base: .decimal)) 可用。可以用 XStats 的清理功能释放缓存。"
        )
        : tr(
          "“\(disk.volumeName)”只剩 \(Format.bytes(disk.available, base: .decimal)) 可用。请检查不再需要的文件。")
      fireIfNeeded(.diskSpace, isActive: low, now: now, body: body)
    }
    if enabled.contains(.batteryHealth), settings.activeAlerts.contains(.batteryHealth),
      let health = battery?.health
    {
      batteryHealthLow = health < 0.8
      // 冷却时间跨越重启，记在偏好设置里
      let last = defaults.object(forKey: Keys.batteryNotified) as? Date
      if batteryHealthLow,
        last.map({ now.timeIntervalSince($0) >= AlertKind.batteryHealth.cooldown }) ?? true
      {
        defaults.set(now, forKey: Keys.batteryNotified)
        send(
          .batteryHealth,
          body: tr("电池最大容量为 \(Format.percent(health))，续航会明显缩短。可以在“系统设置 › 电池”查看是否建议维修。"))
      }
    }
  }

  private func checkBluetooth(now: Date = Date()) async {
    guard settings.activeAlerts.contains(.bluetoothBattery) else { return }
    let devices = await readBluetoothDevices()
    guard !Task.isCancelled, settings.activeAlerts.contains(.bluetoothBattery) else { return }
    bluetoothBatteryLow = false
    for device in Self.connectedBluetoothDevices(devices) {
      guard let lowest = device.batteries.min(by: { $0.percent < $1.percent }), lowest.percent <= 15
      else {
        bluetoothNotified[device.id] = nil
        continue
      }
      bluetoothBatteryLow = true
      if let last = bluetoothNotified[device.id],
        now.timeIntervalSince(last) < AlertKind.bluetoothBattery.cooldown
      {
        continue
      }
      bluetoothNotified[device.id] = now
      let part = device.batteries.count > 1 ? "\(lowest.label)" : ""
      send(
        .bluetoothBattery, title: tr("\(device.name)电量低"),
        body: tr("\(device.name)\(part)只剩 \(lowest.percent)%，记得充电。"))
    }
  }

  static func connectedBluetoothDevices(_ devices: [BluetoothDevice]) -> [BluetoothDevice] {
    devices.filter(\.isConnected)
  }

  private func fireIfNeeded(
    _ kind: AlertKind, isActive: Bool, now: Date, body: @autoclosure () -> String
  ) {
    var tracker = trackers[kind] ?? AlertTracker()
    let fire = tracker.update(
      isActive: isActive, now: now, sustain: kind.sustain, cooldown: kind.cooldown)
    trackers[kind] = tracker
    if fire { send(kind, body: body()) }
  }

  private func startNetworkMonitor() {
    let monitor = NWPathMonitor()
    monitor.pathUpdateHandler = { [weak self] path in
      let satisfied = path.status == .satisfied
      Task { @MainActor in self?.networkChanged(satisfied: satisfied) }
    }
    monitor.start(queue: DispatchQueue(label: "work.12306.xstats.alerts.network"))
    pathMonitor = monitor
  }

  private func networkChanged(satisfied: Bool) {
    guard settings.activeAlerts.contains(.networkDown) else { return }
    networkDownTask?.cancel()
    if satisfied {
      if networkNotified {
        networkNotified = false
        send(.networkDown, title: tr("网络已恢复"), body: tr("网络连接已经恢复。"))
      }
      return
    }
    guard !networkNotified else { return }
    networkDownTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(AlertKind.networkDown.sustain))
      guard !Task.isCancelled, let self else { return }
      self.networkNotified = true
      Log.network.notice("网络断开超过 20 秒")
      self.send(.networkDown, body: tr("网络连接已中断超过 20 秒。可以打开网络详情查看接口与路由器状态。"))
    }
  }

  // MARK: 通知

  /// 默认开启的更新提醒在真正发现版本时才请求权限，不新增轮询或启动时弹窗。
  func notifyUpdate(version: String) async -> Bool {
    guard settings.notifyUpdates, let center else {
      Log.update.notice("更新通知不可用：通知开关关闭或通知中心不可用")
      return false
    }
    do {
      let notificationSettings = await center.notificationSettings()
      let status = notificationSettings.authorizationStatus
      // 授权并不代表开启了横幅；系统专注模式等投递限制也不能由 add 的结果判定。
      Log.update.notice(
        "更新通知系统设置 authorization=\(status.rawValue) alert=\(notificationSettings.alertSetting.rawValue) center=\(notificationSettings.notificationCenterSetting.rawValue) style=\(notificationSettings.alertStyle.rawValue)"
      )
      let granted: Bool
      if status == .notDetermined {
        granted = try await center.requestAuthorization(options: [.alert, .sound])
        Log.update.notice("更新通知授权请求结果 granted=\(granted)")
      } else {
        granted = status == .authorized || status == .provisional
      }
      authorization = granted ? .allowed : .denied
      // 等待系统授权期间用户可能关闭开关。
      guard granted, settings.notifyUpdates else {
        Log.update.notice("更新通知未发送：系统未授权或等待期间关闭了通知")
        return false
      }
      try await center.add(Self.updateNotification(version: version))
      return true
    } catch {
      let failure = error as NSError
      Log.update.error(
        "更新通知提交失败 code=\(failure.code) detail=\(String(failure.localizedDescription.prefix(1024)), privacy: .private)"
      )
      return false
    }
  }

  static func updateNotification(version: String) -> UNNotificationRequest {
    let content = UNMutableNotificationContent()
    content.title = tr("发现新版本 \(version)")
    content.body = tr("点击查看更新内容并安装。")
    content.sound = .default
    content.userInfo = ["updates": true]
    return UNNotificationRequest(
      identifier: "xstats.updateAvailable", content: content, trigger: nil)
  }

  func refreshAuthorization() {
    guard let center else { return }
    center.getNotificationSettings { [weak self] settings in
      let status = settings.authorizationStatus
      Task { @MainActor in
        switch status {
        case .authorized, .provisional: self?.authorization = .allowed
        case .denied: self?.authorization = .denied
        default: self?.authorization = .unknown
        }
      }
    }
  }

  func requestAuthorization(then action: (@MainActor () -> Void)? = nil) {
    center?.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
      Task { @MainActor in
        self?.authorization = granted ? .allowed : .denied
        if granted { action?() }
      }
    }
  }

  func openNotificationSettings() {
    let id = Bundle.main.bundleIdentifier ?? "work.12306.xstats.app"
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")
    {
      NSWorkspace.shared.open(url)
    }
  }

  /// 还没询问过权限时先请求，允许后再发
  func sendTest() {
    guard authorization != .unknown else {
      requestAuthorization { [weak self] in self?.sendTest() }
      return
    }
    guard authorization == .allowed else { return }
    let content = UNMutableNotificationContent()
    content.title = tr("XStats 通知测试")
    content.body = tr("通知可以正常显示。发生你打开的状况时，会像这样提醒你。")
    content.sound = .default
    content.userInfo = ["tab": PanelTab.settingsNotifications.rawValue]
    Log.app.notice("发送测试通知")
    submitNotification(
      UNNotificationRequest(identifier: "xstats.test", content: content, trigger: nil))
  }

  func notifyAutomation(id: UUID, title: String, body: String) {
    guard authorization == .allowed else { return }
    let content = UNMutableNotificationContent()
    content.title = String(title.prefix(60))
    content.body = String(body.prefix(200))
    content.sound = .default
    content.userInfo = ["tab": PanelTab.settingsAutomation.rawValue]
    submitNotification(
      UNNotificationRequest(
        identifier: "xstats.automation." + id.uuidString, content: content, trigger: nil))
  }

  private func send(_ kind: AlertKind, title: String? = nil, body: String) {
    guard settings.activeAlerts.contains(kind) else { return }
    Log.app.notice("发送通知：\(kind.rawValue, privacy: .public)")
    let content = UNMutableNotificationContent()
    content.title = title ?? kind.title
    content.body = body
    content.sound = .default
    content.userInfo = ["tab": kind.tab.rawValue]
    // 同一种状况用固定标识，新的提醒替换旧的，不在通知中心堆积
    submitNotification(
      UNNotificationRequest(identifier: "xstats.\(kind.rawValue)", content: content, trigger: nil))
  }

  /// 倒计时的截止回调只触发一次；采用普通通知，遵守系统勿扰与声音设置。
  func notifyCountdownCompleted() {
    guard settings.restEnabled, let center else { return }
    let content = UNMutableNotificationContent()
    content.title = tr("倒计时结束")
    content.body = tr("设定的时间已到。")
    content.sound = .default
    content.userInfo = ["tab": PanelTab.rest.rawValue]
    center.add(
      UNNotificationRequest(identifier: "XStats.countdown", content: content, trigger: nil))
  }

  private enum Keys {
    static let batteryNotified = "alertBatteryHealthNotified"
  }
}

extension AlertController: UNUserNotificationCenterDelegate {
  /// 应用在前台时也显示横幅
  nonisolated public func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }

  nonisolated public func userNotificationCenter(
    _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let request = response.notification.request
    let tab = (request.content.userInfo["tab"] as? String).flatMap(
      PanelTab.init(rawValue:))
    let updates = request.content.userInfo["updates"] as? Bool == true
    let calendar = request.identifier.hasPrefix(CalendarNotificationPlan.prefix)
    completionHandler()
    if updates {
      Task { @MainActor [weak self] in self?.openUpdates() }
      return
    }
    if calendar {
      Task { @MainActor [weak self] in self?.openCalendar() }
      return
    }
    guard let tab else { return }
    Task { @MainActor [weak self] in self?.openTab(tab) }
  }
}
