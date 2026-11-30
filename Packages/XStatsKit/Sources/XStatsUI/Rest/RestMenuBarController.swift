// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

/// 计时弹窗与休息菜单各自关联菜单栏入口，读数刷新跟随实际展示。
@MainActor
final class RestMenuBarController: NSObject {
  private let model: AppModel
  private let windows: RestWindowController
  private let prepareToShow: () -> Void
  private var timerItem: NSStatusItem?
  private var wellnessItem: NSStatusItem?
  private var panel: StatusPanel?
  private var panelWidth: CGFloat?
  private var renderedTimerSymbol: String?
  private var renderedWellnessSymbol: String?
  var isPresented: Bool { panel?.isVisible == true }

  init(model: AppModel, windows: RestWindowController, prepareToShow: @escaping () -> Void) {
    self.model = model
    self.windows = windows
    self.prepareToShow = prepareToShow
    super.init()
  }

  func sync() {
    let settings = model.settings
    if settings.restEnabled && settings.showsTimerInMenuBar {
      if timerItem == nil { timerItem = makeStatusItem(named: "XStats.rest") }
    } else if let timerItem {
      dismiss()
      NSStatusBar.system.removeStatusItem(timerItem)
      self.timerItem = nil
      renderedTimerSymbol = nil
    }
    if settings.wellnessEnabled && settings.showsWellnessInMenuBar {
      if wellnessItem == nil { wellnessItem = makeStatusItem(named: "XStats.wellness") }
    } else if let wellnessItem {
      NSStatusBar.system.removeStatusItem(wellnessItem)
      self.wellnessItem = nil
      renderedWellnessSymbol = nil
    }
    model.rest.setMenuBarVisible(timerItem != nil)
    model.timer.setMenuVisible(timerItem != nil)
    updateTimer()
    updateWellness()
  }

  private func makeStatusItem(named name: String) -> NSStatusItem {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.autosaveName = name
    if let button = item.button {
      button.target = self
      button.action = #selector(clicked(_:))
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
      button.imagePosition = .imageLeading
      button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    }
    return item
  }

  func updateTimer() {
    guard let button = timerItem?.button else { return }
    let reading = TimerMenuBarReading(timer: model.timer, rest: model.rest)
    button.title = reading.title.isEmpty ? "" : " " + reading.title
    if renderedTimerSymbol != reading.symbol {
      button.image = NSImage(systemSymbolName: reading.symbol, accessibilityDescription: nil)
      button.image?.isTemplate = true
      renderedTimerSymbol = reading.symbol
    }
    let description = tr("计时") + " · " + reading.phaseTitle + " · " + reading.stateTitle
    button.toolTip = description
    button.setAccessibilityLabel(description)
  }

  func updateWellness() {
    let wellness = model.wellness
    wellness.setMenuProgressVisible(
      wellnessItem != nil && model.settings.wellnessPreferences.menuProgressEnabled)
    guard let button = wellnessItem?.button else { return }
    button.title =
      wellness.isEyeRestActive ? " " + TimerFormat.clock(wellness.eyeRestSecondsRemaining) : ""
    let quarter = wellness.menuProgressQuarter
    let symbol = quarter.map { "progress-\($0)" } ?? "eye"
    if renderedWellnessSymbol != symbol {
      button.image =
        quarter.map { level in
          NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            NSColor.labelColor.set()
            let ring = NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 13, height: 13))
            ring.lineWidth = 1.5
            ring.stroke()
            ring.addClip()
            NSRect(x: 1, y: 1, width: 14, height: CGFloat(level) * 3.5).fill()
            return true
          }
        } ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      button.image?.isTemplate = true
      renderedWellnessSymbol = symbol
    }
    let description = tr("休息") + " · " + TimerReminderStatus(wellness: wellness).title
    button.toolTip = description
    button.setAccessibilityLabel(description)
  }

  func dismiss() { panel?.dismiss() }

  @objc private func clicked(_ sender: NSStatusBarButton) {
    if let wellnessItem, sender === wellnessItem.button {
      dismiss()
      prepareToShow()
      wellnessItem.menu = contextMenu(forWellness: true)
      sender.performClick(nil)
      wellnessItem.menu = nil
    } else if NSApp.currentEvent?.type == .rightMouseUp, let timerItem {
      dismiss()
      timerItem.menu = contextMenu()
      sender.performClick(nil)
      timerItem.menu = nil
    } else {
      show()
    }
  }

  func contextMenu(forWellness: Bool = false) -> NSMenu {
    let menu = NSMenu()
    let showsWellnessActions =
      model.settings.wellnessEnabled && (forWellness || !model.settings.showsWellnessInMenuBar)
    if !forWellness {
      menu.addItem(withTitle: tr("打开计时页面"), action: #selector(openPage), keyEquivalent: "").target =
        self
    }
    if showsWellnessActions {
      menu.addItem(
        withTitle: tr("打开休息页面"), action: #selector(openWellnessPage), keyEquivalent: ""
      ).target = self
    }
    if !forWellness || model.wellness.isEyeRestActive {
      menu.addItem(withTitle: tr("显示迷你 HUD"), action: #selector(openHUD), keyEquivalent: "")
        .target =
        self
    }
    if windows.canRestoreRest
      && (windows.hasActiveWellnessBreak ? showsWellnessActions : !forWellness)
    {
      let restore = menu.addItem(
        withTitle: windows.restoreReminderTitle, action: #selector(restoreReminder),
        keyEquivalent: "")
      restore.identifier = NSUserInterfaceItemIdentifier("restore-rest-reminder")
      restore.target = self
    }
    guard showsWellnessActions else { return menu }
    menu.addItem(.separator())
    if model.wellness.isEyeRestActive {
      menu.addItem(
        withTitle: model.wellness.breakKind.endActionTitle, action: #selector(endBreak),
        keyEquivalent: ""
      ).target = self
    } else {
      for (index, kind) in ManualBreakKind.allCases.enumerated()
      where kind.isShown(in: model.settings.wellnessPreferences) {
        let entry = menu.addItem(
          withTitle: kind == .pelvic ? tr("开始跟练") : kind.menuTitle(settings: model.settings),
          action: #selector(startBreak(_:)),
          keyEquivalent: "")
        entry.tag = index
        entry.target = self
      }
    }
    if model.wellness.canToggleReminderPause {
      menu.addItem(
        withTitle: model.wellness.reminderPauseTitle, action: #selector(toggleReminderPause),
        keyEquivalent: ""
      ).target = self
    }
    menu.addItem(.separator())
    menu.addItem(withTitle: tr("关闭显示器"), action: #selector(sleepDisplay), keyEquivalent: "")
      .target = self
    return menu
  }

  @objc private func startBreak(_ sender: NSMenuItem) {
    guard ManualBreakKind.allCases.indices.contains(sender.tag) else { return }
    model.wellness.startBreak(ManualBreakKind.allCases[sender.tag])
  }
  @objc private func endBreak() { model.wellness.finishEyeRest(completed: false) }
  @objc private func toggleReminderPause() { model.wellness.toggleReminderPause() }
  @objc private func sleepDisplay() { model.wellness.onSleepDisplay?() }

  func show() {
    guard model.settings.restEnabled else { return }
    guard model.settings.showsTimerInMenuBar, let button = timerItem?.button,
      let window = button.window
    else {
      openPage()
      return
    }
    prepareToShow()
    let availableWidth =
      (window.screen ?? NSScreen.main)?.visibleFrame.width ?? 400 + DS.Space.s2 * 2
    let width = min(400, max(1, availableWidth - DS.Space.s2 * 2))
    if panelWidth != width || panel == nil {
      dismiss()
      let model = self.model
      let windows = self.windows
      let panel = StatusPanel(
        width: width, minHeight: 180,
        content: { [weak self] in
          TimerPopover(
            showsTimeZones: true, windows: windows,
            openPage: { self?.openPage() }, showHUD: { self?.openHUD() },
            close: { self?.dismiss() },
            width: width
          )
          .environment(model)
        },
        measuring: {
          TimerPopover(
            showsTimeZones: true, windows: windows, openPage: {}, showHUD: {}, close: {},
            width: width
          )
          .environment(model).environment(\.isSnapshot, true)
        })
      panel.onVisibilityChange = { [weak self] visible in
        guard let self else { return }
        self.timerItem?.button?.highlight(visible)
        self.model.timer.setPopoverVisible(visible)
      }
      self.panel = panel
      panelWidth = width
    }
    model.rest.sync()
    model.timer.refresh()
    let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
    panel?.toggle(below: anchor, on: window.screen)
  }

  @objc private func openPage() {
    dismiss()
    model.openMainWindow(.rest)
  }

  @objc private func openWellnessPage() {
    dismiss()
    AppDeepLink.openPage(.wellness, in: model)
  }

  @objc private func openHUD() {
    dismiss()
    windows.showHUD()
  }

  @objc private func restoreReminder() {
    dismiss()
    windows.restoreRest()
  }
}
