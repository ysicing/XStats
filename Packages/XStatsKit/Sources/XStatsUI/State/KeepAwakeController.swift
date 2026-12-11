import Foundation
import IOKit.pwr_mgt
import Localization
import Metrics
import Observation

@MainActor
protocol SleepControlClient: AnyObject {
  func setSleepDisabled(_ disabled: Bool) async -> String?
}

extension HelperClient: SleepControlClient {}

@MainActor
@Observable
public final class KeepAwakeController {
  public enum Mode: String, CaseIterable, Identifiable {
    case display, system

    public var id: String { rawValue }

    var title: String {
      switch self {
      case .display: tr("屏幕保持常亮")
      case .system: tr("仅系统不休眠")
      }
    }

    var subtitle: String {
      switch self {
      case .display: tr("屏幕和系统都不会因闲置而关闭或休眠")
      case .system: tr("屏幕可按设置关闭，下载、编译等后台任务继续运行")
      }
    }

    /// IOPMLib 中的 CFSTR 宏无法直接导入 Swift，这里使用其字符串值
    var assertionType: String {
      switch self {
      case .display: "PreventUserIdleDisplaySleep"
      case .system: "PreventUserIdleSystemSleep"
      }
    }
  }

  public enum Duration: Int, CaseIterable, Identifiable {
    case minutes15 = 15
    case hour1 = 60
    case hours2 = 120
    case hours4 = 240
    case hours5 = 300
    case hours8 = 480
    case hours12 = 720
    case unlimited = 0

    public var id: Int { rawValue }

    var title: String {
      switch self {
      case .minutes15: tr("15 分钟")
      case .hour1: tr("1 小时")
      case .hours2: tr("2 小时")
      case .hours4: tr("4 小时")
      case .hours5: tr("5 小时")
      case .hours8: tr("8 小时")
      case .hours12: tr("12 小时")
      case .unlimited: tr("不限")
      }
    }
  }

  public private(set) var isActive = false
  public private(set) var mode: Mode = .display
  public private(set) var duration: Duration = .unlimited
  public private(set) var endDate: Date?
  /// 用户是否希望合盖后继续运行
  public private(set) var lidClosedRequested = false
  /// 辅助工具是否已实际关闭系统睡眠
  public private(set) var lidClosedActive = false
  public private(set) var notice: String?
  public private(set) var noticeIsError = false

  @ObservationIgnored private var assertionID: IOPMAssertionID = 0
  @ObservationIgnored private var expiryTask: Task<Void, Never>?
  @ObservationIgnored private var lidModeTask: Task<Void, Never>?
  @ObservationIgnored private var restorationRetryTask: Task<Void, Never>?
  @ObservationIgnored private var sleepStateUncertain = false
  @ObservationIgnored private var forceLidMode = false
  @ObservationIgnored private var sleepDisableInFlight = false
  @ObservationIgnored private var lastIsPluggedIn: Bool?
  @ObservationIgnored private let helper: any SleepControlClient
  @ObservationIgnored private let settings: AppSettings
  @ObservationIgnored private let restorationRetryDelays: [Swift.Duration]

  var requiresTerminationRestoration: Bool {
    lidClosedActive || sleepStateUncertain || sleepDisableInFlight
  }

  init(
    helper: any SleepControlClient, settings: AppSettings,
    restorationRetryDelays: [Swift.Duration] = [.seconds(2), .seconds(5), .seconds(15)]
  ) {
    self.helper = helper
    self.settings = settings
    self.restorationRetryDelays = restorationRetryDelays
  }

  func setActive(_ active: Bool) async {
    active ? await start() : await stop(reason: nil)
  }

  func setMode(_ newMode: Mode) {
    mode = newMode
    if isActive { takeAssertion() }
  }

  func setDuration(_ newDuration: Duration) {
    duration = newDuration
    if isActive { scheduleExpiry() }
  }

  func setLidClosed(_ requested: Bool) async {
    lidClosedRequested = requested
    guard isActive else { return }
    await applyLidMode()
  }

  func start() async {
    lastIsPluggedIn = nil
    isActive = true
    notice = nil
    takeAssertion()
    scheduleExpiry()
    if lidClosedRequested { await applyLidMode() }
  }

  func stop(reason: String?) async {
    endSession()
    await restoreSleepAfterStop(reason: reason)
  }

  private func endSession() {
    isActive = false
    endDate = nil
    expiryTask?.cancel()
    releaseAssertion()
  }

  private func restoreSleepAfterStop(reason: String?) async {
    await applyLidMode()
    if !isActive, !requiresTerminationRestoration, let reason {
      show(reason, isError: false)
    }
  }

  /// 连接恢复后重发仍需要的合盖设置，或补做未确认成功的睡眠恢复。
  func reapply() async {
    if isActive, lidClosedRequested {
      forceLidMode = true
      await applyLidMode()
    } else if requiresTerminationRestoration {
      await retrySleepRestoration()
    }
  }

  /// 拔电与低电量只结束当前会话；仅拔电规则需要先建立电源基线，不自动恢复。
  @discardableResult
  func evaluateBattery(_ battery: BatteryStatus?) -> Task<Void, Never>? {
    guard let battery else { return nil }
    let unplugged = lastIsPluggedIn == true && !battery.isPluggedIn
    lastIsPluggedIn = isActive && settings.keepAwakeStopOnUnplug ? battery.isPluggedIn : nil
    let lowBattery =
      !battery.isPluggedIn
      && battery.level * 100 < Double(settings.lidModeBatteryFloor)
    let stopOnUnplug = settings.keepAwakeStopOnUnplug && unplugged
    if isActive, stopOnUnplug || (settings.keepAwakeStopOnLowBattery && lowBattery) {
      let reason =
        stopOnUnplug
        ? tr("已拔掉电源，防休眠已关闭")
        : tr("电量低于 \(settings.lidModeBatteryFloor)%，防休眠已关闭")
      // 先同步释放断言，异步恢复合盖设置不能延后停止新开启的会话。
      endSession()
      return Task {
        await restoreSleepAfterStop(reason: reason)
      }
    }
    // 未启用低电量停止时，保留原有只关闭合盖运行的保护。
    guard isActive, lidClosedRequested, lidClosedActive, lowBattery else { return nil }
    lidClosedRequested = false
    return Task {
      await applyLidMode()
      guard !lidClosedRequested, !requiresTerminationRestoration else { return }
      show(tr("电量低于 \(settings.lidModeBatteryFloor)%，已关闭合盖运行"), isError: false)
    }
  }

  /// 退出应用时释放电源断言（合盖设置由 HelperClient 同步恢复）
  func releaseForTermination() {
    endSession()
    cancelRestorationRetry()
  }

  private func applyLidMode() async {
    if let lidModeTask {
      await lidModeTask.value
    } else {
      let task = Task { await synchronizeLidMode() }
      lidModeTask = task
      await task.value
    }
  }

  /// Helper 写入不能随调用方取消而丢弃；旧请求完成后继续收敛到最新需求。
  private func synchronizeLidMode() async {
    defer { lidModeTask = nil }
    while true {
      let wanted = isActive && lidClosedRequested
      guard forceLidMode || sleepStateUncertain || wanted != lidClosedActive else { return }
      if wanted { cancelRestorationRetry() }
      forceLidMode = false
      sleepDisableInFlight = wanted
      let error = await helper.setSleepDisabled(wanted)
      sleepDisableInFlight = false
      if let error {
        sleepStateUncertain = true
        show(error, isError: true)
        if wanted != (isActive && lidClosedRequested) { continue }
        if wanted {
          lidClosedRequested = lidClosedActive
          if !lidClosedActive { continue }
        } else {
          scheduleRestorationRetry()
        }
        return
      }
      lidClosedActive = wanted
      sleepStateUncertain = false
      if !wanted { cancelRestorationRetry() }
    }
  }

  private func scheduleRestorationRetry() {
    guard restorationRetryTask == nil else { return }
    let delays = restorationRetryDelays
    restorationRetryTask = Task { [weak self] in
      // 恢复操作幂等。短暂故障由有限次重试处理，之后仍保留责任并在 Helper 重连时补发。
      for delay in delays {
        do { try await Task.sleep(for: delay) } catch { return }
        guard let self, self.sleepStateUncertain, !(self.isActive && self.lidClosedRequested)
        else { break }
        await self.retrySleepRestoration()
        guard !Task.isCancelled else { return }
      }
      self?.restorationRetryTask = nil
    }
  }

  private func cancelRestorationRetry() {
    restorationRetryTask?.cancel()
    restorationRetryTask = nil
  }

  private func retrySleepRestoration() async {
    let previousNotice = notice
    await applyLidMode()
    if !requiresTerminationRestoration, notice == previousNotice {
      notice = nil
      noticeIsError = false
    }
  }

  private func takeAssertion() {
    releaseAssertion()
    var id: IOPMAssertionID = 0
    let result = IOPMAssertionCreateWithName(
      mode.assertionType as CFString,
      IOPMAssertionLevel(kIOPMAssertionLevelOn),
      tr("XStats 防休眠") as CFString,
      &id)
    if result == kIOReturnSuccess {
      assertionID = id
    } else {
      show(tr("无法创建电源断言（\(result)）"), isError: true)
    }
  }

  private func releaseAssertion() {
    guard assertionID != 0 else { return }
    IOPMAssertionRelease(assertionID)
    assertionID = 0
  }

  private func scheduleExpiry() {
    expiryTask?.cancel()
    guard duration != .unlimited else {
      endDate = nil
      return
    }
    let end = Date().addingTimeInterval(TimeInterval(duration.rawValue * 60))
    endDate = end
    expiryTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
      guard !Task.isCancelled else { return }
      await self?.stop(reason: tr("已到设定时间，防休眠已关闭"))
    }
  }

  private func show(_ message: String, isError: Bool) {
    if isError {
      Log.power.error("\(message, privacy: .public)")
    } else {
      Log.power.info("\(message, privacy: .public)")
    }
    notice = message
    noticeIsError = isError
  }
}
