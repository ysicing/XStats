// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

@MainActor
final class RestReminderPanel: NSPanel {
  private var expiry: Task<Void, Never>?

  init(contentRect: NSRect = .zero) {
    super.init(
      contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: true)
    isFloatingPanel = true
    level = .floating
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    isMovable = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    animationBehavior = .none
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  func present(
    _ content: RestReminderContent, on screen: NSScreen, pointer: NSPoint,
    onExpire: @escaping @MainActor () -> Void
  ) -> Bool {
    dismiss()
    let visible = screen.visibleFrame.insetBy(dx: DS.Space.s4, dy: DS.Space.s4)
    guard visible.width > 0, visible.height > 0 else { return false }
    let hosting = ReminderHostingView(
      rootView: RestReminderEntrance(content: content).frame(width: min(310, visible.width)))
    let size = hosting.fittingSize
    guard size.width > 0, size.height > 0, size.width <= visible.width,
      size.height <= visible.height,
      let frame = Self.frame(for: size, in: visible, awayFrom: pointer)
    else { return false }
    hosting.frame = NSRect(origin: .zero, size: frame.size)
    contentView = PanelContainer.make(containing: hosting, cornerRadius: DS.Radius.xl)
    ignoresMouseEvents = content.kind == .blink
    setFrame(frame, display: false)
    orderFrontRegardless()
    invalidateShadow()

    expiry = Task { @MainActor in
      do { try await Task.sleep(for: .seconds(content.kind.edgeDuration)) } catch { return }
      guard !Task.isCancelled else { return }
      onExpire()
    }
    return true
  }

  func dismiss() {
    expiry?.cancel()
    expiry = nil
    orderOut(nil)
    contentView = nil
  }

  private static func frame(for size: NSSize, in visible: NSRect, awayFrom pointer: NSPoint)
    -> NSRect?
  {
    let left = visible.minX
    let right = visible.maxX - size.width
    let bottom = visible.minY
    let top = visible.maxY - size.height
    let corners = [
      NSPoint(x: right, y: top), NSPoint(x: left, y: top),
      NSPoint(x: right, y: bottom), NSPoint(x: left, y: bottom),
    ]
    return corners.lazy.map { NSRect(origin: $0, size: size) }.first {
      !$0.insetBy(dx: -DS.Space.s8, dy: -DS.Space.s8).contains(pointer)
    }
  }
}

private final class ReminderHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct RestReminderEntrance: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var appeared = false
  let content: RestReminderContent

  var body: some View {
    content
      .opacity(reduceMotion || appeared ? 1 : 0.72)
      .onAppear {
        withAnimation(reduceMotion ? nil : DS.Motion.quick) { appeared = true }
      }
  }
}

struct RestReminderContent: View {
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  let kind: HealthReminderKind
  let combinesBreaks: Bool
  let showsCompanion: Bool
  let autoStarts: Bool
  let language: AppLanguage
  let start: () -> Void
  let postpone: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: DS.Space.s3) {
      HStack(spacing: DS.Space.s3) {
        if showsCompanion {
          RestCompanionView(kind: kind)
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)
        } else {
          Image(systemName: kind.symbol)
            .font(.title3)
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
        }
        Text(combinesBreaks ? tr("站起来，看看远处") : kind.title)
          .font(.headline)
          .fixedSize(horizontal: false, vertical: true)
      }
      if kind == .water {
        Button(tr("喝过了"), action: start)
          .buttonStyle(.bordered)
      } else if kind != .blink {
        if autoStarts {
          Text(tr("将在 10 秒后自动开始休息"))
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        ViewThatFits(in: .horizontal) {
          HStack(spacing: DS.Space.s2) { controls }.fixedSize()
          VStack(alignment: .leading, spacing: DS.Space.s2) { controls }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(DS.Space.s4)
    .background {
      if reduceTransparency {
        Color(nsColor: .windowBackgroundColor)
      } else {
        Rectangle().fill(.regularMaterial)
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .environment(\.locale, L10n.locale(for: language))
    .environment(\.layoutDirection, language.isRightToLeft ? .rightToLeft : .leftToRight)
  }

  private var controls: some View {
    Group {
      Button(tr(kind == .pelvic ? "开始跟练" : "开始休息"), action: start)
        .buttonStyle(.borderedProminent)
      Button(tr("稍后"), action: postpone)
        .buttonStyle(.bordered)
        .help(tr("稍后 10 分钟"))
    }
  }
}
