// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import ImageIO
import SwiftUI

@MainActor struct RestDogCompanion: View {
  struct Approach {
    let distance: CGFloat
    let onArrival: @MainActor () -> Void
  }

  private enum Pose: Int {
    case standing, step, stride, lowering, lapping
    case stretching = 6
    case frontOpen, frontClosed

    var facesForward: Bool { self == .frontOpen || self == .frontClosed }
  }

  private struct Position {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var angle: Double = 0
    var opacity = 1.0
  }

  private static let frontSheet = bundledImage("dog-front-poses")
  private static let banjin = artwork(for: .banjin)
  private static let baliang = artwork(for: .baliang)

  let companion: WellnessReminderCompanion
  let kind: HealthReminderKind
  let motion: RestReminderContent.Motion?
  let size: CGFloat
  var approach: Approach?
  var hasArrived = false
  var facesLeft = false

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isSnapshot) private var isSnapshot
  @State private var position: Position?
  @State private var pose: Pose?

  var body: some View {
    let current = playback == nil ? Position() : (position ?? entranceStart)
    let arrivedFacingForward = hasArrived && approach == nil && facesForwardAfterArrival
    let displayedPose =
      playback == nil ? staticPose : (pose ?? (arrivedFacingForward ? .frontOpen : .standing))
    let images = companion == .banjin ? Self.banjin : Self.baliang
    let index = displayedPose.rawValue
    let direction: CGFloat = facesLeft ? -1 : 1
    ZStack(alignment: .bottom) {
      Ellipse().fill(.black.opacity(0.10))
        .frame(width: size * 0.48, height: size * 0.024)
        .offset(x: current.x * size * direction, y: -size * 0.035)
        .opacity(current.opacity)
      ZStack {
        Group {
          if images.indices.contains(index), let image = images[index] {
            Image(decorative: image, scale: 2).resizable().interpolation(.high).scaledToFit()
          } else {
            Image(systemName: kind.symbol).resizable().scaledToFit().padding(size * 0.14)
          }
        }
        .scaleEffect(x: displayedPose.facesForward ? 1 : direction, y: 1)
        .id(displayedPose.facesForward)
        .transition(.opacity)
      }
      .frame(width: size * 0.83, height: size * 0.83)
      .rotationEffect(.degrees(current.angle * direction), anchor: .bottom)
      .offset(x: current.x * size * direction, y: (current.y + 0.045) * size)
      .opacity(current.opacity)
      if kind == .water, approach == nil {
        // 水面跟随各自低头图的嘴部高度，碗身应遮住伸到水面下的舌尖。
        bowl(rippling: playback != nil && displayedPose == .lapping)
          .offset(
            x: size * direction * (companion == .banjin ? 0.22 : 0.19),
            y: size * (companion == .banjin ? -0.06 : 0.01))
      }
    }
    .frame(width: size * 0.75, height: size)
    .environment(\.layoutDirection, .leftToRight)
    .accessibilityHidden(true)
    .allowsHitTesting(false)
    .task(id: playback) {
      position = nil
      pose = nil
      if let approach {
        if let playback {
          do {
            switch playback {
            case .entrance(let style), .drink(let style): try await crossScreen(style)
            case .blink(let style):
              try await crossScreen(style == .pop ? .hop : (style == .peek ? .peek : .dash))
            }
          } catch { return }
        }
        guard !Task.isCancelled else { return }
        approach.onArrival()
        return
      }
      guard let playback else { return }
      do {
        switch playback {
        case .entrance(let style):
          if !hasArrived {
            try await enter(style)
            if facesForwardAfterArrival { try await turnToFaceForward() }
          }
          if kind == .stand && companion == .baliang {
            try await wait(180)
            pose = .stretching
            try await wait(760)
          }
          pose = staticPose
        case .drink(let style):
          if !hasArrived { try await enter(style) }
          try await drink()
        case .blink(let style):
          try await blink(style)
        }
      } catch is CancellationError {
        // 提醒关闭时由 SwiftUI 取消播放，避免旧动作覆盖下一次提醒。
      } catch {}
    }
  }

  private var playback: RestReminderContent.Motion? { reduceMotion || isSnapshot ? nil : motion }
  private var facesForwardAfterArrival: Bool { kind == .blink || kind == .pelvic }

  private var staticPose: Pose {
    switch kind {
    case .stand: companion == .baliang ? .standing : .stretching
    case .water: .lowering
    case .blink: .frontClosed
    case .pelvic: .frontOpen
    case .rest: .standing
    }
  }

  private var entranceStart: Position {
    if let approach { return Position(x: -approach.distance / size) }
    if hasArrived { return Position() }
    return switch playback {
    case .entrance(.peek), .drink(.peek), .blink(.peek):
      Position(x: -0.20, y: 0.08, angle: -6, opacity: 0)
    case .blink(.sway):
      Position(angle: -4, opacity: 0)
    default:
      Position(x: -0.45, y: 0.024, angle: -3, opacity: 0)
    }
  }

  private func crossScreen(_ style: WellnessEntranceMotion) async throws {
    guard let approach else { return }
    let isBanjin = companion == .banjin
    let duration = min(isBanjin ? 820 : 660, max(220, Int(approach.distance * 1.3)))
    if style == .peek {
      // 从屏缘先探出头，留一拍再沿原方向走到停点。
      withAnimation(DS.Motion.quick) {
        position = Position(x: -approach.distance / size + 0.38)
      }
      try await wait(210)
    }
    let travel = duration * 4 / 5
    let steps = max(2, travel / (isBanjin ? 115 : 76))
    let nearLanding = -min(0.08, approach.distance / size * 0.13)
    withAnimation(.linear(duration: Double(travel) / 1000)) {
      position = Position(x: nearLanding)
    }
    for step in 0..<steps {
      pose = step.isMultiple(of: 2) ? .step : .stride
      try await wait((step + 1) * travel / steps - step * travel / steps)
    }
    if style == .hop {
      let lift = (duration - travel) / 2
      withAnimation(.easeOut(duration: Double(lift) / 1000)) {
        position = Position(x: nearLanding, y: isBanjin ? -0.04 : -0.08)
      }
      try await wait(lift)
      withAnimation(DS.Motion.quick) { position = Position() }
      try await wait(150)
    } else {
      let settling = duration - travel
      let easing = Animation.timingCurve(0.23, 1, 0.32, 1, duration: Double(settling) / 1000)
      withAnimation(easing) { position = Position() }
      try await wait(settling)
    }
    pose = .standing
    if facesForwardAfterArrival { try await turnToFaceForward() }
  }

  private func enter(_ style: WellnessEntranceMotion) async throws {
    if style == .peek {
      withAnimation(.easeOut(duration: 0.28)) { position = Position() }
      try await wait(280)
      return
    }

    let steps: [(Pose, Position, Int)]
    if companion == .banjin {
      let lift: CGFloat = style == .hop ? -0.075 : 0
      steps = [
        (.step, Position(x: -0.32, y: 0, angle: -1), 135),
        (.stride, Position(x: -0.21, y: lift), 120),
        (.step, Position(x: -0.10, y: lift / 2), 115),
        (.stride, Position(), 115),
      ]
    } else {
      let lift: CGFloat = style == .hop ? -0.13 : -0.075
      steps = [
        (.stride, Position(x: -0.32, y: -0.02, angle: -3), 65),
        (.step, Position(x: -0.18, y: lift, angle: 4), 90),
        (.stride, Position(x: -0.045, y: -0.023, angle: 3), 95),
        (.step, Position(), 80),
      ]
    }
    for (next, target, milliseconds) in steps {
      pose = next
      withAnimation(.linear(duration: Double(milliseconds) / 1000)) { position = target }
      try await wait(milliseconds)
    }
    pose = .standing
  }

  private func drink() async throws {
    let isBanjin = companion == .banjin
    try await wait(isBanjin ? 420 : 210)
    pose = .lowering
    try await wait(isBanjin ? 280 : 165)
    for lap in 0..<(isBanjin ? 3 : 4) {
      pose = .lapping
      try await wait(isBanjin ? 155 : 95)
      pose = .lowering
      if lap < (isBanjin ? 2 : 3) { try await wait(isBanjin ? 160 : 100) }
    }
    try await wait(isBanjin ? 405 : 225)
    pose = .standing
  }

  private func blink(_ style: WellnessBlinkMotion) async throws {
    switch style {
    case .pop, .rotation:
      if !hasArrived { try await enter(.hop) }
    case .peek:
      if !hasArrived { try await enter(.peek) }
    case .sway:
      withAnimation(DS.Motion.quick) { position = Position(angle: -4) }
    }
    if !hasArrived { try await turnToFaceForward() }

    let isBanjin = companion == .banjin
    for (index, interval) in (isBanjin ? [400, 290] : [220, 130, 345]).enumerated() {
      try await wait(interval)
      if style == .sway {
        withAnimation(DS.Motion.usageSelection) {
          position = Position(angle: index.isMultiple(of: 2) ? 4 : -4)
        }
      }
      pose = .frontClosed
      try await wait(isBanjin ? 185 : 85)
      pose = .frontOpen
    }
    withAnimation(DS.Motion.quick) { position = Position() }
  }

  private func turnToFaceForward() async throws {
    withAnimation(DS.Motion.quick) { pose = .frontOpen }
    try await wait(160)
  }

  private func wait(_ milliseconds: Int) async throws {
    try await Task.sleep(for: .milliseconds(milliseconds))
    try Task.checkCancellation()
  }

  private func bowl(rippling: Bool) -> some View {
    ZStack(alignment: .top) {
      RoundedRectangle(cornerRadius: size * 0.03)
        .fill(Color.dynamic(light: 0x91A59A, dark: 0x687E74))
        .overlay {
          RoundedRectangle(cornerRadius: size * 0.03)
            .strokeBorder(Color.dynamic(light: 0x65796F, dark: 0xACBFB4), lineWidth: 0.75)
        }
      Ellipse()
        .fill(Color.dynamic(light: 0xABC5BD, dark: 0x76968D))
        .overlay {
          Ellipse().strokeBorder(Color.dynamic(light: 0x65796F, dark: 0xACBFB4), lineWidth: 0.75)
        }
        .frame(height: size * 0.035)
        .overlay {
          if rippling {
            Ellipse().strokeBorder(.white.opacity(0.85), lineWidth: 0.75)
              .frame(width: size * 0.11, height: size * 0.025)
          }
        }
    }
    .frame(width: size * 0.24, height: size * 0.071)
  }

  private static func artwork(for companion: WellnessReminderCompanion) -> [CGImage?] {
    guard
      let sheet = bundledImage("\(companion.rawValue)-poses"),
      sheet.width.isMultiple(of: 3), sheet.height.isMultiple(of: 2)
    else { return [] }
    let width = sheet.width / 3
    let height = sheet.height / 2
    let poses = (0..<Pose.stretching.rawValue).map { index in
      sheet.cropping(
        to: CGRect(x: (index % 3) * width, y: (index / 3) * height, width: width, height: height))
    }
    let frontPoses = (0..<2).map { column -> CGImage? in
      guard let frontSheet, frontSheet.width == 2 * width, frontSheet.height == 2 * height
      else { return nil }
      let y = companion == .banjin ? 0 : height
      return frontSheet.cropping(to: CGRect(x: column * width, y: y, width: width, height: height))
    }
    return poses + [bundledImage("\(companion.rawValue)-stretch")] + frontPoses
  }

  private static func bundledImage(_ name: String) -> CGImage? {
    guard
      let url = Bundle.module.url(
        forResource: name, withExtension: "webp", subdirectory: "RestCompanion"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil)
    else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }
}
