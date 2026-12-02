// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

enum HostsRoute: Equatable, Sendable {
  case manage, add, picker
  case ping(String?)

  fileprivate var key: Key {
    switch self {
    case .manage: .manage
    case .add: .add
    case .picker: .picker
    case .ping: .ping
    }
  }

  fileprivate enum Key: Hashable {
    case manage, add, picker, ping

    var title: String {
      switch self {
      case .manage: tr("管理 Hosts")
      case .add: tr("快速添加 Hosts")
      case .picker: tr("切换 Hosts 环境")
      case .ping: tr("快速 Ping")
      }
    }

    var size: NSSize {
      switch self {
      case .manage: NSSize(width: 760, height: 480)
      case .add: NSSize(width: 470, height: 290)
      case .picker: NSSize(width: 390, height: 330)
      case .ping: NSSize(width: 550, height: 420)
      }
    }
  }
}

@MainActor
final class HostsWindows: NSObject, NSWindowDelegate {
  private let model: AppModel
  private var pingEngine: HostsPingEngine?
  private var windows: [HostsRoute.Key: NSWindow] = [:]
  var onVisibilityChange: (() -> Void)?
  var isOpen: Bool { !windows.isEmpty }

  init(model: AppModel) { self.model = model }

  @discardableResult func show(_ route: HostsRoute) -> NSWindow {
    let key = route.key
    let window: NSWindow
    if let existing = windows[key] {
      window = existing
      if case .ping(.some) = route {
        window.contentView = makeContent(route, window: window)
      }
    } else {
      window = NSWindow(
        contentRect: NSRect(origin: .zero, size: key.size),
        styleMask: [.titled, .closable, .resizable, .miniaturizable],
        backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.delegate = self
      window.title = key.title
      window.contentMinSize = NSSize(
        width: key == .manage ? 590 : min(350, key.size.width),
        height: key == .manage ? 340 : min(260, key.size.height))
      window.contentView = makeContent(route, window: window)
      if key == .manage {
        if !window.setFrameUsingName("XStatsHostsManager") { window.center() }
        window.setFrameAutosaveName("XStatsHostsManager")
      } else {
        window.center()
      }
      windows[key] = window
      onVisibilityChange?()
    }
    if window.isMiniaturized { window.deminiaturize(nil) }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    return window
  }

  private func makeContent(_ route: HostsRoute, window: NSWindow) -> NSView {
    switch route {
    case .manage:
      return host(HostsManagerView { [weak window] in window?.isDocumentEdited = $0 })
    case .add:
      return host(
        HostsAddView(
          hosts: model.hosts,
          onDraftChange: { [weak window] in window?.isDocumentEdited = $0 },
          dismiss: { [weak window] in window?.close() }))
    case .picker:
      return host(HostsPickerView { [weak window] in window?.close() })
    case .ping(let target):
      cancelPing()
      let engine = HostsPingEngine()
      pingEngine = engine
      return host(HostsPingView(initialTarget: target, hosts: model.hosts, engine: engine))
    }
  }

  private func host(_ view: some View) -> NSView {
    NSHostingView(rootView: view.appLanguageEnvironment(preservesIdentity: true).environment(model))
  }

  func cancelPing() { pingEngine?.cancel() }

  func windowDidMiniaturize(_ notification: Notification) {
    if let window = notification.object as? NSWindow, window === windows[.ping] { cancelPing() }
  }

  func refreshLanguage() {
    for (key, window) in windows { window.title = key.title }
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard sender === windows[.manage], sender.isDocumentEdited else { return true }
    guard sender.attachedSheet == nil else { return false }
    let alert = discardDraftsAlert()
    alert.beginSheetModal(for: sender) { [weak sender] response in
      if response == .alertSecondButtonReturn { sender?.close() }
    }
    return false
  }

  func closeAll() {
    for window in Array(windows.values) { window.close() }
  }

  func confirmDiscardingDrafts() -> Bool {
    let edited = [windows[.manage], windows[.add]].compactMap { $0 }.filter(\.isDocumentEdited)
    guard let window = edited.first else { return true }
    guard edited.allSatisfy({ $0.attachedSheet == nil }) else { return false }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    return discardDraftsAlert().runModal() == .alertSecondButtonReturn
  }

  private func discardDraftsAlert() -> NSAlert {
    let alert = NSAlert()
    alert.messageText = tr("放弃未保存的更改？")
    alert.addButton(withTitle: tr("继续编辑"))
    alert.addButton(withTitle: tr("放弃更改")).hasDestructiveAction = true
    return alert
  }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
      let key = windows.first(where: { $0.value === window })?.key
    else { return }
    if key == .ping {
      cancelPing()
      pingEngine = nil
    }
    window.contentView = nil
    windows.removeValue(forKey: key)
    onVisibilityChange?()
  }
}
