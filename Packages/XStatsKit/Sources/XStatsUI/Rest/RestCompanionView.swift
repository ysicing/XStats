// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import SwiftUI

extension Notification.Name {
  static let restReminderPreview = Notification.Name("XStats.restReminderPreview")
}

@MainActor struct RestCompanionView: View {
  let kind: HealthReminderKind
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var eyesClosed = false

  private static let portrait = Bundle.main.url(forResource: "xstats", withExtension: "png")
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
    .task(id: kind == .blink && !reduceMotion) {
      eyesClosed = false
      guard kind == .blink, !reduceMotion else { return }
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

  private var illustration: NSImage? {
    switch kind {
    case .pelvic: Self.portrait ?? Self.illustrations[.blink]
    case .blink where !reduceMotion && !eyesClosed: Self.portrait ?? Self.illustrations[.blink]
    default: Self.illustrations[kind]
    }
  }
}
