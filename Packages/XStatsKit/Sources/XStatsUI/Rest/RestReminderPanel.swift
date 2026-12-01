// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

@MainActor
final class RestReminderPanel: NSPanel {
  enum Side { case left, right }

  private var expiry: Task<Void, Never>?
  private var presentationID: UUID?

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
    dogEntrySide: Side? = nil,
    onExpire: @escaping @MainActor () -> Void
  ) -> Bool {
    dismiss()
    let visible = screen.visibleFrame.insetBy(dx: DS.Space.s4, dy: DS.Space.s4)
    guard visible.width > 0, visible.height > 0 else { return false }
    var presentedContent = content
    if content.companion != .handDrawn {
      presentedContent.dogSide = dogEntrySide ?? (Bool.random() ? .left : .right)
    }
    let hosting = ReminderHostingView(rootView: presentedContent.frame(width: nil))
    let width = min(visible.width, presentedContent.preferredWidth(fitting: hosting.fittingSize))
    hosting.rootView = presentedContent.frame(width: width)
    let size = hosting.fittingSize
    guard size.width > 0, size.height > 0, size.width <= visible.width,
      size.height <= visible.height,
      let frame = Self.frame(
        for: size, in: visible, placement: content.placement, pointer: pointer,
        preferredSide: presentedContent.dogSide)
    else { return false }
    presentedContent.entranceDirection =
      (content.placement == .center ? pointer.x >= frame.midX : frame.midX >= visible.midX) ? 1 : -1

    if let side = presentedContent.dogSide, content.motion != nil,
      !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    {
      presentedContent.dogHasArrived = true
      let id = UUID()
      presentationID = id
      let landing = presentedContent
      let travelFrame =
        side == .left
        ? NSRect(
          x: screen.frame.minX, y: frame.minY, width: frame.maxX - screen.frame.minX,
          height: frame.height)
        : NSRect(
          x: frame.minX, y: frame.minY, width: screen.frame.maxX - frame.minX, height: frame.height)
      // 入场先使用覆盖行进路线、可点穿的窗口，落脚后恢复为紧凑可操作的提醒。
      presentedContent.dogApproach = RestDogCompanion.Approach(
        distance: travelFrame.width - frame.width + presentedContent.companionSize
      ) { [weak self] in
        guard let self, self.presentationID == id else { return }
        self.showReminder(landing, in: frame, onExpire: onExpire)
      }
      let approach = ReminderHostingView(
        rootView: presentedContent.frame(width: width)
          .frame(
            width: travelFrame.width, height: travelFrame.height,
            alignment: side == .left ? .trailing : .leading
          )
          .environment(\.layoutDirection, .leftToRight)
          .accessibilityHidden(true))
      show(approach, in: travelFrame, ignoresClicks: true)
    } else {
      showReminder(presentedContent, in: frame, onExpire: onExpire)
    }
    return true
  }

  private func showReminder(
    _ content: RestReminderContent, in frame: NSRect, onExpire: @escaping @MainActor () -> Void
  ) {
    presentationID = nil
    let hosting = ReminderHostingView(rootView: content.frame(width: frame.width))
    show(hosting, in: frame, ignoresClicks: content.kind == .blink)
    expiry = Task { @MainActor in
      do { try await Task.sleep(for: .seconds(content.kind.panelDuration)) } catch { return }
      guard !Task.isCancelled else { return }
      onExpire()
    }
  }

  private func show(_ view: NSView, in frame: NSRect, ignoresClicks: Bool) {
    ignoresMouseEvents = ignoresClicks
    setFrame(frame, display: false)
    view.frame = NSRect(origin: .zero, size: frame.size)
    contentView = view
    orderFrontRegardless()
    invalidateShadow()
  }

  func dismiss() {
    presentationID = nil
    expiry?.cancel()
    expiry = nil
    orderOut(nil)
    contentView = nil
  }

  static func frame(
    for size: NSSize, in visible: NSRect, placement: WellnessReminderDisplay, pointer: NSPoint,
    allowsPointerOverlap: Bool = false, preferredSide: Side? = nil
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
    let leftCorners = [NSPoint(x: left, y: top), NSPoint(x: left, y: bottom)]
    let rightCorners = [NSPoint(x: right, y: top), NSPoint(x: right, y: bottom)]
    let corners: [NSPoint] =
      switch preferredSide {
      case .left: leftCorners + rightCorners
      case .right: rightCorners + leftCorners
      case nil: [rightCorners[0], leftCorners[0], rightCorners[1], leftCorners[1]]
      }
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
  var pointsRight: Bool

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
    let bubble = outline.union(tail)
    return pointsRight
      ? bubble.applying(
        CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.minX + rect.maxX, ty: 0))
      : bubble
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

  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var speechVisible = false
  let kind: HealthReminderKind
  let combinesBreaks: Bool
  let autoStarts: Bool
  let language: AppLanguage
  let start: () -> Void
  let postpone: () -> Void
  var motion: Motion? = nil
  var companion: WellnessReminderCompanion = .handDrawn
  let placement: WellnessReminderDisplay
  var entranceDirection: CGFloat = -1
  var dogSide: RestReminderPanel.Side?
  var dogApproach: RestDogCompanion.Approach?
  var dogHasArrived = false
  var companionSize: CGFloat { placement == .center ? 132 : 116 }

  func preferredWidth(fitting size: CGSize) -> CGFloat {
    min(ceil(size.width), 360)
  }

  var body: some View {
    let showSpeech = dogApproach == nil && (!dogHasArrived || speechVisible || reduceMotion)
    let textDirection: LayoutDirection = language.isRightToLeft ? .rightToLeft : .leftToRight
    // 狗狗的鼻尖、耳朵和前爪可伸出布局范围，给它们与气泡尾巴留出空间。
    let spacing = companion == .handDrawn ? -DS.Space.s1 : DS.Space.s2
    HStack(spacing: spacing) {
      Group {
        if companion == .handDrawn {
          RestReminderCompanion(
            kind: kind, motion: motion, size: companionSize,
            direction: language.isRightToLeft ? -entranceDirection : entranceDirection
          )
          .scaleEffect(x: companionOnRight ? -1 : 1, y: 1)
        } else {
          RestDogCompanion(
            companion: companion, kind: kind, motion: motion, size: companionSize,
            approach: dogApproach, hasArrived: dogHasArrived, facesLeft: companionOnRight)
        }
      }
      .alignmentGuide(VerticalAlignment.center) {
        $0.height * (companion == .handDrawn ? 0.36 : (kind == .stand ? 0.60 : 0.42))
      }
      speech
        .environment(\.layoutDirection, textDirection)
        .opacity(showSpeech ? 1 : 0)
        .allowsHitTesting(showSpeech)
        .accessibilityHidden(!showSpeech)
        .alignmentGuide(VerticalAlignment.center) {
          $0.height * ReminderSpeechBubble.tailHeightFraction
        }
    }
    .padding(DS.Space.s2)
    .fixedSize(horizontal: false, vertical: true)
    .environment(\.locale, L10n.locale(for: language))
    .environment(\.layoutDirection, companionOnRight ? .rightToLeft : .leftToRight)
    .task {
      guard dogHasArrived, dogApproach == nil, !reduceMotion else { return }
      do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
      guard !Task.isCancelled else { return }
      withAnimation(DS.Motion.quick) { speechVisible = true }
    }
  }

  private var companionOnRight: Bool { dogSide.map { $0 == .right } ?? language.isRightToLeft }

  private var speech: some View {
    VStack(alignment: .leading, spacing: DS.Space.s2) {
      title
      reminderActions
    }
    .padding(.vertical, DS.Space.s3)
    .padding(.horizontal, DS.Space.s4)
    .padding(
      companionOnRight == language.isRightToLeft ? .leading : .trailing,
      ReminderSpeechBubble.tailWidth
    )
    .background {
      // SwiftUI 会随文案的布局方向镜像 Shape，此处只处理文案与角色分列相反的情况。
      let shape = ReminderSpeechBubble(pointsRight: companionOnRight != language.isRightToLeft)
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
      .font(.system(.title3, design: .rounded, weight: .semibold))
      .foregroundStyle(DS.Palette.textPrimary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var titleText: String {
    if combinesBreaks { return tr("站起来，看看远处") }
    switch kind {
    case .water: return tr("一起喝口水吧")
    case .rest: return tr("看看远处")
    case .stand: return tr("起来伸个懒腰吧")
    case .blink: return tr("轻轻眨几下眼")
    case .pelvic: return kind.title
    }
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

  private func actionButton(
    _ title: String, primary: Bool, action: @escaping () -> Void
  )
    -> some View
  {
    Button(title, action: action)
      .buttonStyle(SpeechActionStyle(primary: primary))
  }
}
