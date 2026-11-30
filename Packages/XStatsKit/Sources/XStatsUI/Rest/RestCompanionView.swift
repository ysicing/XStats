// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import ImageIO
import SwiftUI

extension Notification.Name {
  static let restReminderPreview = Notification.Name("XStats.restReminderPreview")
}

@MainActor struct RestCompanionView: View {
  enum Pose { case reminder, portrait, eyesClosed }

  let kind: HealthReminderKind
  var pose: Pose = .reminder
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isSnapshot) private var isSnapshot
  @State private var eyesClosed = false

  private static let portrait =
    Bundle.main.url(forResource: "xstats", withExtension: "png")
    .flatMap(NSImage.init(contentsOf:))
    ?? Bundle.module.url(forResource: "xstats-logo", withExtension: "png", subdirectory: "Logos")
    .flatMap(NSImage.init(contentsOf:))
  private static let illustrations: [HealthReminderKind: NSImage] =
    [.rest: "look", .stand: "stand", .water: "water", .blink: "blink"].compactMapValues { name in
      Bundle.module.url(forResource: name, withExtension: "jpg", subdirectory: "RestCompanion")
        .flatMap(NSImage.init(contentsOf:))
    }

  var body: some View {
    Group {
      if let illustration {
        Image(nsImage: illustration)
          .resizable()
          .scaledToFit()
          .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
      } else {
        Image(systemName: kind.symbol).resizable().scaledToFit()
      }
    }
    .accessibilityHidden(true)
    .task(id: blinksOnItsOwn) {
      eyesClosed = false
      guard blinksOnItsOwn else { return }
      do {
        for _ in 0..<2 {
          try await Task.sleep(for: .milliseconds(650))
          eyesClosed = true
          try await Task.sleep(for: .milliseconds(220))
          eyesClosed = false
        }
      } catch { eyesClosed = false }
    }
  }

  private var blinksOnItsOwn: Bool {
    pose == .reminder && kind == .blink && !reduceMotion && !isSnapshot
  }

  private var illustration: NSImage? {
    switch pose {
    case .portrait: return Self.portrait ?? Self.illustrations[kind]
    case .eyesClosed: return Self.illustrations[.blink]
    case .reminder: break
    }
    return switch kind {
    case .pelvic: Self.portrait ?? Self.illustrations[.blink]
    case .blink where blinksOnItsOwn && !eyesClosed: Self.portrait ?? Self.illustrations[.blink]
    default: Self.illustrations[kind]
    }
  }
}

@MainActor struct RestReminderCompanion: View {
  private enum Pose: Int, CaseIterable {
    case holding, lifting, nearLips, sipping
    case stretching, looking, eyesOpen, eyesClosed

    static let images: [CGImage?] = {
      guard
        let url = Bundle.module.url(
          forResource: "desktop-poses", withExtension: "webp", subdirectory: "RestCompanion"),
        let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else { return [] }
      let width = sheet.width / 4
      let height = sheet.height / 2
      return allCases.map { pose in
        sheet.cropping(
          to: CGRect(
            x: (pose.rawValue % 4) * width, y: (pose.rawValue / 4) * height,
            width: width, height: height))
      }
    }()
  }

  private struct Frame {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1
    var angle: Double = 0
    var opacity = 1.0
  }

  let kind: HealthReminderKind
  let motion: RestReminderContent.Motion?
  let size: CGFloat
  let direction: CGFloat

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.isSnapshot) private var isSnapshot
  @State private var frame: Frame
  @State private var eyesClosed = false
  @State private var drinkPose = Pose.holding

  init(
    kind: HealthReminderKind, motion: RestReminderContent.Motion?, size: CGFloat, direction: CGFloat
  ) {
    self.kind = kind
    self.motion = motion
    self.size = size
    self.direction = direction
    _frame = State(initialValue: Self.startFrame(for: motion))
  }

  var body: some View {
    let current = reducesMotion ? Frame() : frame
    ZStack(alignment: .bottom) {
      Ellipse().fill(.black.opacity(0.10))
        .frame(width: size * 0.28, height: size * 0.024)
        .offset(x: size * 0.035, y: -size * 0.047)
      Group {
        if Pose.images.indices.contains(pose.rawValue), let image = Pose.images[pose.rawValue] {
          Image(decorative: image, scale: 2).resizable().interpolation(.high).scaledToFit()
        } else {
          Image(systemName: kind.symbol).resizable().scaledToFit().padding()
        }
      }
      .scaleEffect(current.scale, anchor: .bottom)
      .rotationEffect(.degrees(current.angle * Double(direction)), anchor: .bottom)
      .offset(x: current.x * size * direction, y: current.y * size)
    }
    .frame(width: size * 0.75, height: size)
    .opacity(current.opacity)
    .accessibilityHidden(true)
    .allowsHitTesting(false)
    .task(id: reducesMotion) {
      guard !reducesMotion, let motion else { return }
      frame = Self.startFrame(for: motion)
      eyesClosed = false
      drinkPose = .holding
      do {
        switch motion {
        case .entrance(let style):
          try await playEntrance(style)
        case .blink(let style):
          try await playBlink(style)
        case .drink(let style):
          try await playDrink(style)
        }
      } catch {}
    }
  }

  private var reducesMotion: Bool { reduceMotion || isSnapshot }

  private var pose: Pose {
    switch kind {
    case .water:
      if case .drink? = motion, !reducesMotion {
        return drinkPose
      } else {
        return .sipping
      }
    case .rest: return .looking
    case .stand: return .stretching
    case .blink: return reducesMotion || motion == nil || eyesClosed ? .eyesClosed : .eyesOpen
    case .pelvic: return .eyesOpen
    }
  }

  private static func startFrame(for motion: RestReminderContent.Motion?) -> Frame {
    switch motion {
    case .entrance(.dash), .entrance(.rotation), .drink(.dash), .drink(.rotation):
      Frame(x: 0.42, y: 0.11, angle: -10, opacity: 0)
    case .entrance(.hop), .drink(.hop), .blink(.pop), .blink(.rotation):
      Frame(y: 0.21, scale: 0.92, opacity: 0)
    case .entrance(.peek), .drink(.peek), .blink(.peek):
      Frame(x: 0.24, y: 0.26, scale: 0.96, angle: -8, opacity: 0)
    case .blink(.sway):
      Frame(scale: 0.97, opacity: 0)
    case nil:
      Frame()
    }
  }

  private func playEntrance(_ style: WellnessEntranceMotion) async throws {
    switch style {
    case .dash, .rotation:
      withAnimation(DS.Motion.usageSelection) {
        frame = Frame(x: 0.09, y: -0.05, angle: 4)
      }
      try await Task.sleep(for: .milliseconds(180))
      try Task.checkCancellation()
      withAnimation(DS.Motion.quick) { frame = Frame() }
    case .hop:
      withAnimation(DS.Motion.usageSelection) {
        frame = Frame(y: -0.15, scale: 1.04)
      }
      try await Task.sleep(for: .milliseconds(180))
      try Task.checkCancellation()
      withAnimation(.spring(duration: 0.25, bounce: 0.17)) { frame = Frame() }
    case .peek:
      withAnimation(.easeOut(duration: 0.28)) { frame = Frame() }
    }
  }

  private func playBlink(_ style: WellnessBlinkMotion) async throws {
    switch style {
    case .pop, .rotation:
      try await playEntrance(.hop)
    case .peek:
      try await playEntrance(.peek)
    case .sway:
      withAnimation(DS.Motion.quick) { frame = Frame(angle: -8) }
    }
    for blink in 0..<2 {
      try await Task.sleep(for: .milliseconds(blink == 0 ? 420 : 360))
      try Task.checkCancellation()
      if style == .sway {
        withAnimation(DS.Motion.usageSelection) { frame.angle = blink == 0 ? 8 : -6 }
      }
      eyesClosed = true
      try await Task.sleep(for: .milliseconds(140))
      try Task.checkCancellation()
      eyesClosed = false
    }
    withAnimation(DS.Motion.quick) { frame = Frame() }
  }

  private func playDrink(_ style: WellnessEntranceMotion) async throws {
    try await playEntrance(style)
    for (next, delay) in [
      (Pose.lifting, 320), (.nearLips, 140), (.sipping, 120),
      (.nearLips, 900), (.lifting, 150), (.holding, 170),
    ] {
      try await Task.sleep(for: .milliseconds(delay))
      try Task.checkCancellation()
      drinkPose = next
    }
  }
}
