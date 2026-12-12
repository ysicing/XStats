// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Metrics
import Observation

@MainActor @Observable
final class AutomationController {
  struct Demand: Equatable {
    var cpu = false
    var battery = false
    var wifi = false
    var displays = false
  }

  let store: AutomationStore
  private(set) var demand = Demand()
  @ObservationIgnored private var engine = AutomationEngine()
  @ObservationIgnored private var perform: ((AutomationRule) async -> Void)?
  @ObservationIgnored private var running: [UUID: Task<Void, Never>] = [:]
  @ObservationIgnored private var timer: Timer?
  @ObservationIgnored private var displayObserver: NSObjectProtocol?
  @ObservationIgnored private var timeZoneObserver: NSObjectProtocol?
  @ObservationIgnored private var builtInVisible = false
  @ObservationIgnored private var paused = false

  init(defaults: UserDefaults) {
    store = AutomationStore(defaults: defaults)
  }

  func triggerStatus() -> [TriggerStatusSnapshot] {
    store.triggerStatus(nextDueAt: engine.deadline(for:))
  }

  func start(perform: @escaping (AutomationRule) async -> Void) {
    self.perform = perform
    store.onChange = { [weak self] id in
      guard let self else { return }
      running.removeValue(forKey: id)?.cancel()
      engine.invalidate(id)
      configure()
    }
    configure()
  }

  func stop() {
    store.onChange = nil
    perform = nil
    cancelPending()
    engine = AutomationEngine()
    demand = Demand()
    paused = false
  }

  func setPaused(_ value: Bool) {
    guard paused != value else { return }
    paused = value
    if value {
      cancelPending()
      engine.suspend()
    } else {
      configure()
    }
  }

  private func cancelPending() {
    timer?.invalidate()
    timer = nil
    if let displayObserver {
      NotificationCenter.default.removeObserver(displayObserver)
      self.displayObserver = nil
    }
    if let timeZoneObserver {
      NotificationCenter.default.removeObserver(timeZoneObserver)
      self.timeZoneObserver = nil
    }
    for task in running.values { task.cancel() }
    running.removeAll()
  }

  private func configure() {
    var requested = Demand()
    var needsLocalTime = false
    for rule in store.rules where rule.isEnabled {
      switch rule.condition {
      case .cpuThreshold: requested.cpu = true
      case .powerPlugged: requested.battery = true
      case .wifiSSID: requested.wifi = true
      case .displayCountChanged: requested.displays = true
      case .dailyTime: needsLocalTime = true
      }
    }
    if requested != demand { demand = requested }
    guard !paused, perform != nil else { return }
    if needsLocalTime, timeZoneObserver == nil {
      timeZoneObserver = NotificationCenter.default.addObserver(
        forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.configure() }
      }
    } else if !needsLocalTime, let timeZoneObserver {
      NotificationCenter.default.removeObserver(timeZoneObserver)
      self.timeZoneObserver = nil
    }
    if requested.displays, displayObserver == nil {
      builtInVisible = Self.hasBuiltInScreen
      displayObserver = NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.readDisplays()
          self?.schedule()
        }
      }
    } else if !requested.displays, let displayObserver {
      NotificationCenter.default.removeObserver(displayObserver)
      self.displayObserver = nil
    }
    let now = Date()
    engine.configure(
      store.rules, now: now, displayCount: requested.displays ? NSScreen.screens.count : nil)
    tick(now: now)
  }

  private static var hasBuiltInScreen: Bool {
    NSScreen.screens.contains { screen in
      guard
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
          as? CGDirectDisplayID
      else { return false }
      return CGDisplayIsBuiltin(id) != 0
    }
  }

  private func readDisplays() {
    guard !paused, demand.displays else { return }
    let count = NSScreen.screens.count
    let visible = Self.hasBuiltInScreen
    // 合盖可能只移除内屏而不休眠，此时也需要重建基线。
    if visible != builtInVisible || count == 0 {
      builtInVisible = visible
      engine.resetDisplays(to: count)
    } else {
      evaluate(.displays(count), at: .now)
    }
  }

  private func tick(now: Date) {
    // 到期时再次核对显示器，避免通知队列中尚未处理的往返变化误触发。
    if demand.displays { readDisplays() }
    evaluate(.clock, at: now)
    schedule()
  }

  private func schedule() {
    timer?.invalidate()
    timer = nil
    guard !paused, let date = engine.nextDeadline else { return }
    let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.tick(now: .now) }
    }
    timer.tolerance = 1
    self.timer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  func monitoringChanged(cpu: Bool, network: Bool) {
    if demand.cpu && !cpu { evaluate(.cpu(nil), at: .now) }
    if demand.wifi && !network { evaluate(.wifi(nil), at: .now) }
  }

  func handle(_ sample: MetricsSnapshot) {
    guard !paused, !sample.isSafetySample else { return }
    if demand.cpu { evaluate(.cpu(sample.cpu.map { $0.total * 100 }), at: sample.date) }
    if demand.battery && sample.sampledBattery {
      evaluate(.power(sample.battery?.isPluggedIn), at: sample.date)
    }
    if demand.wifi && sample.sampledSSID { evaluate(.wifi(sample.wifiSSID), at: sample.date) }
  }

  private func evaluate(_ event: AutomationEngine.Event, at now: Date) {
    guard let perform, !paused else { return }
    let fired = engine.evaluate(event, rules: store.rules, now: now)
    guard !fired.isEmpty else { return }
    store.record(fired, at: now)
    for rule in fired where running[rule.id] == nil {
      running[rule.id] = Task { [weak self] in
        guard !Task.isCancelled else { return }
        await perform(rule)
        if !Task.isCancelled { self?.running[rule.id] = nil }
      }
    }
  }
}
