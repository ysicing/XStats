// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import CoreGraphics

/// 提醒只取前台标识、窗口边界及空闲秒数，不依赖 App 活动记录或其存储。
@MainActor final class RestReminderContext: NSObject {
  private let wellness: WellnessController
  private var observing = false
  private var idleTimer: Timer?
  private var graceUntil: TimeInterval?
  private var protected = false
  private var resetIdle = false

  init(wellness: WellnessController) {
    self.wellness = wellness
  }

  func sync() {
    let preferences = wellness.settings.wellnessPreferences
    guard wellness.settings.wellnessEnabled, !wellness.isSystemPaused,
      HealthReminderKind.allCases.contains(where: { preferences.isEnabled($0) })
    else {
      stop()
      return
    }
    if !observing {
      observing = true
      let center = NSWorkspace.shared.notificationCenter
      for name in [
        NSWorkspace.didActivateApplicationNotification,
        NSWorkspace.activeSpaceDidChangeNotification,
      ] {
        center.addObserver(self, selector: #selector(frontChanged), name: name, object: nil)
      }
      NotificationCenter.default.addObserver(
        self, selector: #selector(frontChanged),
        name: NSApplication.didChangeScreenParametersNotification,
        object: nil)
    }
    frontChanged()
  }

  func stop() {
    guard observing else { return }
    observing = false
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
    idleTimer?.invalidate()
    idleTimer = nil
    protected = false
    graceUntil = nil
    resetIdle = false
    wellness.setContextPaused(false)
  }

  @objc private func frontChanged() {
    let preferences = wellness.settings.wellnessPreferences
    let app = NSWorkspace.shared.frontmostApplication
    let excluded = app?.bundleIdentifier.map(preferences.excludedBundleIDs.contains) ?? false
    let fullScreen =
      preferences.pauseForFullScreen
      && app.map { application in
        guard application.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
          return false
        }
        let windows =
          CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
          as? [[String: Any]] ?? []
        let screens = NSScreen.screens.compactMap { screen in
          (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDisplayBounds($0.uint32Value) }
        }
        return windows.contains { window in
          guard
            (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
              == application.processIdentifier,
            (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
            let bounds = window[kCGWindowBounds as String] as? [String: Any],
            let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary)
          else { return false }
          return screens.contains { screen in
            abs(screen.minX - rect.minX) <= 2 && abs(screen.minY - rect.minY) <= 2
              && abs(screen.maxX - rect.maxX) <= 2 && abs(screen.maxY - rect.maxY) <= 2
          }
        }
      } == true
    if protected && !(excluded || fullScreen) {
      graceUntil = ProcessInfo.processInfo.systemUptime + 30
    }
    protected = excluded || fullScreen
    checkIdle()
  }

  private func checkIdle() {
    idleTimer?.invalidate()
    let idle = CGEventSource.secondsSinceLastEventType(
      .combinedSessionState, eventType: .init(rawValue: UInt32.max)!)
    let grace = max(0, (graceUntil ?? 0) - ProcessInfo.processInfo.systemUptime)
    let shouldReset = idle >= 600 && !resetIdle
    resetIdle = idle >= 600
    // 活跃时只在最早可能跨过空闲阈值时检查；离席时低频检查返回，不监听键鼠输入。
    let interval = idle >= 120 ? 15 : max(1, 120 - idle)
    let timer = Timer(timeInterval: grace > 0 ? min(interval, grace) : interval, repeats: false) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.checkIdle() }
    }
    timer.tolerance = 1
    RunLoop.main.add(timer, forMode: .common)
    idleTimer = timer
    // 恢复计时可能同步触发提醒并重新检查环境，此时替换的是已经登记的这一个定时器。
    wellness.setContextPaused(protected || grace > 0 || idle >= 120)
    if shouldReset { wellness.resetAfterIdle() }
  }
}
