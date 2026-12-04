// Copyright (C) 2026 ysicing
// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import SwiftUI

/// 整组宜忌共用一个可选文本视图，按词条换行时不改动剪贴板里的原文。
struct CalendarAlmanacTerms: NSViewRepresentable {
  let entries: [String]
  private static let font = NSFont.systemFont(ofSize: 13)

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> NSTextView {
    let view = NSTextView(usingTextLayoutManager: false)
    view.isEditable = false
    view.isSelectable = true
    view.isRichText = false
    view.drawsBackground = false
    view.textContainerInset = .zero
    view.textContainer?.lineFragmentPadding = 0
    view.textContainer?.widthTracksTextView = true
    view.layoutManager?.delegate = context.coordinator
    return view
  }

  func updateNSView(_ view: NSTextView, context: Context) {
    let separator = " · "
    let text = entries.joined(separator: separator)
    if view.string != text {
      var offset = 0
      context.coordinator.termStarts.removeAll(keepingCapacity: true)
      for entry in entries.dropLast() {
        offset += entry.utf16.count + separator.utf16.count
        context.coordinator.termStarts.insert(offset)
      }
      view.string = text
      view.font = Self.font
      view.textColor = NSColor(DS.Palette.textPrimary)
    }
    let alignment: NSTextAlignment =
      context.environment.layoutDirection == .rightToLeft ? .right : .left
    if view.alignment != alignment { view.alignment = alignment }
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextView, context: Context) -> CGSize? {
    guard let container = nsView.textContainer, let layout = nsView.layoutManager else {
      return nil
    }
    let width: CGFloat
    if let proposedWidth = proposal.width, proposedWidth.isFinite {
      width = max(1, proposedWidth)
    } else {
      width = max(
        1, ceil((nsView.string as NSString).size(withAttributes: [.font: Self.font]).width))
    }
    let previousSize = container.size
    defer { container.size = previousSize }
    container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
    layout.ensureLayout(for: container)
    return CGSize(width: width, height: ceil(layout.usedRect(for: container).height))
  }

  final class Coordinator: NSObject, NSLayoutManagerDelegate {
    var termStarts: Set<Int> = []

    func layoutManager(
      _ layoutManager: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt index: Int
    ) -> Bool {
      termStarts.contains(index)
    }
  }
}
