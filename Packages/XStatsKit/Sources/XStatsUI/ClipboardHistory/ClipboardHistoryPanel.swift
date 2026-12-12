// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Carbon.HIToolbox
import Localization
import Observation
import SwiftUI

@MainActor @Observable
final class ClipboardHistoryPanelState {
  var query = ""
  var filters = ClipboardHistoryFilters()
  var selection: UUID?
  var results: [ClipboardHistoryItem] = []
  var copyFailed = false

  var selected: ClipboardHistoryItem? {
    results.first { $0.id == selection }
  }

  func selectStep(_ step: Int) {
    guard !results.isEmpty else { return }
    let start = results.firstIndex { $0.id == selection } ?? (step > 0 ? -1 : results.count)
    selection = results[min(max(start + step, 0), results.count - 1)].id
  }

  func showResults(_ items: [ClipboardHistoryItem]) {
    results = items
    if !items.contains(where: { $0.id == selection }) { selection = items.first?.id }
  }
}

@MainActor
final class ClipboardHistoryPanelController: NSObject, NSWindowDelegate {
  private let recorder: ClipboardHistoryRecorder
  private let model: AppModel
  private var panel: ClipboardHistoryPanel?
  private var copyTask: Task<Void, Never>?

  init(recorder: ClipboardHistoryRecorder, model: AppModel) {
    self.recorder = recorder
    self.model = model
  }

  func show() {
    if let panel {
      panel.makeKeyAndOrderFront(nil)
      panel.focusSearch()
      return
    }
    let panel = ClipboardHistoryPanel(
      contentRect: NSRect(x: 0, y: 0, width: 600, height: 428),
      styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
      backing: .buffered, defer: false)
    panel.title = tr("剪贴板历史")
    panel.contentMinSize = NSSize(width: 560, height: 360)
    panel.isReleasedWhenClosed = false
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.delegate = self
    let state = ClipboardHistoryPanelState()
    let copy: (ClipboardHistoryItem) -> Void = { [weak self, weak state] item in
      guard let self, let state,
        let current = recorder.library.items.first(where: { $0.id == item.id }),
        state.filters.matches(current, query: state.query)
      else { return }
      copyTask?.cancel()
      copyTask = Task {
        guard !Task.isCancelled else { return }
        let copied = await recorder.copy(current)
        guard !Task.isCancelled else { return }
        copyTask = nil
        if copied { close() } else { state.copyFailed = true }
      }
    }
    panel.moveSelection = { [weak state] step in state?.selectStep(step) }
    panel.copySelection = { [weak state] in
      if let selected = state?.selected { copy(selected) }
    }
    panel.contentView = NSHostingView(
      rootView: ClipboardHistoryView(recorder: recorder, state: state, copy: copy)
        .appLanguageEnvironment(preservesIdentity: true)
        .environment(model))
    self.panel = panel
    recorder.setVisible(true)
    panel.center()
    panel.makeKeyAndOrderFront(nil)
    panel.focusSearch()
  }

  func close() { panel?.close() }
  func refreshLanguage() { panel?.title = tr("剪贴板历史") }

  func windowWillClose(_ notification: Notification) {
    copyTask?.cancel()
    copyTask = nil
    recorder.setVisible(false)
    panel = nil
  }
}

@MainActor
final class ClipboardHistoryPanel: NSPanel {
  var moveSelection: ((Int) -> Void)?
  var copySelection: (() -> Void)?
  var searchField: NSSearchField?
  var filterButtons: [Int: NSPopUpButton] = [:]

  override var canBecomeKey: Bool { true }

  func focusSearch() {
    if let searchField { makeFirstResponder(searchField) }
  }

  override func sendEvent(_ event: NSEvent) {
    guard event.type == .keyDown, attachedSheet == nil,
      (firstResponder as? NSTextView)?.hasMarkedText() != true,
      event.modifierFlags.intersection([.command, .option, .control]).isEmpty
    else { return super.sendEvent(event) }

    let focusedFilter = filterButtons.first { $0.value === firstResponder }
    let ownsSearch =
      searchField.map { firstResponder === $0 || $0.currentEditor() === firstResponder }
      ?? false
    let key = Int(event.keyCode)
    if key == kVK_Escape {
      close()
      return
    }
    guard ownsSearch || focusedFilter != nil else { return super.sendEvent(event) }

    switch key {
    case kVK_Tab:
      let direction = event.modifierFlags.contains(.shift) ? -1 : 1
      let target = ((focusedFilter?.key ?? -1) + direction + 6) % 5 - 1
      if let button = filterButtons[target] {
        makeFirstResponder(button)
      } else {
        focusSearch()
      }
    case kVK_DownArrow, kVK_UpArrow:
      if let button = focusedFilter?.value {
        button.performClick(nil)
      } else {
        moveSelection?(key == kVK_DownArrow ? 1 : -1)
      }
    case kVK_Return, kVK_ANSI_KeypadEnter:
      if let button = focusedFilter?.value {
        button.performClick(nil)
      } else {
        copySelection?()
      }
    default:
      super.sendEvent(event)
    }
  }
}

struct ClipboardHistorySearchField: NSViewRepresentable {
  @Binding var text: String

  func makeNSView(context: Context) -> SearchField {
    let field = SearchField()
    field.placeholderString = tr("搜索剪贴板历史")
    field.controlSize = .large
    field.font = .systemFont(ofSize: NSFont.systemFontSize(for: .large))
    field.delegate = context.coordinator
    field.setAccessibilityIdentifier("clipboard-history-search")
    field.setContentHuggingPriority(.defaultLow, for: .horizontal)
    return field
  }

  func updateNSView(_ field: SearchField, context: Context) {
    context.coordinator.text = $text
    if field.currentEditor() == nil, field.stringValue != text { field.stringValue = text }
    field.placeholderString = tr("搜索剪贴板历史")
  }

  func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

  final class Coordinator: NSObject, NSSearchFieldDelegate {
    var text: Binding<String>

    init(text: Binding<String>) { self.text = text }

    func controlTextDidChange(_ notification: Notification) {
      guard let field = notification.object as? NSSearchField,
        (field.currentEditor() as? NSTextView)?.hasMarkedText() != true
      else { return }
      text.wrappedValue = String(field.stringValue.prefix(256))
    }
  }

  final class SearchField: NSSearchField {
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard let panel = window as? ClipboardHistoryPanel else { return }
      panel.searchField = self
      if panel.firstResponder == nil || panel.firstResponder === panel { panel.focusSearch() }
    }
  }
}

struct ClipboardHistoryFilterPicker: NSViewRepresentable {
  struct Option: Equatable {
    let value: String
    let title: String
  }

  let index: Int
  let label: String
  let options: [Option]
  let choice: String
  let select: (String) -> Void

  func makeNSView(context: Context) -> Picker {
    let button = Picker(frame: .zero, pullsDown: false)
    button.tag = index
    button.target = context.coordinator
    button.action = #selector(Coordinator.handle(_:))
    button.controlSize = .small
    button.lineBreakMode = .byTruncatingTail
    button.setAccessibilityIdentifier("clipboard-filter-\(index)")
    return button
  }

  func updateNSView(_ button: Picker, context: Context) {
    let coordinator = context.coordinator
    coordinator.select = select
    if coordinator.options != options {
      coordinator.options = options
      button.removeAllItems()
      for option in options {
        let item = NSMenuItem(
          title: option.title, action: #selector(Coordinator.choose(_:)), keyEquivalent: "")
        item.target = coordinator
        item.representedObject = option.value
        button.menu?.addItem(item)
      }
    }
    button.select(
      button.itemArray.first { $0.representedObject as? String == choice }
        ?? button.itemArray.first)
    button.setAccessibilityLabel(label)
  }

  func makeCoordinator() -> Coordinator { Coordinator() }

  @MainActor final class Coordinator: NSObject {
    var options: [Option] = []
    var select: ((String) -> Void)?

    @objc func handle(_ sender: NSPopUpButton) {
      if let item = sender.selectedItem { choose(item) }
    }

    @objc func choose(_ item: NSMenuItem) {
      guard let value = item.representedObject as? String else { return }
      select?(value)
    }
  }

  final class Picker: NSPopUpButton {
    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      (window as? ClipboardHistoryPanel)?.filterButtons[tag] = self
    }
  }
}
