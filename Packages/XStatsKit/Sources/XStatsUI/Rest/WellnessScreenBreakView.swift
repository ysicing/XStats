// SPDX-License-Identifier: AGPL-3.0-or-later

import AppKit
import Localization
import SwiftUI

struct WellnessScreenBreakView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.isSnapshot) private var isSnapshot
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 56.0
  @ScaledMetric(relativeTo: .title) private var timerSize = 28.0
  @State private var animatingToDeadline = false
  @State private var showsCompanionAction = false

  let wellness: WellnessController
  let presentation: WellnessScreenBreakPresentation
  let dismiss: () -> Void

  private var showsCompanion: Bool { wellness.settings.wellnessPreferences.companionEnabled }
  private var animatesCompanion: Bool {
    showsCompanion && wellness.isEyeRestActive && !reduceMotion && !isSnapshot
  }
  private var elapsedFraction: CGFloat {
    guard wellness.eyeRestDuration > 0 else { return 0 }
    return min(1, max(0, 1 - wellness.eyeRestSecondsRemaining / wellness.eyeRestDuration))
  }

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      let trackWidth = min(900, max(0, width - 2 * DS.Space.s6), max(240, width * 0.50))
      VStack(spacing: DS.Space.s4) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: DS.Space.s2) { controls }.fixedSize()
          VStack(alignment: .trailing, spacing: DS.Space.s2) { controls }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        Text(presentation.prompt.title)
          .font(.system(size: titleSize, weight: .medium, design: .rounded))
          .foregroundStyle(.white)
          .multilineTextAlignment(.center)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .accessibilityAddTraits(.isHeader)
        progressTrack(width: trackWidth)
          .padding(.bottom, min(56, geometry.size.height * 0.045))
      }
      .padding(DS.Space.s6)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background {
      WellnessScreenBreakBackground(background: presentation.background)
        .equatable()
    }
    .onChange(of: animatesCompanion, initial: true) { _, animates in
      if animates {
        withAnimation(.linear(duration: wellness.eyeRestSecondsRemaining)) {
          animatingToDeadline = true
        }
      } else {
        animatingToDeadline = false
      }
    }
    .task(id: animatesCompanion) {
      await playCompanionAction()
    }
  }

  private var controls: some View {
    Group {
      Button(tr("收起提醒"), action: dismiss)
        .help(tr("按 Esc 收起提醒，计时继续"))
      Button(wellness.breakKind.endActionTitle) {
        wellness.finishEyeRest(completed: false)
      }
    }
    .buttonStyle(DSButtonStyle(kind: .secondary))
    .background(.black.opacity(reduceTransparency ? 0.82 : 0.45), in: Capsule())
    .environment(\.colorScheme, .dark)
  }

  private func progressTrack(width: CGFloat) -> some View {
    let progress = animatesCompanion && animatingToDeadline ? CGFloat(1) : elapsedFraction
    let timer = WellnessFormat.timer(wellness.eyeRestSecondsRemaining)
    let companionSize = min(width, min(72, max(36, width * 0.11)))
    let accent = Color(nsColor: .init(hex: presentation.background == .ocean ? 0xAEDAE5 : 0xA4DBAE))
    return VStack(spacing: DS.Space.s2) {
      if showsCompanion {
        companion
          .frame(width: companionSize, height: companionSize)
          .offset(x: (width - companionSize) * (reduceMotion ? 0 : progress))
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      Capsule()
        .fill(.white.opacity(0.38))
        .overlay(alignment: .leading) {
          Capsule().fill(accent).scaleEffect(x: progress, y: 1, anchor: .leading)
        }
        .frame(height: DS.Space.s2)
        .padding(.horizontal, showsCompanion ? companionSize / 2 : 0)
        .accessibilityHidden(true)
      Text(timer)
        .font(.system(size: timerSize, weight: .medium).monospacedDigit())
        .foregroundStyle(.white.opacity(0.88))
        .accessibilityLabel(Text(wellness.breakKind.title))
        .accessibilityValue(Text(timer))
    }
    .frame(width: width)
    .environment(\.layoutDirection, .leftToRight)
  }

  @ViewBuilder private var companion: some View {
    let action = presentation.prompt.companionAction
    let kind: HealthReminderKind = action == .stand ? .stand : .rest
    if animatesCompanion {
      ZStack {
        RestCompanionView(kind: kind, pose: .portrait)
        RestCompanionView(kind: action, pose: action == .blink ? .eyesClosed : .reminder)
          .opacity(showsCompanionAction ? 1 : 0)
      }
    } else {
      RestCompanionView(kind: kind)
    }
  }

  private func playCompanionAction() async {
    var animation: Animation?
    while !Task.isCancelled {
      guard animatesCompanion, let elapsed = wellness.screenBreakElapsed else {
        showsCompanionAction = false
        return
      }
      let timing = presentation.prompt.companionActionTiming(at: elapsed)
      withAnimation(animation) { showsCompanionAction = timing.isActive }
      guard let nextChange = timing.nextChangeAt else { return }
      do {
        try await Task.sleep(for: .seconds(nextChange - elapsed))
      } catch { return }
      animation = DS.Motion.quick
    }
  }
}

extension WellnessScreenBreakPresentation.Prompt {
  func companionActionTiming(at elapsed: TimeInterval)
    -> (isActive: Bool, nextChangeAt: TimeInterval?)
  {
    let start: TimeInterval = 0.75
    let end = start + (companionAction == .blink ? 0.22 : 1.8)
    if elapsed < start { return (false, start) }
    if elapsed < end { return (true, end) }
    return (false, nil)
  }
}

private struct WellnessScreenBreakBackground: View, Equatable {
  let background: WellnessBackground

  private var scene: (name: String, shade: UInt32, middleOpacity: Double)? {
    switch background {
    case .mountain: ("rest-background-mountain", 0x162D27, 0.36)
    case .ocean: ("rest-background-ocean", 0x142D39, 0.55)
    case .solid, .rotation: nil
    }
  }

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [0x1D372E, 0x294C3D, 0x203C32].map { Color(nsColor: .init(hex: $0)) },
        startPoint: .top, endPoint: .bottom)
      if let scene, let url = Bundle.module.url(forResource: scene.name, withExtension: "jpg"),
        let image = NSImage(contentsOf: url)
      {
        GeometryReader { geometry in
          Image(nsImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        let shade = Color(nsColor: .init(hex: scene.shade))
        LinearGradient(
          colors: [shade.opacity(0.48), shade.opacity(scene.middleOpacity), shade.opacity(0.28)],
          startPoint: .top, endPoint: .bottom)
      }
    }
    .ignoresSafeArea()
    .accessibilityHidden(true)
  }
}
