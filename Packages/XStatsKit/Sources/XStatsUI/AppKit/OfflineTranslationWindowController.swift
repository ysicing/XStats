// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

@MainActor
final class OfflineTranslationWindowController: NSObject, NSWindowDelegate {
  private let model: AppModel
  private var window: NSWindow?
  var onVisibilityChange: ((Bool) -> Void)?
  var isVisible: Bool { window != nil }

  init(model: AppModel) {
    self.model = model
    super.init()
  }

  func show() {
    guard #available(macOS 15.0, *) else { return }
    if let window {
      NSApp.activate()
      window.makeKeyAndOrderFront(nil)
      return
    }
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
      styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.title = tr("离线翻译")
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentMinSize = NSSize(width: 480, height: 360)
    window.contentView = NSHostingView(
      rootView: OfflineTranslationView()
        .appLanguageEnvironment(preservesIdentity: true)
        .environment(model))
    window.center()
    self.window = window
    onVisibilityChange?(true)
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  func refreshLanguage() { window?.title = tr("离线翻译") }
  func close() { window?.close() }

  func windowWillClose(_ notification: Notification) {
    // 释放翻译视图，结束该窗口的任务并丢弃未保留的文本。
    window?.contentView = nil
    window = nil
    onVisibilityChange?(false)
  }
}
