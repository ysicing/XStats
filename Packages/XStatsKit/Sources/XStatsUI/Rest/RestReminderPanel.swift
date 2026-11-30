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
    hasShadow = false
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
    var presentedContent = content
    let hosting = ReminderHostingView(rootView: presentedContent.frame(width: nil))
    let width = min(visible.width, presentedContent.preferredWidth(fitting: hosting.fittingSize))
    hosting.rootView = presentedContent.frame(width: width)
    let size = hosting.fittingSize
    guard size.width > 0, size.height > 0, size.width <= visible.width,
      size.height <= visible.height,
      let frame = Self.frame(for: size, in: visible, placement: content.placement, pointer: pointer)
    else { return false }
    presentedContent.entranceDirection =
      (content.placement == .center ? pointer.x >= frame.midX : frame.midX >= visible.midX) ? 1 : -1
    hosting.rootView = presentedContent.frame(width: width)
    hosting.frame = NSRect(origin: .zero, size: frame.size)
    hasShadow = !content.showsCompanion
    contentView =
      content.showsCompanion
      ? hosting : PanelContainer.make(containing: hosting, cornerRadius: DS.Radius.xl)
    ignoresMouseEvents = content.kind == .blink
    setFrame(frame, display: false)
    orderFrontRegardless()
    invalidateShadow()

    expiry = Task { @MainActor in
      do { try await Task.sleep(for: .seconds(content.kind.panelDuration)) } catch { return }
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

  static func frame(
    for size: NSSize, in visible: NSRect, placement: WellnessReminderDisplay, pointer: NSPoint,
    allowsPointerOverlap: Bool = false
  ) -> NSRect? {
    guard size.width <= visible.width, size.height <= visible.height else { return nil }
    if placement == .center {
      return NSRect(
        x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
        width: size.width, height: size.height)
    }
    let left = visible.minX
    let right = visible.maxX - size.width
    let bottom = visible.minY
    let top = visible.maxY - size.height
    let corners = [
      NSPoint(x: right, y: top), NSPoint(x: left, y: top),
      NSPoint(x: right, y: bottom), NSPoint(x: left, y: bottom),
    ]
    let frames = corners.map { NSRect(origin: $0, size: size) }
    return frames.first {
      !$0.insetBy(dx: -DS.Space.s8, dy: -DS.Space.s8).contains(pointer)
    } ?? (allowsPointerOverlap ? frames.first : nil)
  }
}

final class ReminderHostingView<Content: View>: NSHostingView<Content> {
  override var isOpaque: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct ReminderSpeechBubble: Shape {
  static let tailWidth: CGFloat = 9
  static let tailHeightFraction: CGFloat = 0.4

  func path(in rect: CGRect) -> Path {
    let side = rect.minX + Self.tailWidth
    let middle = rect.minY + rect.height * Self.tailHeightFraction
    let outline = Path(
      roundedRect: CGRect(
        x: side, y: rect.minY, width: max(0, rect.width - Self.tailWidth),
        height: rect.height),
      cornerRadius: DS.Radius.xl, style: .continuous)
    let tail = Path { path in
      path.move(to: CGPoint(x: side + 1, y: middle - 6))
      path.addQuadCurve(
        to: CGPoint(x: rect.minX, y: middle + 1),
        control: CGPoint(x: side - 4, y: middle - 1))
      path.addQuadCurve(
        to: CGPoint(x: side + 1, y: middle + 6),
        control: CGPoint(x: side - 5, y: middle + 3))
      path.closeSubpath()
    }
    return outline.union(tail)
  }
}

private struct SpeechActionStyle: ButtonStyle {
  let primary: Bool

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(.subheadline, design: .rounded, weight: primary ? .semibold : .regular))
      .foregroundStyle(
        primary ? Color.dynamic(light: 0x2D5844, dark: 0xD3F0DC) : DS.Palette.textSecondary
      )
      .padding(.horizontal, primary ? DS.Space.s3 : DS.Space.s2)
      .frame(minHeight: 26)
      .background(
        primary ? Color.dynamic(light: 0xDDEBDD, dark: 0x354F43) : Color.clear,
        in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous)
      )
      .contentShape(Rectangle())
      .opacity(configuration.isPressed ? 0.65 : 1)
  }
}

struct RestReminderContent: View {
  enum Motion: Equatable {
    case entrance(WellnessEntranceMotion)
    case blink(WellnessBlinkMotion)
    case drink(WellnessEntranceMotion)
  }

  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast
  let kind: HealthReminderKind
  let combinesBreaks: Bool
  let showsCompanion: Bool
  let autoStarts: Bool
  let language: AppLanguage
  let start: () -> Void
  let postpone: () -> Void
  var motion: Motion? = nil
  let placement: WellnessReminderDisplay
  var entranceDirection: CGFloat = -1

  func preferredWidth(fitting size: CGSize) -> CGFloat {
    showsCompanion ? min(ceil(size.width), 360) : (placement == .center ? 306 : 310)
  }

  var body: some View {
    Group {
      if showsCompanion {
        HStack(spacing: -DS.Space.s1) {
          RestReminderCompanion(
            kind: kind, motion: motion, size: placement == .center ? 132 : 116,
            direction: language.isRightToLeft ? -entranceDirection : entranceDirection
          )
          .scaleEffect(x: language.isRightToLeft ? -1 : 1, y: 1)
          .alignmentGuide(VerticalAlignment.center) { $0.height * 0.36 }
          speech
            .alignmentGuide(VerticalAlignment.center) {
              $0.height * ReminderSpeechBubble.tailHeightFraction
            }
        }
        .padding(DS.Space.s2)
      } else {
        HStack(spacing: DS.Space.s3) {
          Image(systemName: kind.symbol)
            .font(.title3).foregroundStyle(.tint).accessibilityHidden(true)
          VStack(alignment: .leading, spacing: DS.Space.s2) {
            title
            reminderActions
          }
        }
        .frame(maxWidth: .infinity, alignment: placement == .center ? .center : .leading)
        .padding(DS.Space.s4)
        .background {
          if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
          } else {
            Rectangle().fill(.regularMaterial)
          }
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .environment(\.locale, L10n.locale(for: language))
    .environment(\.layoutDirection, language.isRightToLeft ? .rightToLeft : .leftToRight)
  }

  private var speech: some View {
    VStack(alignment: .leading, spacing: DS.Space.s2) {
      title
      reminderActions
    }
    .padding(.vertical, DS.Space.s3)
    .padding(.horizontal, DS.Space.s4)
    .padding(.leading, ReminderSpeechBubble.tailWidth)
    .background {
      let shape = ReminderSpeechBubble()
      shape.fill(Color.dynamic(light: 0xFAF7ED, dark: 0x252F30))
        .overlay {
          shape.stroke(
            contrast == .increased
              ? DS.Palette.textSecondary
              : Color.dynamic(light: 0xCDBFA3, dark: 0x647371),
            lineWidth: contrast == .increased ? 1.5 : 1)
        }
        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
    }
  }

  private var title: some View {
    Text(titleText)
      .font(showsCompanion ? .system(.title3, design: .rounded, weight: .semibold) : .headline)
      .foregroundStyle(DS.Palette.textPrimary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var titleText: String {
    if combinesBreaks { return tr("站起来，看看远处") }
    if showsCompanion || placement == .center {
      if kind == .water { return tr("一起喝口水吧") }
      if kind == .rest { return tr("看看远处") }
      if kind == .stand { return showsCompanion ? tr("起来伸个懒腰吧") : tr("起身走几步") }
      if kind == .blink { return tr("轻轻眨几下眼") }
    }
    return kind.title
  }

  @ViewBuilder private var reminderActions: some View {
    if kind == .water {
      actionButton(tr("喝过了"), primary: true, action: start)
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

  private var controls: some View {
    Group {
      actionButton(tr(kind == .pelvic ? "开始跟练" : "开始休息"), primary: true, action: start)
      actionButton(tr("稍后"), primary: false, action: postpone)
        .help(tr("稍后 10 分钟"))
    }
  }

  @ViewBuilder private func actionButton(
    _ title: String, primary: Bool, action: @escaping () -> Void
  )
    -> some View
  {
    let button = Button(title, action: action)
    if showsCompanion {
      button.buttonStyle(SpeechActionStyle(primary: primary))
    } else if primary && kind != .water {
      button.buttonStyle(.borderedProminent)
    } else {
      button.buttonStyle(.bordered)
    }
  }
}
